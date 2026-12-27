import json
import os
import shutil
import subprocess
from pathlib import Path

home = Path("/opt/data")
config = home / "config.yaml"
if not config.exists():
    shutil.copyfile("/opt/hermes/cli-config.yaml.example", config)
    os.chmod(config, 0o640)


def get(key, missing_ok=False):
    result = subprocess.run(
        ["/opt/hermes/bin/hermes", "config", "get", key, "--json"],
        capture_output=True, text=True,
    )
    if result.returncode and missing_ok and (
        f"Config key not set: {key}" in result.stdout + result.stderr
    ):
        return None
    result.check_returncode()
    return json.loads(result.stdout)


def set_if_changed(key, value, missing_ok=False):
    if get(key, missing_ok) == value:
        return
    raw = value if isinstance(value, str) else json.dumps(value)
    subprocess.run(
        ["/opt/hermes/bin/hermes", "config", "set", key, raw],
        check=True,
    )


set_if_changed("webapp.enabled", True)
set_if_changed("webapp.host", "0.0.0.0")
set_if_changed("webapp.port", 9119)
set_if_changed("webapp.public_url", "https://hermes.k3s.nf.lab")

trusted = get("dashboard.trusted_proxies")
if trusted is None:
    trusted = []
elif isinstance(trusted, str):
    trusted = [trusted]
if not isinstance(trusted, list):
    raise ValueError("dashboard.trusted_proxies must be a list")
proxy = "10.244.231.128/25"
if proxy not in trusted:
    trusted.append(proxy)
set_if_changed("dashboard.trusted_proxies", trusted)

plugin = home / "plugin-data" / "agent-plugin-kubernetes-94abcb2d"
plugin.mkdir(parents=True, exist_ok=True)
(plugin / "work").mkdir(exist_ok=True)
cluster = plugin / "cluster.json"
desired = Path("/etc/hermes-kubernetes/cluster.json").read_text()
if not cluster.exists() or cluster.read_text() != desired:
    cluster.write_text(desired)
    os.chmod(cluster, 0o640)

mcp_dir = plugin / "cluster-mcp"
mcp_dir.mkdir(exist_ok=True)
for name in ("launch.sh", "server.toml"):
    target = mcp_dir / name
    desired = (Path("/etc/hermes-kubernetes") / name).read_text()
    if not target.exists() or target.read_text() != desired:
        target.write_text(desired)
        os.chmod(target, 0o640)

mcp = json.loads(Path("/etc/hermes-kubernetes/mcp.json").read_text())
set_if_changed("mcp_servers.kubernetes-cluster", mcp, missing_ok=True)
