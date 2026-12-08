#!/usr/bin/env bash
# Run a command with the keys of an OpenBao KV v2 secret added to its environment.
#
#   mcp/bao-env.sh <path> -- <command> [args...]
#   mcp/bao-env.sh workstation/arr-mcp -- python3 script.py
#
# <path> is relative to the KV mount (default "secret"; override with BAO_KV_MOUNT).
# Uses your own OpenBao login: run `bao login -method=userpass username=<you>` first.
# Values never touch disk or the command line. A variable already set in the
# environment is kept, so one computer can override a single value.
set -euo pipefail

usage() { echo "usage: $(basename "$0") <kv-path> -- <command> [args...]" >&2; exit 2; }
[[ $# -ge 3 && "$2" == "--" ]] || usage
kv_path="$1"; shift 2

export BAO_ADDR="${BAO_ADDR:-https://openbao.nf.lab}"
mount="${BAO_KV_MOUNT:-secret}"

for bin in bao jq; do
  command -v "$bin" >/dev/null 2>&1 || { echo "$bin is required." >&2; exit 1; }
done

if ! bao token lookup >/dev/null 2>&1; then
  echo "Not logged in to OpenBao at ${BAO_ADDR} (or the token expired)." >&2
  echo "Run: bao login -method=userpass username=<you>" >&2
  exit 1
fi

# NUL-separated key/value pairs: values are never parsed by the shell.
found=0
while IFS= read -r -d '' key && IFS= read -r -d '' value; do
  found=$((found + 1))
  [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || { echo "Skipping invalid variable name: $key" >&2; continue; }
  [[ -n "${!key+x}" ]] || export "$key=$value"
done < <(bao kv get -mount="$mount" -format=json "$kv_path" \
           | jq -j '.data.data | to_entries[] | "\(.key)\u0000\(.value | tostring)\u0000"')

if [[ "$found" -eq 0 ]]; then
  echo "Nothing read from ${mount}/${kv_path}: the secret is missing, empty, or not readable." >&2
  exit 1
fi

exec "$@"
