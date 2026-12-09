# Whisper

Whisper is a Wyoming speech-to-text service for Home Assistant (image
`ghcr.io/xpenno255/wyoming-whisper-cuda:latest`, model `medium`, English). It
runs in the `home-assistant` namespace on an NVIDIA GPU
(`runtimeClassName: nvidia`) and is managed by hand, outside Argo CD.

## Status

Not running. Owner decision 2026-12-08: keep as is.

## Deploy

The Kustomization does not include `pvc.yaml`, so the PVC must exist first.
It did not exist in the cluster on 2026-12-08; create it from `pvc.yaml`:

```bash
kubectl apply -f virt01/manual/home-assistant/whisper/pvc.yaml
kubectl diff -k virt01/manual/home-assistant/whisper
kubectl apply -k virt01/manual/home-assistant/whisper
kubectl rollout status deploy/whisper -n home-assistant
```

## Secrets

None.

## Storage and access

- PVC `whisper-data-pvc` (`/data`, models are downloaded there). No Velero
  schedule.
- No Ingress. ClusterIP Service `whisper-svc` on port 10300 (Wyoming protocol).
