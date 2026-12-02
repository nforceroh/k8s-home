# External Secrets Operator (ESO) + OpenBao

Wrapper chart: the upstream `external-secrets` chart (version pinned in `Chart.yaml`, patch-bumped by
`updatecli.yaml`) plus one `ClusterSecretStore` named `openbao` (`templates/clustersecretstore.yaml`).
Deployed by Argo CD from `virt01/appsConfigurator/templates/appsConfigurator-operators.yaml`
(sync-wave 0, namespace `external-secrets`).

- Upstream chart: <https://github.com/external-secrets/external-secrets/tree/main/deploy/charts/external-secrets>
- Vault/OpenBao provider: <https://external-secrets.io/latest/provider/hashicorp-vault/>
- OpenBao itself is deployed manually: `virt01/manual/tools/openbao/`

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
Kubernetes keys kept verbatim (`wg0.conf`, `admin-user-password`, ...):

```text
secret/
  torrent/btmgr           keys: DELUGE_PASSWORD, SMTP_HOST, ...
  databases/mariadb       keys: mariadb-root-password, mariadb-password, ...
  mail/postfix            keys: DB_HOST, DB_PASSWORD, RELAY_PASSWORD, ...
  tools/lubelog/mailinfo  keys: MailConfig__Password, ...      <- app with several Secrets: one level deeper
  tools/lubelog/config    keys: userConfig
```

An app with a single Kubernetes Secret uses `<namespace>/<appname>`. An app with several Secrets (lubelog,
smallstep, ...) adds one level, `<namespace>/<appname>/<secret>`, because their keys can collide (several
smallstep Secrets all use `password`) and each ExternalSecret reads one path.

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

## Using it in an app

Replace the app's `*-sealed.yaml` with an ExternalSecret next to its other manifests. Omit `metadata.namespace`
(Argo applies it into the Application's namespace):

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: btmgr-env
spec:
  refreshInterval: 1h
  secretStoreRef: {kind: ClusterSecretStore, name: openbao}
  target: {name: btmgr-env, creationPolicy: Owner}
  dataFrom:
    - extract:
        key: torrent/btmgr            # <namespace>/<appname> under the "secret" mount
```

Cut apps over one at a time and compare the old and new Secret's hashes before deleting the SealedSecret.
Roll a workload on change with the existing `reloader` (`secret.reloader.stakater.com/reload: "<name>"`).
If Argo shows an ExternalSecret permanently `OutOfSync` (the API server fills in defaults), enable
`ServerSideApply=true` on that app's sync options.

## Things to know

- **OpenBao is a dependency, not a requirement for running apps.** If it is down, existing Kubernetes Secrets
  stay in place and keep working; ESO just stops refreshing them (the store shows not Ready).
- **Do not migrate these into OpenBao:** the secrets OpenBao needs in order to start or be restored
  (`openbao-static-seal`, `openbao-bootstrap`, Velero's `cf-credentials`, the Sealed Secrets key). They stay
  as Sealed Secrets or manual Secrets. Keeping cert-manager, external-dns and smallstep credentials there too
  is recommended.
- **Rebuild order:** restore OpenBao (see its readme) and finish step 1 *before* expecting stores to be Valid.
  Argo creates the store at wave 1 regardless; it becomes Valid on its own once OpenBao answers.
- This store serves the single `secret` mount of this cluster's OpenBao. A second cluster has its own OpenBao;
  a second environment on the same OpenBao would need its own mount and its own store, not a path inside this one.
