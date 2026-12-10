# Picard

Picard is MusicBrainz Picard with a web interface for tagging music (image
`aandree5/picard-web:full-v1.6.1`). It runs in the `media` namespace and is
managed by hand, outside Argo CD.

## Status

Running (Deployment `picard`).

## Deploy or update

```bash
kubectl diff -k virt01/manual/media/picard
kubectl apply -k virt01/manual/media/picard
kubectl rollout status deploy/picard -n media
```

The Deployment uses `strategy: Recreate`. The container runs as root
(`runAsUser: 0`) with `PUID`/`PGID` 3000.

## Secrets

None.

## Storage

- PVC `picard-pvc` (`/picard-web`), created by the Kustomization.
- Host path `/mnt/ssd01/Music` (`/music`).
- No Velero schedule.

## Access

[https://picard.k3s.nf.lab](https://picard.k3s.nf.lab), `nf-lab` certificate
issuer, DNS pointing to `traefik.k3s.nf.lab`.
