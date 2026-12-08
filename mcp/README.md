# Local MCP servers

This directory contains repo-local MCP server source references, launchers, and
setup guidance. Keep per-computer credentials outside this repository.
Future MCP servers should live under this directory and be registered in
[`.vscode/mcp.json`](../.vscode/mcp.json) using workspace-relative paths.

## Arr MCP

The [Knuckles-Team Arr MCP server](https://github.com/Knuckles-Team/arr-mcp) is
included as a Git submodule pinned to upstream commit
`d4babd8070ac8336634b8fc68fd3a661f70354f` (release `v2.3.4`). Its upstream
`uv.lock` is used when launched.

### Set up on this computer

1. Initialize the pinned upstream submodule if it was not cloned recursively:

   ```bash
   git submodule update --init --recursive
   ```

2. Install [`uv`](https://docs.astral.sh/uv/getting-started/installation/) and
   ensure it is available on `PATH`. The launcher also checks the existing
   `~/.local/share/k8s-home/uv/bin/uv` and `~/.local/bin/uv` locations.
3. Log in to OpenBao. The launcher reads every setting and API key from
   `secret/workstation/arr-mcp` with your own token, so nothing is stored in a
   file on this computer:

   ```bash
   export BAO_ADDR=https://openbao.nf.lab
   bao login -method=userpass username=admin
   ```

   The token is saved in `~/.vault-token`. When it expires, the server fails to
   start and its output says to log in again. A variable already set in the
   environment wins over OpenBao, so one computer can override a single value
   (for example `SSL_CERT_FILE`).
4. Open the repository in VS Code and enable the `arr-mcp` server when prompted.
   The workspace configuration launches it over stdio and disables telemetry.

The current service toggles enable Sonarr, Radarr, Prowlarr, and Seerr. Generic
raw-HTTP passthrough tools are not in the approved allowlist. Prowlarr
configuration and Seerr user or request data may contain sensitive information.
Keep VS Code tool approvals enabled, review writes carefully, and do not select
**Always Allow**.

### Change a setting or rotate a key

The keys are listed in [`.env.example`](.env.example). Update one value
without touching the others, then restart the server in VS Code:

```bash
bao kv patch -mount=secret workstation/arr-mcp RADARR_TOKEN=-   # reads the value from stdin
```

To load a complete env file (first setup, or a new computer moving off a file),
run this from the repository root:

```bash
jq -Rn -f mcp/env-to-json.jq /path/to/arr-mcp.env \
  | bao kv put -mount=secret workstation/arr-mcp -
bao kv get -mount=secret -format=json workstation/arr-mcp | jq '.data.data | keys'
```

Then delete the env file.

### Other scripts that need the same keys

[`bao-env.sh`](bao-env.sh) runs any command with an OpenBao secret in its
environment. For example, the media blocking-rules script:

```bash
mcp/bao-env.sh workstation/arr-mcp -- \
  python3 virt01/manual/media/scripts/configure_blocking_releases.py
```

### Adding another MCP server

Keep its server-specific launcher, pinned source/dependency reference, and
non-secret setup notes under `mcp/<server>/`. Add its stdio entry to
`.vscode/mcp.json` with paths rooted at `${workspaceFolder}`; keep its
credentials in OpenBao under `secret/workstation/<server>` and start it through
`bao-env.sh`. Add only a placeholder template to the repository.
Do not commit secrets, local virtual environments, or unpinned third-party
source.
