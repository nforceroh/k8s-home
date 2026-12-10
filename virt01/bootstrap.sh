#!/bin/bash
# Bootstrap Argo CD on virt01. See docs/deployment/README.md (phases 3 to 5).
#
# Safe to rerun: every step checks first and skips what already exists.
#
#   SEALED_SECRETS_KEY_DIR   folder with nf-lab.crt and nf-lab.key
#                            (default: ~/repositories/k8s-home-secrets/sealed-secrets)
#   SKIP_SEALED_KEY=1        continue without restoring the sealed-secrets key
#                            (only for a throwaway test cluster: nothing in git will decrypt)
#   ARGOCD_ADMIN_VALUES      Helm values with the Argo CD admin password hash
#                            (default: ~/repositories/k8s-home-secrets/argocd/admin-password-values.yaml).
#                            When missing, Argo CD generates a password in argocd-initial-admin-secret.
set -euo pipefail

cd "$(dirname "$0")"     # paths below are relative to virt01/

# Keep these in step with the charts in this repository:
CALICO_VERSION=v3.32.1          # appsConfigurator-operators.yaml, calico-operator
PROM_OPERATOR_VERSION=v0.95.2   # appVersion of kube-prometheus-stack (automated/monitoring)
SEALED_SECRETS_KEY_DIR="${SEALED_SECRETS_KEY_DIR:-$HOME/repositories/k8s-home-secrets/sealed-secrets}"
ARGOCD_ADMIN_VALUES="${ARGOCD_ADMIN_VALUES:-$HOME/repositories/k8s-home-secrets/argocd/admin-password-values.yaml}"

echo "=== Bootstrap Argo CD on $(kubectl config current-context) ==="

if ! command -v helm &> /dev/null; then
    echo "helm is required: https://helm.sh/docs/intro/install/" >&2
    exit 1
fi

echo "=== Adding Helm repos ==="
helm repo add argo https://argoproj.github.io/argo-helm 2>/dev/null || true
helm repo add projectcalico https://docs.tigera.io/calico/charts 2>/dev/null || true
helm repo update

# --- CNI ----------------------------------------------------------------------
# Argo CD cannot start without a pod network, so Calico is applied here once.
# Argo CD adopts it afterwards (Application calico-operator). helm template is
# used instead of helm install so no Helm release record is left behind.
if kubectl get installation.operator.tigera.io default &> /dev/null; then
    echo "=== Calico already installed: skipping ==="
else
    echo "=== Installing Calico ${CALICO_VERSION} ==="
    kubectl create namespace tigera-operator --dry-run=client -o yaml | kubectl apply -f -
    calico_manifest="$(mktemp)"
    trap 'rm -f "$calico_manifest"' EXIT
    helm template calico-operator projectcalico/tigera-operator \
        --version "${CALICO_VERSION}" -n tigera-operator \
        -f automated/operators/calico/values.yaml > "$calico_manifest"
    # The chart has no CRDs: the operator creates them when it starts (-manage-crds).
    # Pass 1 creates the operator; its custom resources fail until the CRDs exist.
    kubectl apply --server-side -f "$calico_manifest" || true
    kubectl wait --for=condition=available --timeout=180s deployment/tigera-operator -n tigera-operator
    until kubectl get crd installations.operator.tigera.io &> /dev/null; do sleep 5; done
    kubectl wait --for=condition=established --timeout=120s crd/installations.operator.tigera.io
    # Pass 2 creates the Installation and the other Calico custom resources
    # (their CRDs can appear a few seconds apart, so retry).
    for attempt in 1 2 3 4 5 6; do
        kubectl apply --server-side -f "$calico_manifest" && break
        [[ $attempt -eq 6 ]] && { echo "Calico custom resources could not be applied." >&2; exit 1; }
        sleep 10
    done
    echo "Waiting for the node to become Ready..."
    kubectl wait --for=condition=Ready node --all --timeout=600s
fi

# --- Sealed Secrets key ---------------------------------------------------------
# Must exist before the controller starts, or it generates a new key and nothing
# sealed in git decrypts.
if kubectl get secret nf-lab -n sealed-secrets &> /dev/null; then
    echo "=== Sealed Secrets key nf-lab present: skipping ==="
elif [[ -f "${SEALED_SECRETS_KEY_DIR}/nf-lab.crt" && -f "${SEALED_SECRETS_KEY_DIR}/nf-lab.key" ]]; then
    echo "=== Restoring Sealed Secrets key nf-lab ==="
    kubectl create namespace sealed-secrets --dry-run=client -o yaml | kubectl apply -f -
    kubectl -n sealed-secrets create secret tls nf-lab \
        --cert="${SEALED_SECRETS_KEY_DIR}/nf-lab.crt" --key="${SEALED_SECRETS_KEY_DIR}/nf-lab.key"
    kubectl -n sealed-secrets label secret nf-lab sealedsecrets.bitnami.com/sealed-secrets-key=active
    # If the controller is already running, it must restart to load the key
    kubectl -n sealed-secrets delete pod -l app.kubernetes.io/name=sealed-secrets --ignore-not-found
elif [[ "${SKIP_SEALED_KEY:-}" == "1" ]]; then
    echo "=== WARNING: no Sealed Secrets key restored (SKIP_SEALED_KEY=1) ===" >&2
else
    echo "Sealed Secrets key not found in ${SEALED_SECRETS_KEY_DIR} (nf-lab.crt, nf-lab.key)." >&2
    echo "Set SEALED_SECRETS_KEY_DIR, or SKIP_SEALED_KEY=1 for a throwaway cluster." >&2
    exit 1
fi

# --- Prometheus Operator CRDs ---------------------------------------------------
# Several charts (Traefik, Argo CD) render ServiceMonitor/PrometheusRule objects and
# fail without these CRDs. kube-prometheus-stack manages them once it is synced.
if kubectl get crd servicemonitors.monitoring.coreos.com &> /dev/null; then
    echo "=== Prometheus Operator CRDs present (managed by kube-prometheus-stack): skipping ==="
else
    echo "=== Installing Prometheus Operator CRDs ${PROM_OPERATOR_VERSION} ==="
    kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply --server-side \
        -f "https://github.com/prometheus-operator/prometheus-operator/releases/download/${PROM_OPERATOR_VERSION}/stripped-down-crds.yaml"
fi

# --- Argo CD ------------------------------------------------------------------------
# The chart installs its own CRDs (crds.install: true). After an etcd restore the CRDs
# already exist; label them so Helm adopts them instead of failing.
for crd in applications.argoproj.io appprojects.argoproj.io applicationsets.argoproj.io; do
    if kubectl get crd "$crd" &> /dev/null; then
        kubectl label crd "$crd" app.kubernetes.io/managed-by=Helm --overwrite
        kubectl annotate crd "$crd" meta.helm.sh/release-name=argocd --overwrite
        kubectl annotate crd "$crd" meta.helm.sh/release-namespace=argocd --overwrite
    fi
done

echo "=== Installing Argo CD ==="
ARGOCD_VALUES=(--values argocd/values.yaml)
if [[ -f "$ARGOCD_ADMIN_VALUES" ]]; then
    ARGOCD_VALUES+=(--values "$ARGOCD_ADMIN_VALUES")
else
    echo "=== WARNING: $ARGOCD_ADMIN_VALUES not found; the admin password will be the generated one:" >&2
    echo "    kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d" >&2
fi
helm dependency update argocd
helm upgrade --install argocd ./argocd \
    -n argocd \
    --create-namespace \
    --wait \
    --timeout 300s \
    "${ARGOCD_VALUES[@]}"

kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=argocd-server -n argocd --timeout=120s

echo ""
echo "=== Done ==="
echo "Argo CD: https://argo.k3s.nf.lab once Traefik, cert-manager and DNS have synced."
echo "Until then: kubectl port-forward -n argocd svc/argocd-server 8080:80"
echo "Next: runbook phase 6 (verify), then restore OpenBao (phase 7)."
