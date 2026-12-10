# Lidarr

Lidarr manages the music library (image
`lscr.io/linuxserver/lidarr:nightly`). It runs in the `media` namespace and is
managed by hand, outside Argo CD.

## Status

Not running. Owner decision 2026-12-08: keep as is.

## Deploy

```bash
kubectl diff -k virt01/manual/media/lidarr
kubectl apply -k virt01/manual/media/lidarr
kubectl rollout status deploy/lidarr -n media
```

The Deployment uses `strategy: Recreate`.

## Secrets

None.

## Storage

- PVC `lidarr-pvc` (`/config`). The Kustomization does not include `pvc.yaml`
  (which also says namespace `torrent`); the PVC still exists in `media`.
- Host paths `/mnt/ssd01/Music` (`/music`) and `/mnt/hdd01/torrent`
  (`/data`); Velero skips them.
- Velero schedules `media-lidarr-daily-local` and
  `media-lidarr-weekly-offsite-cfr2` still exist. They are defined in
  `virt01/automated/velero/templates/deprecated/`, which Helm still renders.

## Access

[https://lidarr.k3s.nf.lab](https://lidarr.k3s.nf.lab), `nf-lab` certificate
issuer, DNS pointing to `traefik.k3s.nf.lab`.
