#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${OPENROUTER_PROXY_URL:-https://openrouter.nforcer.com}"

models_url="${BASE_URL}/api/v1/models"
models_headers="$(mktemp)"
trap 'rm -f "${models_headers}"' EXIT

models_args=(-sS -D "${models_headers}" -o /dev/null)
if [[ -n "${OPENROUTER_API_KEY:-}" ]]; then
  models_args+=(-H "Authorization: Bearer ${OPENROUTER_API_KEY}")
fi

echo "Checking models endpoint..."
curl "${models_args[@]}" "${models_url}"
models_status="$(awk '$1 ~ /^HTTP\// { status=$2 } END { print status }' "${models_headers}")"
[[ "${models_status}" == "200" ]] || {
  echo "Expected 200 from ${models_url}, got ${models_status:-unknown}" >&2
  exit 1
}

echo "Checking proxied website root..."
root_headers="$(mktemp)"
root_html="$(mktemp)"
trap 'rm -f "${models_headers}" "${root_headers}" "${root_html}"' EXIT
root_status="$(curl -sS -D "${root_headers}" -o "${root_html}" -w '%{http_code}' "${BASE_URL}/")"
[[ "${root_status}" != "301" && "${root_status}" != "302" && "${root_status}" =~ ^2 ]] || {
  echo "Expected a proxied 2xx website response, got ${root_status}" >&2
  exit 1
}
grep -q 'Location.prototype.replace' "${root_html}" || {
  echo "Expected the browser origin guard on ${BASE_URL}/" >&2
  exit 1
}

claude_base_url="${BASE_URL/openrouter.nforcer.com/claude.nforcer.com}"
echo "Checking Claude website redirect..."
claude_headers="$(curl -sS -I "${claude_base_url}/")"
grep -Eq '^HTTP/.* 302' <<<"${claude_headers}"
grep -Eqi '^Location: https://claude\.ai/' <<<"${claude_headers}"

if [[ -z "${OPENROUTER_API_KEY:-}" ]]; then
  echo "OPENROUTER_API_KEY is not set; skipping streaming chat test." >&2
  exit 0
fi

echo "Checking streaming chat completion..."
curl -N --no-buffer -sS \
  -H "Authorization: Bearer ${OPENROUTER_API_KEY}" \
  -H "Content-Type: application/json" \
  -d '{"model":"openrouter/auto","messages":[{"role":"user","content":"Reply with exactly one short word."}],"stream":true,"max_tokens":16}' \
  "${BASE_URL}/api/v1/chat/completions"
