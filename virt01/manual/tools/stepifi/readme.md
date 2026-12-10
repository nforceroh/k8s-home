# Stepifi

Stepifi (image `voron69bit/stepifi:latest`) is a file conversion web app with
a job queue in Valkey. It runs in the `tools` namespace and is managed by
hand, outside Argo CD.

## Status

Not running. Owner decision 2026-12-08: keep as is.

## Deploy

```bash
kubectl diff -k virt01/manual/tools/stepifi
kubectl apply -k virt01/manual/tools/stepifi
kubectl rollout status deploy/stepifi -n tools
```

The Deployment uses `strategy: Recreate`. It needs Valkey at
`valkey.databases.svc.cluster.local:6379`.

## Secrets

None.

## Storage

PVCs `stepifi-uploads-pvc` and `stepifi-converted-pvc`, created by the
Kustomization. The pod has a Velero volume annotation, but there is no Velero
schedule for this app.

## Access

- [https://stepifi.k3s.nf.lab](https://stepifi.k3s.nf.lab), `nf-lab`
  certificate issuer, DNS pointing to `traefik.k3s.nf.lab` (port 3000).
- The Bull Board queue UI on port 3001 is only on Service `stepifi-svc`.
