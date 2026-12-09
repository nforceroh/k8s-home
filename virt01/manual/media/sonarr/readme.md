# Sonarr

Sonarr manages the TV show library (image
`harbor.nf.lab/proxy.docker.io/linuxserver/sonarr:latest`). It runs in the
`media` namespace and is managed by hand, outside Argo CD.

## Status

Running (Deployment `sonarr`).

## Deploy or update

```bash
kubectl diff -k virt01/manual/media/sonarr
kubectl apply -k virt01/manual/media/sonarr
kubectl rollout status deploy/sonarr -n media
```

The Deployment uses `strategy: Recreate`. The release blocking rules live in
Sonarr's own settings, not in these manifests; recreate them with the script
described in [`../README.md`](../README.md).

## Secrets

None.

## Storage

- PVC `sonarr-pvc` (`/config`). The Kustomization does not include `pvc.yaml`
  (which also says namespace `torrent`); the live PVC is in `media` and comes
  back with a Velero restore.
- Host paths `/mnt/emby_unified/TVShows` (`/tv`) and `/mnt/hdd01/torrent`
  (`/data`); Velero skips them.
- Velero schedules `media-sonarr-daily-local` and
  `media-sonarr-weekly-offsite-cfr2`.

## Access

[https://sonarr.k3s.nf.lab](https://sonarr.k3s.nf.lab), `nf-lab` certificate
issuer, DNS pointing to `traefik.k3s.nf.lab`.
