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

## bootstrap argocd...

## kubeseal

```bash
# https://github.com/bitnami-labs/sealed-secrets/blob/main/docs/bring-your-own-certificates.md
# generate own cert
export PRIVATEKEY="mytls.key"
export PUBLICKEY="mytls.crt"
export NAMESPACE="sealed-secrets"
export SECRETNAME="mycustomkeys"
openssl req -x509 -days 3650 -nodes -newkey rsa:4096 -keyout "$PRIVATEKEY" -out "$PUBLICKEY" -subj "/CN=sealed-secret/O=sealed-secret"

# Create a tls k8s secret, using your recently created RSA key pair
kubectl -n "$NAMESPACE" create secret tls "$SECRETNAME" --cert="$PUBLICKEY" --key="$PRIVATEKEY"
kubectl -n "$NAMESPACE" label secret "$SECRETNAME" sealedsecrets.bitnami.com/sealed-secrets-key=active

# Deleting the controller Pod is needed to pick the new keys
kubectl -n  "$NAMESPACE" delete pod -l app.kubernetes.io/name=sealed-secrets

# See the new certificates (private keys) in the controller logs
kubectl -n "$NAMESPACE" logs -l app.kubernetes.io/name=sealed-secrets

wget https://github.com/bitnami-labs/sealed-secrets/releases/download/v0.27.1/kubeseal-0.27.1-linux-amd64.tar.gzta
sudo install -m 755 kubeseal /usr/local/bin/kubeseal

kubeseal  --controller-name sealed-secrets --controller-namespace common

kubectl create -f cert-manager.yaml -o yaml --dry-run=client|kubeseal --controller-name sealed-secrets --controller-namespace common > cert-manager-sealed.yaml
```

## Fix UNBOUND PV

```bash
for p in `oc get pv|grep pvc|awk '{print $1}'`; do oc patch pv $p -p '{"spec":{"claimRef":{"uid":null}}}';done
```

## Fix Lost PVC

```bash
oc get pvc -A|grep -v NAMES|grep Lost|awk '{print "oc annotate pvc "$2" -n "$1" pv.kubernetes.io/bind-completed-"}'
```