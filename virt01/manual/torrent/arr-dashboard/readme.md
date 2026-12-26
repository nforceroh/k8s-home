# Arr Dashboard

[Arr Dashboard](https://github.com/Kha-kis/arr-dashboard) is a unified
dashboard for Sonarr, Radarr, Prowlarr and other media services. It runs in
the `torrent` namespace and is managed by hand, outside Argo CD.

## Status

Manifests added; not deployed by this change.

## Deploy or update

Apply `../namespace.yaml` first if the `torrent` namespace does not exist.
The Kustomization creates the PVC on a fresh install.

```bash
kubectl diff -k virt01/manual/torrent/arr-dashboard
kubectl apply -k virt01/manual/torrent/arr-dashboard
kubectl rollout status deploy/arr-dashboard -n torrent
kubectl get certificate dash-cert-tls -n torrent
```

The image is pinned to upstream release `2.25.4` and its Docker Hub digest.
Update both together. The Deployment uses `Recreate` and one replica:
upstream does not support multiple containers sharing the same database.
The pod runs as UID/GID `3000`; the PVC's `fsGroup` provides write access
without running the app as root. The pod does not opt into `pod-gateway`:
it needs access to cluster services and external integrations, not the
torrent VPN. The exec probes use the image's own combined Web/API health check.

## First login and integrations

Open [https://dash.k3s.nf.lab](https://dash.k3s.nf.lab)
and create the admin account on first run. The ingress is internal, but
anyone who can reach it can claim the initial account before setup; do this
promptly. Configure integrations under Settings:

| Service | Internal URL |
| --- | --- |
| Sonarr | `http://sonarr-svc.media.svc.cluster.local:8989` |
| Radarr | `http://radarr-svc.media.svc.cluster.local:7878` |
| Prowlarr | `http://prowlarr-svc.torrent.svc.cluster.local:9696` |
| qui | `http://qui-svc.torrent.svc.cluster.local:7476` |

The API keys are obtained from each service's own settings. The dashboard
encrypts them on the PVC; do not add them to this repository. `APP_URL`,
`TRUST_PROXY`, and the cookie setting are configured for Traefik HTTPS.
The WebAuthn relying-party ID and origin are set to the internal hostname;
changing that hostname affects existing passkeys.

For qui, create an API key in **Settings → API keys**, then add it under
**Settings → Services → Add Service → qui**. See the
[qui readme](../qui/readme.md) for qBittorrent setup and webhook notes.

## Storage and secrets

- PVC `arr-dashboard-pvc` (`/config`, 10Gi) is included in the Kustomization
  and uses `openebs-zfspv-lz4`.
- The default SQLite database is `/config/prod.db`. Preserve the entire
  `/config` volume, particularly `secrets.json`: if it is lost, stored
  service API keys cannot be decrypted. The dashboard generates its own keys
  on first startup; there is no Kubernetes Secret to seed.
- No Velero schedule is configured. The pod annotates the config volume for
  backup tooling; enable encrypted application backups under Settings and
  keep them off the PVC. For a consistent offline file backup, stop the
  Deployment cleanly and preserve the entire PVC, including SQLite WAL/SHM
  files if present.

## Access

[https://dash.k3s.nf.lab](https://dash.k3s.nf.lab), `nf-lab`
certificate issuer, DNS pointing to `traefik.k3s.nf.lab`. The Service
exposes only the frontend on port `3000`; it proxies API requests internally.
