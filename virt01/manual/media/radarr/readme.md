# Radarr

Radarr manages the movie library (image
`harbor.nf.lab/proxy.docker.io/linuxserver/radarr:latest`). It runs in the
`media` namespace and is managed by hand, outside Argo CD.

## Status

Running (Deployment `radarr`).

## Deploy or update

```bash
kubectl diff -k virt01/manual/media/radarr
kubectl apply -k virt01/manual/media/radarr
kubectl rollout status deploy/radarr -n media
```

The Deployment uses `strategy: Recreate`. The release blocking rules live in
Radarr's own settings, not in these manifests; recreate them with the script
described in [`../README.md`](../README.md).

## Secrets

None.

## Storage

- PVC `radarr-pvc` (`/config`). `pvc.yaml` is commented out in the
  Kustomization; the PVC comes back with a Velero restore.
- Host paths `/mnt/emby_unified/Movies` (`/movies`) and `/mnt/hdd01/torrent`
  (`/data`); Velero skips them.
- Velero schedules `media-radarr-daily-local` and
  `media-radarr-weekly-offsite-cfr2`.

## Access

[https://radarr.k3s.nf.lab](https://radarr.k3s.nf.lab), `nf-lab` certificate
issuer, DNS pointing to `traefik.k3s.nf.lab`.
