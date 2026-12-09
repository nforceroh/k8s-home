# Deluge

Deluge is the BitTorrent client (image `linuxserver/deluge:amd64-2.2.0-ls387`).
It runs in the `torrent` namespace and is managed by hand, outside Argo CD.

## Status

Running (Deployment `deluge`).

## Deploy or update

Apply `../namespace.yaml` first if the `torrent` namespace does not exist.

```bash
kubectl diff -k virt01/manual/torrent/deluge
kubectl apply -k virt01/manual/torrent/deluge
kubectl rollout status deploy/deluge -n torrent
```

The Deployment uses `strategy: Recreate`. `maps/web.conf` and `maps/core.conf`
become ConfigMaps mounted at `/config/web.conf.cm` and `/config/core.conf.cm`.

## VPN egress

The pod has the `setGateway: "true"` annotation, so the pod-gateway webhook
routes its traffic through the VPN (the namespace needs the
`routed-gateway: "true"` label). `core.conf` sets the outgoing interface to
`vxlan0`. `networkpolicy.yaml` is commented out in the Kustomization: it
blocks public peer IPs before VXLAN encapsulation.

## Secrets

None.

## Storage

- PVC `deluge-pvc` (`/config`). The Kustomization does not include `pvc.yaml`;
  the PVC comes back with a Velero restore.
- Host path `/mnt/hdd01/torrent` (`/data`); Velero skips it.
- Velero schedules `torrent-deluge-daily-local` and
  `torrent-deluge-weekly-offsite-cfr2`.

## Access

[https://deluge.k3s.nf.lab](https://deluge.k3s.nf.lab), `nf-lab` certificate
issuer, DNS pointing to `traefik.k3s.nf.lab`. Service `deluge-svc` also
exposes the daemon on port 58846.
