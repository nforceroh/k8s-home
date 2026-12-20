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
  ClusterSecretStore (keys `openrouter-api-key`, `HASS_TOKEN`, `HASS_URL`,
  `HERMES_DASHBOARD_BASIC_AUTH_USERNAME`, `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD`,
  `API_SERVER_KEY`; the dashboard refuses to start on 0.0.0.0 without the
  basic-auth pair, and the pod will not start if any key is missing). OpenBao and
  the store must be ready first.
- **Push the secret before applying.** Create it with the guided walkthrough
  in the private repo (`scripts/hermes-secrets-wizard` in `k8s-home-secrets`,
  which writes `openbao/secret/ai/hermes.env`, pushes it with `bao-push` and
  commits), or by hand: edit the env file, `scripts/bao-push`, commit. Until
  the data exists in OpenBao, the ExternalSecret reports `SecretSyncedError`.
- **Add or change keys by hand.** `bao kv put` replaces the whole entry, so use
  `bao kv patch` to add keys without losing the existing ones (the shell
  history keeps the values; prefix the command with a space or use the prompts
  below to avoid that):

  ```bash
  export BAO_ADDR="https://openbao.nf.lab"
  bao login -no-print -method=userpass username=admin   # prompts for the password
  bao kv get secret/ai/hermes                           # list the current keys
  read -r -p  "Dashboard user: " U
  read -r -s -p "Dashboard password: " P; echo
  bao kv patch secret/ai/hermes \
    HERMES_DASHBOARD_BASIC_AUTH_USERNAME="$U" \
    HERMES_DASHBOARD_BASIC_AUTH_PASSWORD="$P"
  unset U P
  ```

  The UI works too: open `https://openbao.nf.lab`, sign in with the
  **Username** method, then edit `secret/ai/hermes`. Then force a sync
  (`kubectl annotate externalsecret hermes-secrets -n ai force-sync=$(date +%s) --overwrite`)
  and `kubectl rollout restart deploy/hermes -n ai`. Keep the env file in
  `k8s-home-secrets` in step with OpenBao.
- Calls OpenRouter, Ollama (`ollama.ai.svc.cluster.local:11434`), Home
  Assistant (`ha-ui.home-assistant`) and Postfix (`postfix-svc.mail`).

## Storage and access

- The agent's memory and skills persist in `hermes-data-pvc` (5Gi,
  `openebs-zfspv-lz4`) mounted at `/opt/data`, the built-in memory provider's
  location. No Velero schedule.
- The web dashboard is at [https://hermes.k3s.nf.lab](https://hermes.k3s.nf.lab)
  (`nf-lab` certificate issuer, DNS pointing to `traefik.k3s.nf.lab`), served
  on port 9119 behind basic auth (the `HERMES_DASHBOARD_BASIC_AUTH_*` keys
  above). The API server listens on port 8642.

## Security context

The image starts as root and drops privileges itself via s6-overlay, so the
Deployment starts the container as root with only `SETUID`, `SETGID`, `CHOWN`
and `FOWNER` (the init script `chmod`s `/run/hermes-service` after chowning it
to `hermes`, which needs `FOWNER`) and remaps the runtime user to 1000 through
`HERMES_UID`/`HERMES_GID`.
`allowPrivilegeEscalation: true` is required for that init sequence; seccomp
stays at `RuntimeDefault`. See
[the walkthrough this setup follows](https://sneekes.app/posts/hermes-agent-on-self-hosted-cluster/).

## Operational notes

- Hermes does not hot-reload its `config.yaml`; after changing MCP server
  configuration, recycle the pod (`kubectl rollout restart deploy/hermes -n ai`).
- Home Assistant event filters live in `/opt/data/config.yaml` on the PVC, not
  in this repo: `platforms.homeassistant.extra` has `watch_domains`
  (`binary_sensor`, `climate`, `alarm_control_panel`) and `ignore_entities`
  (`sensor.uptime`); with none set the plugin drops every event
  ([plugin README](https://github.com/NousResearch/hermes-official-plugins/tree/main/homeassistant)).
  The file is owned by `hermes` and unreadable to container root, so run
  commands as `kubectl exec -n ai deploy/hermes -- /command/s6-setuidgid hermes ...`.
  `HASS_ENTITY_DENYLIST` (`configmap.yaml`) hides `lock.*` from the tools.

