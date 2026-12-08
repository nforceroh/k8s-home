# Repository Guide

## Deployment Ownership

- `virt01/automated/` contains applications managed through GitOps by Argo CD. Make desired-state changes in this repository and follow the app's existing Helm or Kubernetes-manifest structure. Argo CD reconciles these files to the cluster.
- `virt01/manual/` contains applications deployed and maintained manually, outside Argo CD. Follow the instructions and deployment method documented for each app; do not assume Argo CD will apply changes there.
- `virt01/deprecated/` contains retired or superseded app material. Treat it as historical unless a task explicitly targets it.

## Repository Map

- `virt01/argocd/` and `virt01/appsConfigurator/` configure Argo CD and application discovery. Changes here can affect how apps are installed or reconciled.
- `ansible-k8s/` holds unmaintained Ansible roles kept for reference; host setup follows `ref/k8s-install-ubuntu/readme.md`.
- `ref/` holds operational notes, reference configurations, and supporting scripts.
- `scripts/` contains repository utilities; `updatecli/` contains chart-update automation.
- `README.md` contains workstation setup and operational procedures.
- `docs/deployment/` holds the rebuild runbook, the manual-app inventory and the review checklist.

## Working in This Repository

- Before changing an app, inspect its local README, chart or manifests, and a neighboring app with the same deployment style.
- For `virt01/automated/`, change the checked-in desired state rather than making an untracked live-cluster change. Check the relevant Argo CD ApplicationSet when changing app discovery or ownership.
- For `virt01/manual/`, preserve the app's manual deployment workflow and update its documentation when the procedure changes.
- Keep credentials and other secrets in the repository's established secret-management workflow; do not add plaintext credentials.
- Validate with the tools appropriate to the changed files, such as `helm lint` and `helm template` for charts, `kustomize build` for Kustomize apps, or Ansible syntax checks for playbooks and roles. State any checks that could not be run.

## Agent skills

### Issue tracker

Issues are tracked on GitHub. See `docs/agents/issue-tracker.md`.

### Triage labels

Default triage labels are used: needs-triage, needs-info, ready-for-agent, ready-for-human, wontfix. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout. See `docs/agents/domain.md`.

### AI Agents

Manifests for AI agents (KubeOpenCode, Hermes, OpenCode) are in
`virt01/manual/ai/`, managed outside Argo CD. As of 2026-12-08 they are not
deployed and their Kustomizations do not build (missing `../namespaces.yaml`);
see `docs/deployment/CHECKLIST.md` section 3.

## Secret Management

App secrets live in OpenBao and reach the cluster through the External Secrets
Operator. Do not add plaintext credentials to this repository.

- **Default:** add an `ExternalSecret` next to the app's manifests that reads
  `secret/<namespace>/<app>` (one level deeper, `<namespace>/<app>/<secret>`,
  when an app has several Secrets) from the `openbao` ClusterSecretStore. Keep
  the Kubernetes key names verbatim. Pattern and cut-over steps:
  `virt01/automated/operators/external-secrets/readme.md`.
- **Writing values** is done by a person with `bao kv put` (or `bao kv patch`);
  never put secret values in commands, files or commit messages you generate.
- **Sealed Secrets** is only for what must exist before OpenBao runs (Velero's
  `cf-credentials`, the cert-manager TSIG key, smallstep, and OpenBao's own
  `openbao-static-seal` / `openbao-bootstrap`). Seal with `kubeseal` against the
  `sealed-secrets` controller in namespace `sealed-secrets`, and keep the source
  material in the private repository `~/repositories/k8s-home-secrets`.
- **Workstation tools** read their secrets from `secret/workstation/<tool>` with
  `mcp/bao-env.sh <path> -- <command>`.
- **Manual apps:** when replacing a SealedSecret with an ExternalSecret, the old
  SealedSecret must be deleted from the cluster by hand (Argo CD does not prune
  manual apps); until then ESO reports `SecretSyncedError`. Compare values with
  `scripts/compare-secret-openbao.sh` first.

## Certificates and DNS

### Certificate issuers

Choose the `ClusterIssuer` based on the hostname:

- Use `nf-lab` for internal `nf.lab` names. It requests certificates from the
  internal ACME service at `https://ca.nf.lab/acme/acme/directory` and uses
  RFC2136 DNS-01 updates against `10.0.0.2`.
- Use `letsencrypt-production` for public `nforcer.com` names. It requests
  production Let's Encrypt certificates and uses Cloudflare DNS-01.

Set `cert-manager.io/cluster-issuer` on an Ingress, or use the same issuer name
with `issuerRef.kind: ClusterIssuer` in a `Certificate`. Issuer definitions
are in `virt01/automated/operators/cert-manager/templates/clusterIssuers.yaml`.

### DNS records

Two ExternalDNS releases watch `Ingress`, `Service`, and ExternalDNS
`DNSEndpoint` resources. Domain filters keep their zone ownership separate:

- `external-dns-pdns` manages `nf.lab`, `k3s.nf.lab`, and `test.nf.lab` through
  PowerDNS at `10.0.0.2:8081`.
- `external-dns-cf` manages `nforcer.com` through Cloudflare.

Both use TXT records for ownership (`txtOwnerId: k8s`, `txtPrefix: txt-`) and
`policy: sync`. Set `external-dns.kubernetes.io/target` on an Ingress when its
record should point to a specific target; for example, internal ingress
records point to `traefik.k3s.nf.lab`, while public ones can point to
`dual.nforcer.com`.

cert-manager uses `10.0.0.1` as its recursive DNS resolver for DNS-01 checks.
The ExternalDNS provider and zone settings are in the corresponding
`virt01/automated/operators/external-dns-*/values.yaml` files.
