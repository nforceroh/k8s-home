#!/usr/bin/env bash
# Compare a live Kubernetes Secret with an OpenBao KV v2 path, key by key.
# Prints key names and same/differs/missing only; values are never shown.
#
#   scripts/compare-secret-openbao.sh <namespace> <secret> <kv-path>
#   scripts/compare-secret-openbao.sh mail relayer-secrets mail/relayer
#
# Uses your kubectl context and your own `bao login`. Exit code 0 when every key
# matches, 1 when anything differs or is missing.
set -euo pipefail

[[ $# -eq 3 ]] || { echo "usage: $(basename "$0") <namespace> <secret> <kv-path>" >&2; exit 2; }
ns="$1"; secret="$2"; kv_path="$3"
export BAO_ADDR="${BAO_ADDR:-https://openbao.nf.lab}"
mount="${BAO_KV_MOUNT:-secret}"

k8s_json="$(kubectl get secret "$secret" -n "$ns" -o json)"
bao_json="$(bao kv get -mount="$mount" -format=json "$kv_path")"

result="$(jq -rn --argjson k "$k8s_json" --argjson b "$bao_json" '
  ($k.data // {} | map_values(@base64d)) as $live
  | ($b.data.data // {} | map_values(tostring)) as $bao
  | ([$live, $bao] | map(keys) | add | unique)[] as $key
  | if   ($live | has($key) | not) then "only-in-openbao  \($key)"
    elif ($bao  | has($key) | not) then "only-in-k8s      \($key)"
    elif $live[$key] == $bao[$key] then "same             \($key)"
    else                                "DIFFERS          \($key)"
    end')"

printf '%s\n' "$result"
if grep -qvE '^same ' <<< "$result"; then exit 1; fi
echo "All keys match."
