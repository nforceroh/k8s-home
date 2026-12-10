# Manual apps (`virt01/manual/`)

Argo CD does not manage these apps. Nothing redeploys them after a rebuild, and
nothing corrects drift, so whatever is applied to the cluster is the truth until
someone reapplies the folder.

Deploy them after phase 7 of the [rebuild runbook](README.md). Many expect
PersistentVolumeClaims that a Velero restore brings back.

## How to deploy

**Kustomize apps** (most of them):

```bash
kubectl apply -k virt01/manual/<group>/<app>
```

Check the result first with `kubectl kustomize virt01/manual/<group>/<app>`, or
compare against the cluster with `kubectl diff -k virt01/manual/<group>/<app>`.

**Helm apps** (`databases/pgadmin4`): follow the readme in the
app folder. The live release name is `pgadmin` (namespace `databases`).
OpenBao moved to Argo CD (`virt01/automated/openbao`) in 2026-12.

**Apps with ExternalSecrets** need OpenBao running and the `openbao`
ClusterSecretStore Valid (runbook phase 7). **Apps with SealedSecrets** decrypt
only if the sealed-secrets key was restored (runbook phase 4).

**Replacing a SealedSecret with an ExternalSecret in a manual app:** Argo CD does
not prune manual apps, so the old SealedSecret stays in the cluster, still owns
the Secret, and ESO reports `SecretSyncedError`. Compare the values, then delete
the SealedSecret; Kubernetes removes the old Secret and ESO creates the new one:

```bash
scripts/compare-secret-openbao.sh <namespace> <secret> <namespace>/<app>   # all keys "same"
kubectl delete sealedsecret <secret> -n <namespace>
kubectl get externalsecret <secret> -n <namespace>                         # SecretSynced
```

Running pods keep their old environment until they restart.

## Inventory

Checked on 2026-12-08. **Builds** means `kubectl kustomize` or `helm template`
succeeds. **Running** means a Deployment or StatefulSet exists in the cluster.
**Needs first** lists objects the app uses but does not create; they must
already exist, usually restored by Velero or created from `k8s-home-secrets`.

| App | Builds | Running | Velero schedule | Needs first | Hostname | Docs |
|---|---|---|---|---|---|---|
| ai/local-ai | yes | yes (`localai`) | no | none | localai.k3s.nf.lab | none |
| ai/hermes | **no**, F9 | no | no | Secret `hermes-secrets` (`create-secrets.sh`) | none | none |
| ai/kubeopencode | **no**, F9 | no | no | see `create-secrets.sh` | none | none |
| ai/opencode | **no**, F9 | no | no | Secret `opencode-secrets` (`create-secrets.sh`) | none | none |
| databases/influxdb | yes | yes | yes | PVCs `influxdb-pvc`, `influxdb-etc-pvc` | influx.k3s.nf.lab | readme |
| databases/pgadmin4 (Helm) | yes | yes | no | ExternalSecret `pgadmin-auth` (`secret/databases/pgadmin4`); live release still has the SealedSecret | pgadmin.k3s.nf.lab | readme |
| home-assistant/home-assistant | yes | yes | no (own backup) | 7 PVCs: `ha-config-pvc`, `esphome-config-pvc`, `esphome-cache-pvc`, `zwave-data-pvc`, `ma-data-pvc`, `cs-config-pvc`, `cs-data-pvc` | ha.nforcer.com, esphome.nforcer.com | readme |
| home-assistant/openwakeword | yes | no | no | PVCs `oww-data-pvc`, `oww-custom-pvc` | none | none |
| home-assistant/piper | yes | no | no | PVC `piper-data-pvc` | none | none |
| home-assistant/whisper | yes | no | no | PVC `whisper-data-pvc` | none | none |
| mail/dovecot | yes | yes | yes | ExternalSecret `dovecot-secrets` (`secret/mail/dovecot`); Secret `relayer-secrets` (from `mail/relayer`, so apply that first); Secret `dovecot-cert-tls`; PVC `dovecot-pvc` | none (TCP) | none |
| mail/mailgallows | yes | yes | no | ExternalSecret `mailgallows-secrets` (`secret/mail/mailgallows`) | mailgallows.k3s.nf.lab | none |
| mail/relayer | yes | yes | no | ExternalSecret `relayer-secrets` (`secret/mail/relayer`) | relayer.k3s.nf.lab | none |
| media/emby | yes | yes | yes | PVC `emby-pvc`; host path `/mnt/emby_unified` | movies.nf.lab, movies.nforcer.com | none |
| media/radarr | yes | yes | yes | PVC `radarr-pvc` | radarr.k3s.nf.lab | `media/README.md` |
| media/sonarr | yes | yes | yes | PVC `sonarr-pvc` | sonarr.k3s.nf.lab | `media/README.md` |
| media/lidarr | yes | no | no | PVC `lidarr-pvc` | lidarr.k3s.nf.lab | none |
| media/aurral | yes | no | yes | PVC `aurral-pvc` | aurral.k3s.nf.lab | readme |
| media/picard | yes | yes | no | none | picard.k3s.nf.lab | none |
| media/droppedneedle | yes | yes | no | none | none | none |
| minecraft/mines01 | yes | yes | no (readme describes one) | PVC `mines01-pvc` | none (TCP) | readme |
| tools/webhooked | yes | yes | no | none | webhooked.k3s.nf.lab | readme |
| tools/adminer | yes | no | no | none | adminer.k3s.nf.lab | readme |
| tools/guacamole | yes | no | no | ExternalSecret `guacamole-db-app` (`secret/databases/postgresql/guacamole`); CNPG Cluster `databases/guacamole-db` (Argo CD, `postgresql` app); apply `external/` after replacing `guacadmin` | guacamole.k3s.nf.lab, guacamole.nforcer.com | readme |
| tools/poweradmin | yes | no | no | none (1 SealedSecret) | nsadmin.k3s.nf.lab | none |
| tools/squid | yes | no | no | none | squid.k3s.nf.lab, squid.nforcer.com | none |
| tools/stepifi | yes | no | no | none | stepifi.k3s.nf.lab | none |
| tools/stirling-pdf | yes | no | no | PVCs `pdf-config`, `pdf-ocr` | stirling.k3s.nf.lab | none |
| torrent/deluge | yes | yes | yes | PVC `deluge-pvc` | deluge.k3s.nf.lab | none |
| torrent/prowlarr | yes | yes | yes | PVC `prowlarr-pvc` | prowlarr.k3s.nf.lab | velero-schedule.md |
| torrent/slskd | yes | yes | no | ExternalSecret `slskd-config` (`secret/torrent/slskd`) | slskd.k3s.nf.lab | none |

`torrent/testing/` and `media/scripts/` are not apps. `torrent/namespace.yaml`
must be applied before the torrent apps if the namespace does not exist yet
(Argo CD normally creates it).

The scan only matched Secrets created in the same folder, so it can report a
Secret as missing when another app creates it (as with `relayer-secrets`). It finds Secrets referenced through `secretKeyRef`, `secretRef`, secret
volumes and `imagePullSecrets`. An app can still read credentials another way,
for example from a file baked into a ConfigMap, so check the manifests when an
app fails to start.

## Decisions for the owner

- **Not running:** hermes, kubeopencode, opencode, openwakeword, piper, whisper,
  lidarr, aurral, adminer, poweradmin, squid, stepifi, stirling-pdf. For each one,
  either move it to `virt01/deprecated/` or deploy it and mark it as wanted.
- **No backups:** minecraft, lidarr, picard, slskd, mailgallows and relayer
  have no Velero schedule. Decide which need one. Home Assistant uses its own
  internal backup instead of Velero. **TODO(owner):** where those backups are
  stored, and how to restore one onto a fresh `ha-config-pvc`.
- **Deployment order:** apply `mail/relayer` before `mail/dovecot`.

## Updating this inventory

Rerun the checks after you change a manual app:

```bash
kubectl kustomize virt01/manual/<group>/<app> >/dev/null && echo builds
kubectl get deploy,sts -n <namespace> | grep <app>
```
