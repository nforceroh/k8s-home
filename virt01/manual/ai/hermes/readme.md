# Hermes

Hermes is an AI agent (image `nousresearch/hermes-agent:latest`) set up in
`configmap.yaml` to watch Home Assistant, IPMI/SNMP hardware and OPNsense, and
to send email alerts. The manifests set no namespace; `../create-secrets.sh`
creates its Secret in `ai`. It is managed by hand, outside Argo CD.

## Status

Not deployed. Owner decision 2026-12-08: keep as is. The Kustomization does
not build because it lists `../namespaces.yaml`, which does not exist
(`docs/deployment/CHECKLIST.md` section 3).

## Deploy

After fixing the Kustomization and creating the Secret:

```bash
kubectl kustomize virt01/manual/ai/hermes      # check it builds
kubectl apply -k virt01/manual/ai/hermes
```

## Dependencies and secrets

- Secret `hermes-secrets` (keys `openrouter-api-key`, `hass-token`), created
  by hand as shown in `../create-secrets.sh`. There is no ExternalSecret yet;
  the repository default is an ExternalSecret reading OpenBao.
- Calls OpenRouter, Ollama (`ollama.ai.svc.cluster.local:11434`), Home
  Assistant (`ha-ui.home-assistant`) and Postfix (`postfix-svc.mail`).

## Storage and access

No PVC and no Velero schedule. No Ingress; ClusterIP Service `hermes` on
port 8080.
