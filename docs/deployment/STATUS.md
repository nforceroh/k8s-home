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

The old Helm history is deleted and the PV reclaim policy is `Retain`. Never run
`helm uninstall openbao`: Argo CD owns the release now.

## Waiting on a person (cluster changes)

- **pgadmin.** Helm marks revision 4 as failed although the rollout succeeded.
  Re-run the `helm upgrade` from its readme to mark it deployed (later).
- **Arr MCP.** Skipped for now. When done, delete `k8s-home-secrets/misc/mcp/arr-mcp.env`.

## Decisions made on 2026-12-08

- The stopped manual apps, the AI agents and the aurral/lidarr Velero schedules
  stay as they are. poweradmin moved to `virt01/deprecated/`.
- OpenBao is managed by Argo CD. The PVC is deleted by hand only.
- Calico fixed live (F14). The operator rolled `calico-node`, and IPv6 is now enabled.
  The Installation OutOfSync loop is fixed too (`ipPools` defaults written in values, 3eadb2a3).
- Frigate's ONVIF password stays in values, because Frigate cannot read it from a
  variable. Frigate restarts on `frigate-config` changes through Reloader.
- Argo CD admin password changed; its hash lives in the private repo; the owner
  knows the plaintext. No git history purge.
- Velero: webhooked added; mailgallows and relayer need none (no volume).
  Home Assistant is restored from its own backup menu.

## Still open (no rush)

- Confirm the restore order in runbook phase 7 (TODO(owner)).
- Run a rebuild test on a throwaway VM (deferred).
