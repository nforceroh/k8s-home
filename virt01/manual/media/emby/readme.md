# Emby

Emby is the media server for movies and TV shows (image
`harbor.nf.lab/proxy.docker.io/emby/embyserver`). It runs in the `media`
namespace and is managed by hand, outside Argo CD.

## Status

Running (Deployment `emby`).

## Deploy or update

```bash
kubectl diff -k virt01/manual/media/emby
kubectl apply -k virt01/manual/media/emby
kubectl rollout status deploy/emby -n media
```

The Deployment uses `strategy: Recreate`.

## Secrets

None.

## Storage

- PVC `emby-pvc` (`/config`). The Kustomization does not include `pvc.yaml`
  (which also says namespace `torrent`); the live PVC is in `media` and comes
  back with a Velero restore.
- Host paths `/mnt/emby_unified/Movies` and `/mnt/emby_unified/TVShows`;
  Velero skips them.
- Velero schedules `media-emby-daily-local` and
  `media-emby-weekly-offsite-cfr2`.

## Access

- [https://movies.nf.lab](https://movies.nf.lab) (`nf-lab` issuer, DNS to
  `traefik.k3s.nf.lab`).
- [https://movies.nforcer.com](https://movies.nforcer.com)
  (`letsencrypt-production`, DNS to `dual.nforcer.com`).
- Service `emby-svc` is a MetalLB `LoadBalancer` on `10.0.1.117` (pool
  `vlan1000-apps`, DNS `emby.k3s.nf.lab` and `emby.nf.lab`), port 8096.
