# qui

[qui](https://getqui.com/docs/getting-started/docker/) is a qBittorrent web UI
and automation service. It runs in the `torrent` namespace and is managed by
hand, outside Argo CD.

## Status

Manifests added; not deployed by this change.

## Deploy or update

Apply `../namespace.yaml` first if the `torrent` namespace does not exist.
The Kustomization creates the PVC on a fresh install.

```bash
kubectl diff -k virt01/manual/torrent/qui
kubectl apply -k virt01/manual/torrent/qui
kubectl rollout status deploy/qui -n torrent
kubectl get certificate qui-cert-tls -n torrent
```

The image is pinned to upstream release `v1.40.0` and its GHCR digest.
Update both together. The Deployment uses `Recreate` and one replica for
the SQLite database. The pod runs directly as UID/GID `3000` and does not
opt into the torrent VPN. The internal ingress serves HTTPS and the session
cookie is HTTPS-only.

## First login and integrations

Open [https://qui.k3s.nf.lab](https://qui.k3s.nf.lab) and create the admin
account on first run. The ingress is internal, but anyone who can reach it
can claim the initial account before setup; do this promptly.

Add qBittorrent in **Settings → Instances**:

| Field | Value |
| --- | --- |
| URL | `http://qbittorrent-svc.torrent.svc.cluster.local:8080` |
| Authentication | Use the existing qBittorrent WebUI credentials |
| Local file access | Enable for the shared `/data` mount |

The qBittorrent instance is currently the test client; it is not wired into
Sonarr or Radarr (they still use Deluge). The torrent host path is mounted
at `/data` in both pods. It is writable: qui features such as orphan scan
and cross-seed can modify files, so enable automations deliberately.

To connect [Arr Dashboard](../arr-dashboard/readme.md), create a qui API key
in **Settings → API keys**, then add a `qui` service in Arr Dashboard under
**Settings → Services → Add Service** using
`http://qui-svc.torrent.svc.cluster.local:7476`. Use a qui API key, not a
client-proxy key. Keep it out of this repository. For optional webhook
registration, Arr Dashboard's callback must also be reachable from qui; its
current public URL is `https://dash.k3s.nf.lab`.

## Storage and secrets

- PVC `qui-pvc` (`/config`, 10Gi), included in the Kustomization, uses
  `openebs-zfspv-lz4`. It holds `config.toml`, the default SQLite database
  `qui.db`, and the generated session secret. Preserve it across restarts
  and restores: changing the session secret breaks stored instance password
  decryption. No Kubernetes Secret is needed for the generated key.
- Host path `/mnt/hdd01/torrent` (`/data`), shared with qBittorrent.
  The host path is excluded from Velero volume backups.
- No Velero schedule is configured. The pod annotates `qui-config` for
  backup tooling; for a consistent offline file backup, stop qui cleanly and
  preserve the entire PVC, including SQLite WAL/SHM files if present.

## Access

[https://qui.k3s.nf.lab](https://qui.k3s.nf.lab), `nf-lab` certificate
issuer, DNS pointing to `traefik.k3s.nf.lab`. The Service exposes port `7476`.
