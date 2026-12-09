# Stirling-PDF

Stirling-PDF is a web app for working with PDF files (image
`harbor.nf.lab/proxy.docker.io/frooodle/s-pdf:latest-ultra-lite`). It runs in
the `tools` namespace and is managed by hand, outside Argo CD. Its objects
are named and labelled `stirling`.

## Status

Not running. Owner decision 2026-12-08: keep as is.

## Deploy

The Kustomization does not include `pvc.yaml`, so the PVCs must exist first.
They did not exist in the cluster on 2026-12-08; create them from `pvc.yaml`:

```bash
kubectl apply -f virt01/manual/tools/stirling-pdf/pvc.yaml
kubectl diff -k virt01/manual/tools/stirling-pdf
kubectl apply -k virt01/manual/tools/stirling-pdf
kubectl rollout status deploy/stirling -n tools
```

`configmap.yaml` is empty. `DOCKER_ENABLE_SECURITY` is `false`, so the app has
no login.

## Secrets

None.

## Storage

PVCs `pdf-config` (`/config`) and `pdf-ocr` (Tesseract data). No Velero
schedule.

## Access

[https://stirling.k3s.nf.lab](https://stirling.k3s.nf.lab), `nf-lab`
certificate issuer, DNS pointing to `traefik.k3s.nf.lab`. The Ingress sets
`ingressClassName: traefik` as an annotation, not in `spec`.
