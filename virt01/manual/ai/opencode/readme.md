# OpenCode

OpenCode is an AI coding agent (image `opencode/opencode:latest`) that uses
OpenRouter, Ollama and GitHub. The manifests set no namespace;
`../create-secrets.sh` creates its Secret in `ai`. It is managed by hand,
outside Argo CD.

## Status

Not deployed. Owner decision 2026-12-08: keep as is. The Kustomization does
not build because it lists `../namespaces.yaml`, which does not exist
(`docs/deployment/CHECKLIST.md` section 3).

## Deploy

After fixing the Kustomization and creating the Secret:

```bash
kubectl kustomize virt01/manual/ai/opencode      # check it builds
kubectl apply -k virt01/manual/ai/opencode
```

## Dependencies and secrets

- Secret `opencode-secrets` (keys `openrouter-api-key`, `github-token`),
  created by hand as shown in `../create-secrets.sh`. There is no
  ExternalSecret yet.
- Calls OpenRouter and Ollama (`ollama.ai.svc.cluster.local:11434`).

## Storage and access

The `/workspace` volume is an `emptyDir`, so its content is lost when the pod
restarts. No PVC and no Velero schedule. No Ingress; ClusterIP Service
`opencode` on port 8080.
