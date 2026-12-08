# Work status (handoff)

Last updated: 2026-12-08. A snapshot of where the documentation and cleanup
work stands, so it can be picked up from another machine. The full tracked list
is [CHECKLIST.md](CHECKLIST.md); this file says what is in flight.

## Resume on another machine

```bash
cd ~/repositories/k8s-home
git fetch origin
git checkout openbao-argocd && git pull   # all work so far, includes argocd-upgrade-doc
```

Then start with **Next: merge `openbao-argocd`** below. Nothing is running in the
background, and every change is committed and pushed. The live cluster changes
made so far are the Calico fix (F14) and the pgadmin `Recreate` upgrade.

## Branches

| Branch | State | Contents |
| --- | --- | --- |
| `main` | pushed | Runbook, checklist, OpenBao/ESO migration (26 ExternalSecrets), Velero fixes, bootstrap rewrite |
| `argocd-upgrade-doc` | pushed, **not merged** | `virt01/argocd/readme.md`: manual Argo CD upgrade procedure and log (v3.6.3) |
| `openbao-argocd` | pushed, **not merged** | Includes `argocd-upgrade-doc`, plus: OpenBao moved to `virt01/automated/openbao` under Argo CD, this file, checklist updates, finding F14 |

Merging `openbao-argocd` into `main` also merges `argocd-upgrade-doc`.

## Next: merge `openbao-argocd`

Merging makes Argo CD adopt the running OpenBao release. Checked before the
push: the Argo CD render is identical to the live Helm manifest (9 objects, no
differences), so nothing should be recreated. The PVC `data-openbao-0` is not
tracked by Argo CD, and the StatefulSet retains it.

After the merge:

1. `kubectl get application openbao -n argocd`: Synced and Healthy.
2. `kubectl get pod -n tools openbao-0`: the age has not reset, and
   `kubectl get clustersecretstore openbao` is Valid.
3. Remove the old Helm history: `kubectl delete secret -n tools -l owner=helm,name=openbao`.
   Never run `helm uninstall openbao`: it would delete the StatefulSet.
4. Optional: set the OpenBao PV reclaim policy to `Retain`
   ([openbao readme](../../virt01/automated/openbao/readme.md)).

## Waiting on a person (cluster changes)

- **Leftovers cleanup.** The commands are in CHECKLIST section 5 (prometheus-operator
  ClusterRole, ClusterRoleBinding and ServiceAccount, the `ai/audiomuse-ai-config`
  SealedSecret and the `minecraft` ApplicationSet).
- **Calico.** The Degraded status is fixed (2026-12-08, F14), and IPv6 is now on for new
  pods. Argo CD still shows Installation/default OutOfSync. Check the diff in the UI.
- **pgadmin.** Helm marks revision 4 as failed although the rollout succeeded.
  Re-run the `helm upgrade` from its readme to mark it deployed.
- **Seerr backup.** Confirm a backup now contains `media/seerr-pvc` (command in CHECKLIST section 5).
- **Arr MCP.** Start it in VS Code, then delete `k8s-home-secrets/misc/mcp/arr-mcp.env`.
- **Argo CD admin password.** Change it, and record where the plaintext is kept (runbook TODO).

## Decisions made on 2026-12-08

- The stopped manual apps, the AI agents and the aurral/lidarr Velero schedules
  stay as they are.
- OpenBao is managed by Argo CD. The PVC is deleted by hand only.
- Calico fixed live (F14). The operator rolled `calico-node`, and IPv6 is now enabled.
- Frigate's ONVIF password stays in values, because Frigate cannot read it from a
  variable.

## Still open (no rush)

- Restore order and Home Assistant restore notes in the runbook (TODO(owner)).
- Decide whether to purge Talos history.
- Run a rebuild test on a throwaway VM.
- Write a readme for each manual app that has none.
- Add Velero schedules where wanted (F11).
