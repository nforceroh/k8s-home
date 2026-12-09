# LocalAI

LocalAI serves local models through an OpenAI-compatible API on an NVIDIA GPU
(`runtimeClassName: nvidia`, image `localai/localai:master-gpu-nvidia-cuda-12`).
It runs in the `ai` namespace and is managed by hand, outside Argo CD.

## Status

Running (Deployment `localai`).

## Deploy or update

```bash
kubectl diff -k virt01/manual/ai/local-ai
kubectl apply -k virt01/manual/ai/local-ai
kubectl rollout status deploy/localai -n ai
```

The Deployment uses `strategy: Recreate`.

## Secrets

None.

## Storage

The Kustomization creates four PVCs: `localai-models-pvc`,
`localai-backends-pvc`, `localai-config-pvc` and `localai-data-pvc`. The live
`localai-models-pvc` is 300Gi; `pvc.yaml` asks for 50Gi. No Velero schedule.

`settings.json` is not part of the Kustomization.

## Access

[https://localai.k3s.nf.lab](https://localai.k3s.nf.lab), `nf-lab`
certificate issuer, DNS pointing to `traefik.k3s.nf.lab`.
