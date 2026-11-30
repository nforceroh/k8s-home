#!/usr/bin/env bash
# Re-seal the pod-gateway TorGuard WireGuard secret straight from a TorGuard
# wg-quick .conf file, so no key is ever copied by hand or printed.
#
# Usage: scripts/reseal-torguard-wireguard.sh /path/to/torguard.conf
#
# Writes virt01/automated/torrent/pod-gateway/templates/torguard-wireguard-sealed.yaml.
# Review with `git diff --stat`, commit and push; Argo CD rolls the gateway.
# Then delete the .conf - it holds the private key.
set -euo pipefail
set +x # never trace: values below are secrets

CONF="${1:?usage: $0 /path/to/torguard.conf}"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$REPO_ROOT/virt01/automated/torrent/pod-gateway/templates/torguard-wireguard-sealed.yaml}"

[[ -r "$CONF" ]] || { echo "cannot read $CONF" >&2; exit 1; }
case "$(realpath "$CONF")" in
  "$REPO_ROOT"/*) git -C "$REPO_ROOT" check-ignore -q "$CONF" ||
    { echo "refusing: $CONF is inside the repo and not gitignored - move it out" >&2; exit 1; } ;;
esac

# First value of "Key = value" (case-insensitive key, whitespace-trimmed).
get() { awk -v k="$1" 'BEGIN{IGNORECASE=1} $0 ~ "^[[:space:]]*"k"[[:space:]]*=" {sub(/^[^=]*=[[:space:]]*/,""); sub(/[[:space:]]+$/,""); print; exit}' "$CONF"; }

PRIVATE_KEY="$(get PrivateKey)"
PUBLIC_KEY="$(get PublicKey)"
PRESHARED_KEY="$(get PresharedKey)"
ADDRESS="$(get Address)"
DNS="$(get DNS)"
ENDPOINT="$(get Endpoint)"
ENDPOINT_IP="${ENDPOINT%:*}"
ENDPOINT_PORT="${ENDPOINT##*:}"

missing=()
for v in PRIVATE_KEY PUBLIC_KEY ADDRESS DNS ENDPOINT_IP ENDPOINT_PORT; do
  [[ -n "${!v}" ]] || missing+=("$v")
done
((${#missing[@]} == 0)) || { echo "missing in $CONF: ${missing[*]}" >&2; exit 1; }
[[ "$ENDPOINT_PORT" =~ ^[0-9]+$ ]] || { echo "Endpoint port is not numeric" >&2; exit 1; }
for v in PRIVATE_KEY PUBLIC_KEY; do
  [[ ${#v} -eq 0 || "${!v}" =~ ^[A-Za-z0-9+/]{43}=$ ]] ||
    { echo "$v does not look like a WireGuard key (44-char base64)" >&2; exit 1; }
done

# The gateway NetworkPolicy only allows UDP 1443 out (values.yaml).
[[ "$ENDPOINT_PORT" == 1443 ]] ||
  echo "WARNING: endpoint port is $ENDPOINT_PORT; pod-gateway values.yaml only allows UDP 1443 (networkpolicies + VPN_TRAFFIC_PORT)" >&2

args=(
  --from-literal=WIREGUARD_PRIVATE_KEY="$PRIVATE_KEY"
  --from-literal=WIREGUARD_PUBLIC_KEY="$PUBLIC_KEY"
  --from-literal=WIREGUARD_ADDRESSES="$ADDRESS"
  --from-literal=WIREGUARD_ENDPOINT_IP="$ENDPOINT_IP"
  --from-literal=WIREGUARD_ENDPOINT_PORT="$ENDPOINT_PORT"
  --from-literal=DNS="$DNS"
)
[[ -n "$PRESHARED_KEY" ]] && args+=(--from-literal=WIREGUARD_PRESHARED_KEY="$PRESHARED_KEY")
KEEPALIVE="$(get PersistentKeepalive)"
[[ "$KEEPALIVE" =~ ^[0-9]+$ && "$KEEPALIVE" -gt 0 ]] &&
  args+=(--from-literal=WIREGUARD_PERSISTENT_KEEPALIVE_INTERVAL="${KEEPALIVE}s")

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
kubectl create secret generic torguard-wireguard --namespace torrent "${args[@]}" \
    --dry-run=client -o json |
  kubeseal --controller-name sealed-secrets --controller-namespace sealed-secrets \
    --scope cluster-wide --format yaml > "$tmp"
mv "$tmp" "$OUT"

echo "Sealed -> ${OUT#"$REPO_ROOT"/}"
echo "  endpoint: $ENDPOINT_IP:$ENDPOINT_PORT  address: $ADDRESS  dns: $DNS  preshared: $([[ -n "$PRESHARED_KEY" ]] && echo yes || echo no)  keepalive: ${KEEPALIVE:-none}"
echo "Next: git diff --stat; commit + push; then delete $CONF"
