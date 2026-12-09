# DroppedNeedle

DroppedNeedle (image `ghcr.io/droppedneedle/droppedneedle:latest`) takes album
requests and works with the slskd download folder. It runs in the
`media` namespace and is managed by hand, outside Argo CD.

## Status

Running (Deployment `droppedneedle`).

## Deploy or update

```bash
kubectl diff -k virt01/manual/media/droppedneedle
kubectl apply -k virt01/manual/media/droppedneedle
kubectl rollout status deploy/droppedneedle -n media
```

The Deployment uses `strategy: Recreate`. `migration-pod.yaml` and
`recovery-pod.yaml` are one-off Pods, not part of the Kustomization;
`recovery-pod.yaml` runs `droppedneedle-tool recovery-code --list-admins`.
Helper scripts and their documentation are in [`scripts/`](scripts/README.md).

## Secrets

None.

## Storage

- PVCs `dn-config-pvc` (`/app/config`) and `dn-cache-pvc` (`/app/cache`).
  `pvc.yaml` is commented out in the Kustomization, so they must exist first.
- Host paths under `/mnt/ssd01/Music`: `Cleaned`, `downloads/slskd` and
  `PicardPost`.
- No Velero schedule.

## Access

- [https://music.k3s.nf.lab](https://music.k3s.nf.lab) (`nf-lab` issuer, DNS
  to `traefik.k3s.nf.lab`).
- [https://music.nforcer.com](https://music.nforcer.com)
  (`letsencrypt-production`, DNS to `ipv4.nforcer.com`).
