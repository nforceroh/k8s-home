# Squid

Squid is an HTTP forward proxy (image `ubuntu/squid:latest`) listening on port
3128. It runs in the `tools` namespace and is managed by hand, outside Argo CD.

## Status

Not running. Owner decision 2026-12-08: keep as is.

## Deploy

```bash
kubectl diff -k virt01/manual/tools/squid
kubectl apply -k virt01/manual/tools/squid
kubectl rollout status deploy/squid -n tools
```

The proxy configuration is `squid.conf` in `configmap.yaml`. It allows
clients from `10.0.0.0/8`, `172.16.0.0/12` and `192.168.0.0/16` and denies
everything else.

## Secrets

None.

## Storage

No PVC; the cache directory is inside the container. No Velero schedule.

## Access

ClusterIP Service `squid-svc` on port 3128. Two Ingresses also send HTTPS
traffic to that port:

- `squid.k3s.nf.lab` (`nf-lab` issuer, DNS to `traefik.k3s.nf.lab`).
- `squid.nforcer.com` (`letsencrypt-production`, DNS to `dual.nforcer.com`),
  a public name.
