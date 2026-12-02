# OpenRouter transparent proxy

This manual deployment exposes `https://openrouter.nforcer.com` in the `tools`
namespace.

## Deploy

Deploy the proxy without API request mirroring:

```bash
make -C virt01/manual/tools/openrouter deploy
```

To enable request mirroring, deploy the mirror overlay:

```bash
make -C virt01/manual/tools/openrouter deploy-mirror
```

The mirror is opt-in. The no-mirror deployment does not create the
`request-logger` Deployment or Service.

## Browser mirroring

Browser requests to `https://openrouter.nforcer.com/` are proxied to
`https://openrouter.ai/` and do not receive an automatic redirect. The upstream
may issue its own redirects or use absolute URLs for authentication and assets.
The nginx response inserts a browser guard that rewrites exact
`Location.replace()` calls from `openrouter.ai` to `openrouter.nforcer.com`.
Authentication, OAuth, cookies, and upstream absolute URLs can still be unreliable
through a reverse proxy.

## Claude web redirect

`https://claude.nforcer.com` redirects browser requests to
`https://claude.ai`, preserving the original path and query string. This is a
redirect-only convenience URL; it does not proxy Claude sessions, authentication,
or OAuth flows.

## VS Code client settings

Use the following base URL with clients that support an OpenRouter provider:

```text
https://openrouter.nforcer.com/api/v1
```

Example Continue configuration:

```yaml
apiBase: https://openrouter.nforcer.com/api/v1
```

The client supplies its own OpenRouter API key. The proxy stores no key. Cline,
Roo, Copilot BYOK, and other clients need to be configured to use this base URL
instead of `https://openrouter.ai/api/v1`.

## Test

Set a key only for the streaming chat test:

```bash
export OPENROUTER_API_KEY='...'
make -C virt01/manual/tools/openrouter test
```

The script checks:

- `GET /api/v1/models` returns 200.
- `/` is proxied upstream and does not receive a local 302.
- `https://claude.nforcer.com/` returns 302 to `https://claude.ai/`.
- `POST /api/v1/chat/completions` with `stream: true` returns streamed chunks
  incrementally.

It prints the chat stream directly and does not save the key.

## Restrictions

The nginx configuration allows `/api/` only from:

- `10.0.0.0/8`
- `172.16.0.0/12`
- `192.168.0.0/16`
- `74.138.74.249/32`

All other sources receive a 403. Adjust these CIDRs in
`nginx-configmap.yaml` or the mirror overlay if needed.

The base nginx deployment has no mirror. When enabled, nginx mirrors `/api/`
subrequests to `request-logger:8080`; mirror responses are ignored and
`Authorization` is stripped before the mirrored request leaves nginx.

## Known limitations

- Clients hardcoded to `openrouter.ai` cannot use this deployment. Use
  `HTTPS_PROXY` with a Squid CONNECT proxy restricted to
  `.openrouter.ai:443` instead.
- OpenRouter website login and OAuth flows are not proxied.
- MCP, GitHub, web fetch, and other agent dependencies need their own route
  through the restricted network.
- Mirroring sees API keys unless `Authorization` is stripped. The mirror in
  this deployment strips that header, but it can still receive message and
  tool context in the request body.
- Mirroring API requests to another LLM provider can be billable.
