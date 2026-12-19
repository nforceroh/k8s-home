# Hermes

Hermes is an AI agent (image `nousresearch/hermes-agent:latest`) set up in
`configmap.yaml` to watch Home Assistant, IPMI/SNMP hardware and OPNsense, and
to send email alerts. It runs in the `ai` namespace and is managed by hand,
outside Argo CD.

## Status

Not deployed.

## Deploy

```bash
kubectl kustomize virt01/manual/ai/hermes      # check it builds
kubectl apply -k virt01/manual/ai/hermes
kubectl get externalsecret hermes-secrets -n ai      # SecretSynced
kubectl rollout status deploy/hermes -n ai
```

## Dependencies and secrets

- ExternalSecret `hermes-secrets` reads `secret/ai/hermes` from the `openbao`
  ClusterSecretStore (keys `openrouter-api-key`, `hass-token`). OpenBao and
  the store must be ready first.
- **Push the secret before applying.** Create it with the guided walkthrough
  in the private repo (`scripts/hermes-secrets-wizard` in `k8s-home-secrets`,
  which writes `openbao/secret/ai/hermes.env`, pushes it with `bao-push` and
  commits), or by hand: edit the env file, `scripts/bao-push`, commit. Until
  the data exists in OpenBao, the ExternalSecret reports `SecretSyncedError`.
- Calls OpenRouter, Ollama (`ollama.ai.svc.cluster.local:11434`), Home
  Assistant (`ha-ui.home-assistant`) and Postfix (`postfix-svc.mail`).

## Storage and access

- The agent's memory and skills persist in `hermes-data-pvc` (5Gi,
  `openebs-zfspv-lz4`) mounted at `/opt/data`, the built-in memory provider's
  location. No Velero schedule.
- The web dashboard is at [https://hermes.k3s.nf.lab](https://hermes.k3s.nf.lab)
  (`nf-lab` certificate issuer, DNS pointing to `traefik.k3s.nf.lab`), served
  on port 9119 with OAuth skipped (`HERMES_DASHBOARD_INSECURE=true`) since
  Traefik fronts it. The API server listens on port 8642.

## Security context

The image starts as root and drops privileges itself via s6-overlay, so the
Deployment starts the container as root with only `SETUID`, `SETGID` and
`CHOWN` and remaps the runtime user to 1000 through `HERMES_UID`/`HERMES_GID`.
`allowPrivilegeEscalation: true` is required for that init sequence; seccomp
stays at `RuntimeDefault`. See
[the walkthrough this setup follows](https://sneekes.app/posts/hermes-agent-on-self-hosted-cluster/).

## Operational notes

- Hermes does not hot-reload its `config.yaml`; after changing MCP server
  configuration, recycle the pod (`kubectl rollout restart deploy/hermes -n ai`).

