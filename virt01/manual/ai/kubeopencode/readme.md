# KubeOpenCode

KubeOpenCode is an AI agent (image `ghcr.io/kubecodec/kubecodec:latest`) set
up in `configmap.yaml` to watch the cluster, tail logs and check Velero
schedules and backups. The manifests set no namespace; `../create-secrets.sh`
creates its Secrets in `ai`. It is managed by hand, outside Argo CD.

## Status

Not deployed. Owner decision 2026-12-08: keep as is. The Kustomization does
not build because it lists `../namespaces.yaml`, which does not exist
(`docs/deployment/CHECKLIST.md` section 3).

## Deploy

After fixing the Kustomization and creating the Secrets:

```bash
kubectl kustomize virt01/manual/ai/kubeopencode      # check it builds
kubectl apply -k virt01/manual/ai/kubeopencode
```

## Dependencies and secrets

- Secret `kubeopencode-secrets` (key `openrouter-api-key`), created by hand as
  shown in `../create-secrets.sh`. There is no ExternalSecret yet.
- Secret `kubeopencode-kubeconfig`, mounted at `/root/.kube`.
  `../create-secrets.sh` builds it from a workstation kubeconfig; review what
  access that grants before using it.
- The Deployment uses ServiceAccount `kubeopencode`, which this folder does
  not create.
- Calls OpenRouter and Ollama (`ollama.ai.svc.cluster.local:11434`).

## Storage and access

No PVC and no Velero schedule. No Ingress; ClusterIP Service `kubeopencode`
on port 8080.
