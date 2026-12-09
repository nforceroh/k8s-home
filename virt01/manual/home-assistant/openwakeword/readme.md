# openWakeWord

openWakeWord is a Wyoming wake-word service for Home Assistant (image
`rhasspy/wyoming-openwakeword`; preloads `ok_nabu`, reads custom models from
`/custom`). It runs in the `home-assistant` namespace on an NVIDIA GPU
(`runtimeClassName: nvidia`) and is managed by hand, outside Argo CD.

## Status

Not running. Owner decision 2026-12-08: keep as is.

## Deploy

The Kustomization does not include `pvc.yaml`, so the PVCs must exist first.
They did not exist in the cluster on 2026-12-08; create them from `pvc.yaml`:

```bash
kubectl apply -f virt01/manual/home-assistant/openwakeword/pvc.yaml
kubectl diff -k virt01/manual/home-assistant/openwakeword
kubectl apply -k virt01/manual/home-assistant/openwakeword
kubectl rollout status deploy/openwakeword -n home-assistant
```

## Secrets

None.

## Storage and access

- PVCs `oww-data-pvc` (`/data`) and `oww-custom-pvc` (`/custom`). No Velero
  schedule.
- No Ingress. ClusterIP Service `oww-svc` on port 10400 (Wyoming protocol).
