# Rebuild-readiness checklist

Open work from the [2026-12-08 review](review-findings.md). Tick an item in the
same commit that does the work, and put the commit or PR next to it, for
example `- [x] ... (#42)`. Finding IDs (F1, F2, ...) link each item to its
explanation.

When every item in sections 1 to 3 is ticked, the lab can be rebuilt from this
repository plus `k8s-home-secrets` alone.

## Decided

- [x] Talos material in `ref/talos/` belongs to a cluster that no longer exists;
      no rotation needed (F1)
- [x] Sealed-secrets key `nf-lab` is backed up in `k8s-home-secrets/sealed-secrets/` (F2)
- [x] The controller-generated key `sealed-secrets-keynrnl5` was never used
      (`nf-lab` is newer, so all sealing uses it); no backup needed (F2)
- [x] Accepted risk: the iDRAC `monitor` passwords and the Frigate camera
      password stay in plaintext. They are view-only accounts on a private
      network (F1)
- [x] Home Assistant uses its own internal backup, not Velero (F11)
- [x] `relayer-secrets` comes from `mail/relayer`; apply it before `mail/dovecot`
- [x] Secrets will move to OpenBao through the External Secrets Operator
      (section 4)

## 1. Secrets and credentials

- [x] Rotate the TMDB, Radarr and Sonarr API keys (F1)
- [x] Update the new Radarr and Sonarr keys in Subarr (through OpenBao, section 4),
      Arr MCP (through OpenBao, section 4), and the Prowlarr, Seerr and Bazarr settings
- [x] Delete `virt01/manual/torrent/testing/elsewherr/maps/config.yaml` (F1) (b6ced87)
- [x] Change the Argo CD admin password (F1): applied 2026-12-08 (Helm revision 9,
      new mtime signs out old sessions). The hash now lives in the private repo,
      `k8s-home-secrets/argocd/admin-password-values.yaml`, passed as a second `-f`
  - [x] Record where the plaintext is kept: the owner knows it; not written down (2026-12-08)
- [x] Delete `ref/talos/` (F1)
- [x] Decide whether to purge git history with `git filter-repo` (F1): no (2026-12-08).
      Everything exposed is rotated or an accepted risk, and rewriting a public
      repository does not remove existing clones
- [x] Fix the root `README.md` kubeseal section (namespace `common` vs
      `sealed-secrets`) (F2) (checklist-pass-1)

## 2. Clean rebuild works

- [x] `calico-operator`: use multi-source so `operators/calico/values.yaml` is
      applied; preview the diff before syncing (F3) (checklist-pass-1); rendered Installation matches live field for field
- [x] Give `calico-operator` an early sync wave (-2) (F8) (checklist-pass-1)
- [x] `bootstrap.sh`: install Calico when no CNI is present (F4) (checklist-pass-1)
- [x] `bootstrap.sh`: restore the sealed-secrets keys before installing Argo CD (F2) (checklist-pass-1)
- [x] `bootstrap.sh`: pin the Prometheus Operator and Argo CD CRD versions (F7) (checklist-pass-1); Argo CD CRDs now come from its chart
- [x] Install guide: fix the duplicate section 17, annotate or remove section 22
      (IPVS), correct the CIDRs in the reset block (F5) (checklist-pass-1)
- [x] Confirm the suggested order for restoring application data (runbook phase 7): confirmed 2026-12-08
- [x] Document the Home Assistant restore: through its own menus (Settings → System →
      Backups) onto a fresh `ha-config-pvc` (runbook phase 7, 2026-12-08)
- [ ] Test a full clean rebuild from the runbook on a throwaway VM; fix what it
      finds (deferred 2026-12-08)

## 3. Manual apps

- [x] `ai/hermes`, `ai/kubeopencode`, `ai/opencode`: owner decision 2026-12-08,
      keep as is (not deployed; Kustomizations still need `../namespaces.yaml` before use) (F9)
- [x] Update `AGENTS.md` to match the decision on the AI agents (F9): it already says "not deployed"
- [x] `media/droppedneedle`: remove the stale `backup-schedule.yaml` entry (F9) (checklist-pass-1); `kubectl diff` shows no change from live
- [x] Keep or deprecate each app that is not running: owner decision 2026-12-08,
      keep them all as is
      ([manual-apps.md](manual-apps.md)):
  - [x] openwakeword
  - [x] piper
  - [x] whisper
  - [x] lidarr
  - [x] aurral
  - [x] adminer
  - [x] poweradmin: moved to `virt01/deprecated/poweradmin` (2026-12-08)
  - [x] squid: deleted (2026-12-08)
  - [x] stepifi
  - [x] stirling-pdf
- [x] Add Velero schedules where wanted (F11), decided 2026-12-08: webhooked added
      (`tools-webhooked-*`, 05:20). mailgallows and relayer have no volume (relayer's
      data is in MariaDB, backed up to R2), so no schedule; minecraft, lidarr,
      picard and slskd stay without one
- [x] Write a short readme for each kept manual app without one (22 readmes, 2026-12-08)
- [x] `torrent/deluge/maps/web.conf` holds the web UI password hash and salt
      (`pwd_sha1`, `pwd_salt`) in this public repository (F1). Accepted risk
      (2026-12-08): Deluge is only reachable internally. Note: the mounted
      `*.conf.cm` copies are not read by Deluge; its real config is on `deluge-pvc`

## 4. Move secrets to OpenBao

The External Secrets Operator is already deployed (sync wave 0). Sealed Secrets
stays for what has to exist before OpenBao is running.

- [x] Confirm which secrets stay sealed (2026-12-08): Velero `cf-credentials`,
      cert-manager `tsig` and smallstep (4 files). `poweradmin-config` went to
      `virt01/deprecated/` with poweradmin. Deluge's unused `wg-config` was removed (2026-12-08;
      live SealedSecret also gone). OpenBao's own
      `openbao-static-seal` and `openbao-bootstrap` are created by hand
- [x] `ClusterSecretStore` `openbao` with Kubernetes auth (role `eso`, read-only);
      setup in `virt01/automated/operators/external-secrets/readme.md`
- [x] First app: `media/subarr` (`subarr-config`), done together with the
      Radarr and Sonarr key rotation
  - [x] Keys written to `secret/media/subarr`
  - [x] ExternalSecret synced; Secret owned by the ExternalSecret (b6ced87)
  - [x] `k8s-home-secrets/subarr/` removed (k8s-home-secrets 5252eca)
- [x] `camera/frigate` (`frigate-config`)
  - [x] ExternalSecret synced; Secret owned by the ExternalSecret (b6ced87)
  - [x] Restarted with the OpenBao Secret; all 8 cameras streaming and
        recording (2026-12-08)
  - [x] Kitchen ONVIF password stays in `values.yaml`: Frigate does not
        substitute environment variables in `onvif` settings (accepted risk, F1)
  - [x] Decide how Frigate restarts on secret changes: Reloader. The chart sets only
        pod annotations, and Reloader v1.4 falls back to those, so `podAnnotations`
        carries `secret.reloader.stakater.com/reload: frigate-config`
- [ ] Workstation: Arr MCP and the media blocking-rules script read
      `secret/workstation/arr-mcp` through `mcp/bao-env.sh`
  - [x] Env file loaded into OpenBao with the new Radarr and Sonarr keys
  - [x] Blocking-rules preview runs against Sonarr and Radarr with the new keys
  - [ ] Arr MCP starts in VS Code (skipped for now, 2026-12-08)
  - [ ] `k8s-home-secrets/misc/mcp/arr-mcp.env` removed (after the above)
- [x] Document the order: sealed-secrets → OpenBao → ESO store → apps (checklist-pass-1): runbook dependency chain and phase 7
- [x] Move OpenBao from `manual/` to `automated/` (merged 2026-12-08):
      dedicated Application `appsConfigurator-openbao.yaml`, wave 1; render identical
      to the live release, so adoption changes nothing. PVC deletion stays manual only
  - [x] After merging: Application `openbao` Synced/Healthy, pod not restarted
        (`kubectl get pod -n tools openbao-0` age unchanged), store Valid (2026-12-08)
  - [x] Then remove the old Helm history: `kubectl delete secret -n tools -l owner=helm,name=openbao` (2026-12-08)
        (never `helm uninstall openbao`: it would delete the StatefulSet)
  - [x] Optional: set the OpenBao PV reclaim policy to `Retain` (2026-12-08)
        (`kubectl get pvc -n tools data-openbao-0 -o jsonpath='{.spec.volumeName}'`)
- [x] Migrate app secrets one namespace at a time; remove each SealedSecret only
      after its ExternalSecret is synced. Argo CD apps: done (26 ExternalSecrets,
      4ac5bb0). Manual apps still blocked by their old SealedSecret
      (`SecretSyncedError`); compare with `scripts/compare-secret-openbao.sh`,
      then delete the SealedSecret ([manual-apps.md](manual-apps.md)):
  - [x] `mail/relayer-secrets` (before dovecot): values matched; SealedSecret
        deleted 2026-12-08, ExternalSecret synced. Pods restart on their next rollout
  - [x] `mail/dovecot-secrets` (2026-12-08)
  - [x] `mail/mailgallows-secrets` (2026-12-08)
  - [x] `torrent/slskd-config` (2026-12-08)
  - [x] `databases/pgadmin-auth`: `helm upgrade` the `pgadmin` release (review
        `helm diff` first: it also changes the Deployment and Ingress)
- [x] Update `AGENTS.md` and the runbook secret workflow when done (checklist-pass-1)

## 5. Housekeeping

- [x] Upgrade the live Argo CD from chart 1.0.19 to 1.0.24 (F6; v3.6.3, 2026-12-08).
      Kept as a manual Helm release; procedure in `virt01/argocd/readme.md`
- [x] Remove Helm's stale history for `pod-gateway` (F10; done 2026-12-08, app unaffected). Argo CD manages the
      app; Helm still lists it from manual installs on 2026-08-18, so a
      `helm uninstall` would delete the real app. Delete only Helm's 7 history
      Secrets (pods are not touched), never `helm uninstall`:
      `kubectl delete secret -n torrent -l owner=helm,name=pod-gateway`
- [x] Delete `appsConfigurator-minecraft.yaml` (F8) (checklist-pass-1); then delete the ApplicationSet by hand (`appsconfigurator` does not prune)
- [x] Delete or correct `appsConfigurator/values.yaml` and `globalValues.yaml` (F8) (checklist-pass-1): deleted, unused
- [x] Remove the duplicate `syncPolicy` in `appsConfigurator-velero.yaml` (F8) (checklist-pass-1)
- [x] Give `mariadb-operator` an explicit sync wave (F8) (checklist-pass-1); `cnpg-operator` moved from 2 to 0 so both run before `databases`
- [x] Delete `virt01/argocd/values.bak.yaml` and `updatecli/__pycache__/` (F8) (checklist-pass-1)
- [x] Delete or mark `ansible-k8s/` as not maintained (F8) (checklist-pass-1): marked
- [x] Remove the Velero schedules for `camera-scrypted` and `databases-redis` (F11) (checklist-pass-1)
- [x] Remove the `media-aurral` and `media-lidarr` schedules if those apps are
      retired: not retired, kept as is (2026-12-08). Lidarr's is in `velero/templates/deprecated/`, which Helm still renders
- [x] Update the table in `virt01/automated/velero/readme.md` (F11) (checklist-pass-1); times are US Eastern, not UTC
- [x] Seerr backups were empty: the schedule targeted namespace `torrent`, Seerr
      runs in `media` (F13) (checklist-pass-1)
  - [x] Confirm a Seerr backup includes `media/seerr-pvc`: a backup from
        `media-seerr-daily-local` on 2026-12-08 has 17 items and a CSI snapshot of it.
        Velero adds the pod's PVC even though the PVC itself has no labels:
        `velero backup create --from-schedule media-seerr-daily-local --wait`,
        then `velero backup describe <name> --details`
- [x] Delete `velero/scripts/create_schedule.sh` (made schedules outside Argo CD) (checklist-pass-1)
- [x] Leftovers in the cluster: owner decided 2026-12-08 to clean up.
      `camera/scrypted-pvc`, `torrent/wg-config`, the `prometheus-operator`
      ClusterRoleBinding and the `minecraft` ApplicationSet are gone (2026-12-08).
      The rest (ClusterRole and ServiceAccount `prometheus-operator`, SealedSecret
      `ai/audiomuse-ai-config`) was deleted by hand the same day.
- [x] Calico was Degraded since 2026-09-06 (F14): fixed 2026-12-08 by removing the
      operator-defaulted `firstFound`; `tigerastatus calico` Available, IPv6 now enabled
- [x] `calico-operator` Installation/default OutOfSync loop: `ipPools` is an atomic list
      and the operator re-added its defaults after every apply. Fixed 2026-12-08 (3eadb2a3)
      by writing those fields in `values.yaml`; Synced, generation stable
