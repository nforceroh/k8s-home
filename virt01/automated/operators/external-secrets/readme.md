# External Secrets Operator (ESO) + OpenBao

Wrapper chart: the upstream `external-secrets` chart (version pinned in `Chart.yaml`, patch-bumped by
`updatecli.yaml`) plus one `ClusterSecretStore` named `openbao` (`templates/clustersecretstore.yaml`).
Deployed by Argo CD from `virt01/appsConfigurator/templates/appsConfigurator-operators.yaml`
(sync-wave 0, namespace `external-secrets`).

- Upstream chart: <https://github.com/external-secrets/external-secrets/tree/main/deploy/charts/external-secrets>
- Vault/OpenBao provider: <https://external-secrets.io/latest/provider/hashicorp-vault/>
- OpenBao is deployed by Argo CD (Application `openbao`, wave 1): `virt01/automated/openbao/`

## How it fits together

```
ExternalSecret (in an app's namespace)
      |  key: <namespace>/<appname>
      v
ClusterSecretStore "openbao" ---- ESO ServiceAccount token ----> OpenBao Kubernetes auth (role "eso")
      |                                                              |
      |  reads secret/data/<namespace>/<appname>  <---- policy "eso-read" (read-only)
      v
Kubernetes Secret (same name and keys the app already uses)
```

No credential is stored anywhere: ESO logs in with its own service-account token and OpenBao validates it
with the Kubernetes TokenReview API (the OpenBao service account already has the `system:auth-delegator`
binding, created by its chart).

Secret layout in OpenBao: one KV v2 mount named `secret`, then `<k8s-namespace>/<appname>`, with the
Kubernetes keys kept verbatim (`DELUGE_PASSWORD`, `mariadb-root-password`, ...). `<k8s-namespace>` is the
namespace the Secret lives in on the cluster; `<appname>` is the app's folder name in this repo:

```text
secret/
  torrent/btmgr                                   -> Secret torrent/btmgr-env
  mail/postfix                                    -> Secret mail/postfix-secrets
  databases/mariadb/auth                          -> Secret databases/mariadb-auth        <- app with several
  databases/mariadb/r2-backup                     -> Secret databases/r2-backup-secret       Secrets: one level
  monitoring/kube-prometheus-stack/grafana-admin  -> Secret monitoring/grafana-admin-credentials   deeper
```

An app with a single Kubernetes Secret uses `<namespace>/<appname>`. An app with several Secrets adds one
level, `<namespace>/<appname>/<purpose>`, because their keys can collide (both postgresql Secrets use
`username` and `password`) and each ExternalSecret reads one path.

**The values are not edited in OpenBao.** The source of truth is the private `k8s-home-secrets` repository:
`openbao/secret/<path>.env` there is OpenBao's `secret/<path>`, and its `scripts/bao-push` writes it here.
Its README covers storing, review, audit and backup; its `scripts/bao-diff` reports any drift.

## 1. Prepare OpenBao (once)

The store reports `Invalid` until this is done. Run it from your workstation as `admin`
(`export BAO_ADDR=https://openbao.nf.lab; bao login -method=userpass username=admin`):

```bash
bao secrets enable -path=secret -version=2 kv

bao policy write eso-read - <<'EOF'
path "secret/data/*"     { capabilities = ["read"] }
path "secret/metadata/*" { capabilities = ["read", "list"] }
EOF

bao auth enable kubernetes
bao write auth/kubernetes/config kubernetes_host=https://kubernetes.default.svc

bao write auth/kubernetes/role/eso \
  bound_service_account_names=external-secrets \
  bound_service_account_namespaces=external-secrets \
  token_policies=eso-read ttl=1h
```

The role binds to the operator's service account (`external-secrets` in `external-secrets`), so only ESO can
use it. If you later give the role an `audience`, set the matching `audiences` on the store's
`serviceAccountRef`; with no audience on the role (as above) leave it unset.

Add a test secret (fictional values):

```bash
bao kv put secret/external-secrets-test/demo username=demo-user password=fictional-pass-1
```

## 2. Deploy

Merging to `main` makes Argo CD sync the Application. Review before merging: it installs cluster-scoped CRDs.

```bash
helm dependency build virt01/automated/operators/external-secrets
helm lint virt01/automated/operators/external-secrets
helm template external-secrets virt01/automated/operators/external-secrets -n external-secrets | less
```

Check after the sync:

```bash
kubectl -n argocd get applications.argoproj.io external-secrets
kubectl -n external-secrets get pods
kubectl get clustersecretstore openbao       # STATUS Valid, READY True
```

If it says `Invalid`: `kubectl describe clustersecretstore openbao`. The usual causes are step 1 not done, a wrong
mount or role name, OpenBao sealed or down, or `server` in `values.yaml` not matching the OpenBao Service.

## 3. Prove it end to end

```bash
kubectl create namespace external-secrets-test --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f - <<'EOF'
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: demo
  namespace: external-secrets-test
spec:
  refreshInterval: 1m
  secretStoreRef: {kind: ClusterSecretStore, name: openbao}
  target: {name: demo}
  dataFrom:
    - extract:
        key: external-secrets-test/demo
EOF
kubectl -n external-secrets-test get externalsecret demo           # SecretSynced / Ready True
kubectl -n external-secrets-test get secret demo -o jsonpath='{.data}' | jq 'keys'    # ["password","username"]
```

Clean up afterwards: `kubectl delete namespace external-secrets-test` and `bao kv metadata delete secret/external-secrets-test/demo`.
(`bao-diff` in `k8s-home-secrets` reports the demo secret as an orphan until it is deleted.)

## Using it in an app

Replace the app's `<name>-sealed.yaml` with `<name>-externalsecret.yaml` next to its other manifests (in
`templates/` for a Helm chart), and swap the file name in `kustomization.yaml` if there is one. Keep the
**same target name** so the workload needs no change. `metadata.namespace` is optional (Argo or kustomize
apply the app's namespace); the files generated during the migration set it explicitly:

```yaml
# Builds the btmgr-env Secret from OpenBao: secret/torrent/btmgr (KV v2).
# Source of truth: k8s-home-secrets/openbao/secret/torrent/btmgr.env
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: btmgr-env
spec:
  refreshInterval: 1h
  secretStoreRef: {kind: ClusterSecretStore, name: openbao}
  target: {name: btmgr-env, creationPolicy: Owner, deletionPolicy: Retain}
  dataFrom:
    - extract:
        key: torrent/btmgr            # <namespace>/<appname> under the "secret" mount
```

**Order matters.** When Argo prunes a SealedSecret, Kubernetes deletes the Secret it owns. Push the data
to OpenBao and check `scripts/bao-diff` in `k8s-home-secrets` **before** merging here. If the sync ran first,
the ExternalSecrets show `SecretSyncedError` ("Secret does not exist") and retry with a growing delay (up to
about 16 minutes). Once the data is in OpenBao, force a retry:
`kubectl -n <ns> annotate externalsecret <name> force-sync="$(date +%s)" --overwrite`.

Apps under `virt01/manual` are not synced by Argo: apply them with `kubectl apply -k <dir>`.
Roll a workload on change with the existing `reloader` (`secret.reloader.stakater.com/reload: "<name>"`).
If Argo shows an ExternalSecret permanently `OutOfSync` (the API server fills in defaults), enable
`ServerSideApply=true` on that app's sync options.

## Things to know

- **OpenBao is a dependency, not a requirement for running apps.** If it is down, existing Kubernetes Secrets
  stay in place and keep working; ESO just stops refreshing them (the store shows not Ready).
- **Do not migrate these into OpenBao:** the secrets OpenBao needs in order to start or be restored
  (`openbao-static-seal`, `openbao-bootstrap`, Velero's `cf-credentials`, the Sealed Secrets key). They stay
  as Sealed Secrets or manual Secrets, as do cert-manager's `tsig` (ClusterIssuer `nf-lab`, which issues OpenBao's
  ingress certificate) and the smallstep CA. cert-manager's `cloudflare-api-token` (ClusterIssuer
  `letsencrypt-production`, external domain) is in OpenBao: if OpenBao is down, only external renewals
  wait (Let's Encrypt renews 30 days ahead); on a rebuild, external certificates are issued once OpenBao
  is restored. external-dns (`cf-api-key`, `pdns-api-key`) was moved to OpenBao on 2026-12-08: if
  OpenBao is down, existing DNS records stay; only new record changes wait. On a rebuild, reach OpenBao with
  `kubectl -n tools port-forward svc/openbao 8200` if `openbao.nf.lab` does not resolve yet.
- **Traffic inside the cluster is plain HTTP.** The store uses `http://openbao.tools.svc.cluster.local:8200`,
  so ESO's login token and the secret values cross the cluster network unencrypted (`https://openbao.nf.lab`
  is TLS only up to Traefik). To close that, serve TLS from OpenBao itself and give the store a `caBundle`.
- **`eso-read` can read the whole `secret` mount.** Keep only cluster secrets in it; anything else belongs in
  another mount (or narrow the policy to the namespaces in use).
- **Rebuild order:** restore OpenBao (see its readme) and finish step 1 *before* expecting stores to be Valid.
  Argo creates the store at wave 1 regardless; it becomes Valid on its own once OpenBao answers.
- This store serves the single `secret` mount of this cluster's OpenBao. A second cluster has its own OpenBao;
  a second environment on the same OpenBao would need its own mount and its own store, not a path inside this one.
