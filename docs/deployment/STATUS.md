# Work status (handoff)

Last updated: 2026-12-08. A snapshot of where the documentation and cleanup
work stands, so it can be picked up from another machine. The full tracked list
is [CHECKLIST.md](CHECKLIST.md); this file says what is in flight.

## Resume on another machine

```bash
cd ~/repositories/k8s-home   # ~/gitdev/k8s-home on the laptop
git checkout main && git pull
```

All work is on `main`. Nothing is running in the background, and every change is
committed and pushed. The live cluster changes made so far are the Calico fix
(F14), the pgadmin `Recreate` upgrade and the Argo CD adoption of OpenBao.

## Branches

`openbao-argocd` (which included `argocd-upgrade-doc`) was fast-forwarded into
`main` on 2026-12-08. Both branches are fully merged and can be deleted.

## Done: OpenBao under Argo CD (2026-12-08)

Argo CD adopted the running release with no changes: Application `openbao` is
Synced and Healthy, `openbao-0` did not restart, the ClusterSecretStore `openbao`
is Valid, and `data-openbao-0` is still bound to the same volume.

Left to do by hand:

1. Remove the old Helm history: `kubectl delete secret -n tools -l owner=helm,name=openbao`.
   Never run `helm uninstall openbao`: it would delete the StatefulSet.
2. Optional: set the OpenBao PV reclaim policy to `Retain` (it is `Delete` now)
   ([openbao readme](../../virt01/automated/openbao/readme.md)).

## Waiting on a person (cluster changes)

- **Leftovers cleanup.** The commands are in CHECKLIST section 5 (prometheus-operator
  ClusterRole, ClusterRoleBinding and ServiceAccount, the `ai/audiomuse-ai-config`
  SealedSecret and the `minecraft` ApplicationSet).
- **pgadmin.** Helm marks revision 4 as failed although the rollout succeeded.
  Re-run the `helm upgrade` from its readme to mark it deployed.
- **Seerr backup.** Confirm a backup now contains `media/seerr-pvc` (command in CHECKLIST section 5).
- **Arr MCP.** Start it in VS Code, then delete `k8s-home-secrets/misc/mcp/arr-mcp.env`.
- **Argo CD admin password.** Changed 2026-12-08; the hash moved to the private repo
  (`k8s-home-secrets/argocd/admin-password-values.yaml`, now required by every
  `helm upgrade`). Still to do: record where the plaintext is kept (runbook TODO(owner)).

## Decisions made on 2026-12-08

- The stopped manual apps, the AI agents and the aurral/lidarr Velero schedules
  stay as they are.
- OpenBao is managed by Argo CD. The PVC is deleted by hand only.
- Calico fixed live (F14). The operator rolled `calico-node`, and IPv6 is now enabled.
  The Installation OutOfSync loop is fixed too (`ipPools` defaults written in values, 3eadb2a3).
- Frigate's ONVIF password stays in values, because Frigate cannot read it from a
  variable.

## Still open (no rush)

- Restore order and Home Assistant restore notes in the runbook (TODO(owner)).
- Decide whether to purge Talos history.
- Run a rebuild test on a throwaway VM.
- Write a readme for each manual app that has none.
- Add Velero schedules where wanted (F11).
