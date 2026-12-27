# Hermes

Hermes is an AI agent (image `nousresearch/hermes-agent:latest`) set up in
`configmap.yaml` to watch Home Assistant, IPMI/SNMP hardware and OPNsense, and
to send email alerts. It runs in the `ai` namespace and is managed by hand,
outside Argo CD.

## Status

Deployed manually in `ai`; not managed by Argo CD.

## Deploy

```bash
kubectl kustomize virt01/manual/ai/hermes      # check it builds
kubectl apply -k virt01/manual/ai/hermes
kubectl get externalsecret hermes-secrets -n ai      # SecretSynced
kubectl rollout status deploy/hermes -n ai
kubectl exec -n ai deploy/hermes -- hermes webapp --status
```

## Dependencies and secrets

- ExternalSecret `hermes-secrets` reads `secret/ai/hermes` from the `openbao`
  ClusterSecretStore (keys `openrouter-api-key`, `HASS_TOKEN`, `HASS_URL`,
  `HERMES_DASHBOARD_BASIC_AUTH_USERNAME`, `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD`,
  `API_SERVER_KEY`; the Webapp refuses a non-loopback bind without a sign-in
  provider, and the pod will not start if any referenced key is missing).
  OpenBao and the store must be ready first. The `HERMES_DASHBOARD_BASIC_AUTH_*`
  names are still used by the gateway Webapp for the existing username/password
  sign-in; upstream discourages this provider outside an isolated LAN.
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
  read -r -p  "Webapp user: " U
  read -r -s -p "Webapp password: " P; echo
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
- The gateway Webapp is at [https://hermes.k3s.nf.lab](https://hermes.k3s.nf.lab)
  (`nf-lab` certificate issuer, DNS pointing to `traefik.k3s.nf.lab`), served
  on the existing port 9119 behind basic auth (the `HERMES_DASHBOARD_BASIC_AUTH_*`
  keys above). The standalone dashboard is disabled; the API server remains on
  port 8642. The Webapp shares the gateway's sessions and runs in the same
  process as the agent.
- The init container enables `webapp` and sets its public URL and Traefik
  proxy range in `/opt/data/config.yaml` without replacing the rest of the
  file. It seeds from the image's example only if the file does not exist.
  `10.244.231.128/25` covers the two Calico blocks currently assigned to
  `virt01` (Traefik is in `10.244.231.192/26`); if Traefik moves to a different
  block, update this range to include its new block so HTTPS is trusted and
  session cookies stay secure. Check with `kubectl get pods -n traefik -o wide`.
  `HERMES_GATEWAY_BOOTSTRAP_STATE=running` starts the gateway on a fresh PVC;
  it does not override a gateway deliberately stopped on an existing PVC.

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
- To check the Webapp and the legacy dashboard removal:

  ```bash
  kubectl exec -n ai deploy/hermes -- hermes webapp --status
  kubectl exec -n ai deploy/hermes -- hermes gateway migrate --backends
  kubectl exec -n ai deploy/hermes -- curl -fsS http://127.0.0.1:9119/api/status
  ```

  The Webapp status should report that it is serving port 9119; the migration
  report should no longer list an s6 dashboard. The status endpoint is
  unauthenticated for discovery, but the workspace and WebSockets require
  sign-in. See the upstream [Docker migration instructions](https://hermesagent.com/docs/user-guide/docker#moving-a-dashboard-backend-to-the-gateway).
- Home Assistant event filters live in `/opt/data/config.yaml` on the PVC, not
  in this repo: `platforms.homeassistant.extra` has `watch_domains`
  (`binary_sensor`, `climate`, `alarm_control_panel`) and `ignore_entities`
  (`sensor.uptime`); with none set the plugin drops every event
  ([plugin README](https://github.com/NousResearch/hermes-official-plugins/tree/main/homeassistant)).
  The file is owned by `hermes` and unreadable to container root, so run
  commands as `kubectl exec -n ai deploy/hermes -- /command/s6-setuidgid hermes ...`.
  `HASS_ENTITY_DENYLIST` (`configmap.yaml`) hides `lock.*` from the tools.

