# k8s-home

**Rebuilding the lab?** Start with the runbook in
[`docs/deployment/`](docs/deployment/README.md).

## Freeze a Helm chart dependency

Add the dependency name to `EXCLUDED_CHARTS` in `updatecli/chart_bumper.py`. The chart bumper skips excluded dependencies in both diff and apply mode, leaving the current `version` unchanged. Remove the name from the list to resume automatic bumps.

## Prep workstation

```bash
git clone --recurse-submodules git@github.com:nforceroh/k8s-home.git
```

## Local Arr MCP

See [`mcp/README.md`](mcp/README.md) for the repo-local Arr MCP setup and
instructions for adding future MCP servers.

## Install ansible and tools to WSL instance

```bash
sudo apt update
# Install Ansible
sudo apt install ansible kubectl -y
# Install Helm
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | sudo bash
```

## Bootstrap Argo CD

See phase 5 of the [rebuild runbook](docs/deployment/README.md).

## Secrets

App secrets live in OpenBao and reach the cluster through the External Secrets
Operator: see
[`virt01/automated/operators/external-secrets/readme.md`](virt01/automated/operators/external-secrets/readme.md).
Sealed Secrets is kept only for the secrets needed before OpenBao is running.

### Seal a secret (kubeseal)

The controller is `sealed-secrets` in namespace `sealed-secrets`. Its key,
`nf-lab`, is backed up in `k8s-home-secrets/sealed-secrets/`; phase 4 of the
runbook restores it. Install a `kubeseal` matching the controller (0.41.x):

```bash
KUBESEAL_VERSION=0.41.2
curl -fsSL "https://github.com/bitnami-labs/sealed-secrets/releases/download/v${KUBESEAL_VERSION}/kubeseal-${KUBESEAL_VERSION}-linux-amd64.tar.gz" \
  | tar -xz -C /tmp kubeseal
sudo install -m 755 /tmp/kubeseal /usr/local/bin/kubeseal
```

Seal against the live controller, or offline with the backed-up certificate:

```bash
kubectl create secret generic <name> -n <namespace> --from-env-file=<file> \
  --dry-run=client -o yaml \
  | kubeseal --format yaml --controller-name sealed-secrets --controller-namespace sealed-secrets \
  > <name>-sealed.yaml

# offline
kubeseal --format yaml --cert ~/repositories/k8s-home-secrets/sealed-secrets/nf-lab.crt < secret.yaml > secret-sealed.yaml
```

## Fix UNBOUND PV

```bash
for p in `oc get pv|grep pvc|awk '{print $1}'`; do oc patch pv $p -p '{"spec":{"claimRef":{"uid":null}}}';done
```

## Fix Lost PVC

```bash
oc get pvc -A|grep -v NAMES|grep Lost|awk '{print "oc annotate pvc "$2" -n "$1" pv.kubernetes.io/bind-completed-"}'
```