# qBittorrent (test)

qBittorrent is a BitTorrent client (image
`linuxserver/qbittorrent:amd64-5.3.1_v2.1.3-ls494`) deployed side by side
with Deluge for comparison. It runs in the `torrent` namespace and is
managed by hand, outside Argo CD.

## Status

Test instance. Deluge stays the production client; Radarr/Sonarr still talk
to Deluge only. Nothing here is wired into the *arr apps yet.

## Deploy or update

Apply `../namespace.yaml` first if the `torrent` namespace does not exist.

```bash
# Fresh install only: the Kustomization does not include pvc.yaml (same as
# Deluge); the PVC normally comes back with a Velero restore.
kubectl apply -f virt01/manual/torrent/qbittorrent/pvc.yaml

kubectl diff -k virt01/manual/torrent/qbittorrent
kubectl apply -k virt01/manual/torrent/qbittorrent
kubectl rollout status deploy/qbittorrent -n torrent
```

The Deployment uses `strategy: Recreate`. `maps/qBittorrent.conf` becomes
ConfigMap `qbittorrent-conf-cm`, mounted directly over
`/config/qBittorrent/qBittorrent.conf` (the image only seeds that file when
it is absent, so a `.cm` sidecar mount would never be read). qBittorrent
rewrites the file on exit, so WebUI changes persist on the PVC until the
pod restarts, when the ConfigMap version wins again — treat
`maps/qBittorrent.conf` as the source of truth for the seeded settings
(interface, port, download paths) and change the rest in the WebUI.

## First login

On first start the image prints a temporary `admin` password in the pod log
(`kubectl logs -n torrent deploy/qbittorrent`). Change it in the WebUI
(Settings → Web UI); the new password is stored hashed in
`qBittorrent.conf` on the PVC. If it is never changed, a new temporary
password is generated on every start.

## VPN egress

The pod has the `setGateway: "true"` annotation, so the pod-gateway webhook
routes its traffic through the VPN (the namespace needs the
`routed-gateway: "true"` label). `qBittorrent.conf` sets
`BitTorrent/Session\Interface=vxlan0`, which pins both the listen and
outgoing interfaces to the tunnel (the Deluge `vxlan0` equivalent).
`networkpolicy.yaml`
is commented out in the Kustomization: it blocks public peer IPs before
VXLAN encapsulation.

Inbound peers use the static VXLAN IP `172.16.0.12` and TorGuard port
forward `20203` (TCP+UDP), wired in
`virt01/automated/torrent/pod-gateway/values.yaml` (`publicPorts` +
`FIREWALL_VPN_INPUT_PORTS`). Deluge keeps `172.16.0.10` / `20202`. If
TorGuard assigns a different forward port, change it in all three places:
pod-gateway values, `TORRENTING_PORT` here, and
`Session\Port` in `maps/qBittorrent.conf`.

## Secrets

None. No Kubernetes Secret is created; the WebUI password lives hashed in
the PVC config (see First login).

## Storage

- PVC `qbittorrent-pvc` (`/config`). The Kustomization does not include
  `pvc.yaml`; apply it by hand for a fresh install.
- Host path `/mnt/hdd01/torrent` (`/data`), but only the `qbittorrent/`
  subdirectories: incomplete in `/data/qbittorrent/work`, completed in
  `/data/qbittorrent/done`. Deluge keeps `/data/work` and `/data/done`, so
  the two clients never fight over the same files and Radarr/Sonarr are
  unaffected. Velero skips the host path.
- No Velero schedule yet; add one next to Deluge's in
  `virt01/automated/velero/templates/` if the test becomes permanent.

## Access

[https://qbittorrent.k3s.nf.lab](https://qbittorrent.k3s.nf.lab), `nf-lab`
certificate issuer, DNS pointing to `traefik.k3s.nf.lab`. Service
`qbittorrent-svc` exposes the WebUI on port 8080.
