# Piper

Piper is a Wyoming text-to-speech service for Home Assistant (image
`slackr31337/wyoming-piper-gpu:latest`, voice `en-us-libritts-high`). It runs
in the `home-assistant` namespace on an NVIDIA GPU (`runtimeClassName: nvidia`)
and is managed by hand, outside Argo CD.

## Status

Not running. Owner decision 2026-12-08: keep as is.

## Deploy

The Kustomization does not include `pvc.yaml`, so the PVC must exist first.
It did not exist in the cluster on 2026-12-08; create it from `pvc.yaml`:

```bash
kubectl apply -f virt01/manual/home-assistant/piper/pvc.yaml
kubectl diff -k virt01/manual/home-assistant/piper
kubectl apply -k virt01/manual/home-assistant/piper
kubectl rollout status deploy/piper -n home-assistant
```

## Secrets

None.

## Storage and access

- PVC `piper-data-pvc` (`/data`). No Velero schedule.
- No Ingress. ClusterIP Service `piper-svc` on port 10200 (Wyoming protocol).
