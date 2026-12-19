# OpenCode

OpenCode is an AI coding agent (image `ghcr.io/anomalyco/opencode:2.0.0`) that
uses OpenRouter, Ollama and GitHub. It runs the OpenCode web server in the
`ai` namespace and is managed by hand, outside Argo CD.

## Status

Not deployed.

## Deploy

After making sure `opencode-secrets` exists with `openrouter-api-key`,
`github-token`, and `opencode-password`:

```bash
kubectl kustomize virt01/manual/ai/opencode      # check it builds
kubectl apply -k virt01/manual/ai/opencode
```

## Dependencies and secrets

- Secret `opencode-secrets` (keys `openrouter-api-key`, `github-token`,
  `opencode-password`). Keep its values in the established secret-management
  workflow; do not commit them here.
- Calls OpenRouter and Ollama (`ollama.ai.svc.cluster.local:11434`).

## Storage and access

- OpenCode data and global config persist in `opencode-data-pvc` and
  `opencode-config-pvc`. `/workspace` remains an `emptyDir`, so its content is
  lost when the pod restarts.
- No Velero schedule. No Ingress; ClusterIP Service `opencode` listens on
  port 8080 and forwards to the web server on port 4096.
