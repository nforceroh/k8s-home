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
- [ ] Update the new Radarr and Sonarr keys in Subarr (through OpenBao, section 4),
      Arr MCP (through OpenBao, section 4), and the Prowlarr, Seerr and Bazarr settings
- [ ] Delete `virt01/manual/torrent/testing/elsewherr/maps/config.yaml` (F1)
- [ ] Change the Argo CD admin password; record where the plaintext is kept (F1)
- [x] Delete `ref/talos/` (F1)
- [ ] Decide whether to purge git history with `git filter-repo` (F1)
- [ ] Fix the root `README.md` kubeseal section (namespace `common` vs
      `sealed-secrets`) (F2)

## 2. Clean rebuild works

- [ ] `calico-operator`: use multi-source so `operators/calico/values.yaml` is
      applied; preview the diff before syncing (F3)
- [ ] Give `calico-operator` an early sync wave (-2) (F8)
- [ ] `bootstrap.sh`: install Calico when no CNI is present (F4)
- [ ] `bootstrap.sh`: restore the sealed-secrets keys before installing Argo CD (F2)
- [ ] `bootstrap.sh`: pin the Prometheus Operator and Argo CD CRD versions (F7)
- [ ] Install guide: fix the duplicate section 17, annotate or remove section 22
      (IPVS), correct the CIDRs in the reset block (F5)
- [ ] Decide the order for restoring application data (runbook phase 7)
- [ ] Document the Home Assistant restore: where backups live and how to load one
      onto a fresh `ha-config-pvc`
- [ ] Test a full clean rebuild from the runbook on a throwaway VM; fix what it
      finds

## 3. Manual apps

- [ ] `ai/hermes`, `ai/kubeopencode`, `ai/opencode`: fix the missing
      `../namespaces.yaml`, or move them to `deprecated/` (F9)
- [ ] Update `AGENTS.md` to match the decision on the AI agents (F9)
- [ ] `media/droppedneedle`: remove the stale `backup-schedule.yaml` entry (F9)
- [ ] Keep or deprecate each app that is not running
      ([manual-apps.md](manual-apps.md)):
  - [ ] openwakeword
  - [ ] piper
  - [ ] whisper
  - [ ] lidarr
  - [ ] aurral
  - [ ] adminer
  - [ ] poweradmin
  - [ ] squid
  - [ ] stepifi
  - [ ] stirling-pdf
- [ ] Add Velero schedules where wanted: minecraft, lidarr, picard, slskd,
      mailgallows, relayer (F11)
- [ ] Write a short readme for each kept manual app without one

## 4. Move secrets to OpenBao

The External Secrets Operator is already deployed (sync wave 0). Sealed Secrets
stays for what has to exist before OpenBao is running.

- [ ] Decide which secrets stay sealed: at least OpenBao's own
      `openbao-static-seal` and `openbao-bootstrap`, Velero's `cf-credentials`,
      and anything OpenBao needs in order to start
- [x] `ClusterSecretStore` `openbao` with Kubernetes auth (role `eso`, read-only);
      setup in `virt01/automated/operators/external-secrets/readme.md`
- [ ] First app: `media/subarr` (`subarr-config`), done together with the
      Radarr and Sonarr key rotation
  - [x] Keys written to `secret/media/subarr`
  - [x] ExternalSecret synced; Secret owned by the ExternalSecret (b6ced87)
  - [ ] `k8s-home-secrets/subarr/` removed
- [ ] `camera/frigate` (`frigate-config`)
  - [x] ExternalSecret synced; Secret owned by the ExternalSecret (b6ced87)
  - [x] Restarted with the OpenBao Secret; all 8 cameras streaming and
        recording (2026-12-08)
  - [ ] Optional: move the Kitchen ONVIF password (`values.yaml`, around
        line 473) into the Secret
  - [ ] Decide how Frigate restarts on secret changes: the chart sets only pod
        annotations, and Reloader needs one on the Deployment
- [ ] Workstation: Arr MCP and the media blocking-rules script read
      `secret/workstation/arr-mcp` through `mcp/bao-env.sh`
  - [x] Env file loaded into OpenBao with the new Radarr and Sonarr keys
  - [x] Blocking-rules preview runs against Sonarr and Radarr with the new keys
  - [ ] Arr MCP starts in VS Code
  - [ ] `k8s-home-secrets/misc/mcp/arr-mcp.env` removed
- [ ] Document the order: sealed-secrets → OpenBao → ESO store → apps
- [ ] Consider moving OpenBao from `manual/` to `automated/`, since many apps
      would then depend on it
- [ ] Migrate app secrets one namespace at a time; remove each SealedSecret only
      after its ExternalSecret is synced
- [ ] Update `AGENTS.md` and the runbook secret workflow when done

## 5. Housekeeping

- [ ] Upgrade the live Argo CD from chart 1.0.19 to 1.0.24, or make it manage
      itself (F6)
- [ ] Remove the stale `pod-gateway` Helm release record; human review needed,
      since it deletes cluster state (F10)
- [ ] Delete `appsConfigurator-minecraft.yaml` (F8)
- [ ] Delete or correct `appsConfigurator/values.yaml` and `globalValues.yaml` (F8)
- [ ] Remove the duplicate `syncPolicy` in `appsConfigurator-velero.yaml` (F8)
- [ ] Give `mariadb-operator` an explicit sync wave (F8)
- [ ] Delete `virt01/argocd/values.bak.yaml` and `updatecli/__pycache__/` (F8)
- [ ] Delete or mark `ansible-k8s/` as not maintained (F8)
- [ ] Remove the Velero schedules for `camera-scrypted`, `databases-redis` and
      `media-aurral` (if aurral is retired) (F11)
- [ ] Update the table in `virt01/automated/velero/readme.md` (F11)
