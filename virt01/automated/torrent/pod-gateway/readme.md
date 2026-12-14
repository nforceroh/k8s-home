# pod-gateway

VPN gateway for the `torrent` namespace: a Helm wrapper around the
angelnu/pod-gateway chart (7.1.1) with a gluetun sidecar. Pods annotated
`setGateway: "true"` (Deluge, qBittorrent, slskd) get their default route
replaced with the `vxlan0` tunnel to this gateway, so all their public
traffic exits through TorGuard over WireGuard. Managed by Argo CD; change
desired state in [values.yaml](./values.yaml), not live objects.

## First check when seeding/downloads stop: the TorGuard endpoint

Start here before suspecting NetworkPolicies, client config, or the
clients themselves. This failure has happened before (2026-11-30 and
again 2026-12-14) and looks exactly like "Deluge stopped seeding":

- gluetun logs repeat every few seconds: `restarting VPN because it
  failed to pass the healthcheck: ... lookup github.com: i/o timeout`.
- `wg0` counters show TX packets leaving but RX stuck at 0 bytes — the
  WireGuard handshake gets no reply from the TorGuard endpoint.
- Every routed client loses egress at once (Deluge, qBittorrent, slskd),
  while in-cluster traffic still works: from a routed pod, pinging the
  gateway `172.16.0.1` succeeds, pinging `1.1.1.1` fails.

```bash
kubectl logs -n torrent deploy/pod-gateway-main -c gluetun --tail=30
kubectl exec -n torrent deploy/pod-gateway-main -c gluetun -- \
  sh -c 'cat /sys/class/net/wg0/statistics/rx_bytes /sys/class/net/wg0/statistics/tx_bytes'
```

If RX is 0 while TX grows, the tunnel is dead at the TorGuard side: the
endpoint IP/port, the `Address`, or the key pair in the current config no
longer matches what TorGuard expects. On 2026-11-30 this was traced to
TorGuard port-forward changes invalidating the generated config (commit
`650e407`: "Generated with no TorGuard port forwards to test whether
adding forwards invalidates the key"), and it took a run of fresh configs
(`de89a2e`, `650e407`, `e039cb0`, `aa90711`) to get a working tunnel. The
2026-12-14 recurrence followed adding the qBittorrent forward `20203`
the day before. Treat any TorGuard dashboard change — adding/removing a
port forward, switching server, regenerating keys — as suspect until
proven otherwise.

### Fix: fresh TorGuard config into OpenBao

TorGuard's own guide for creating the port forwards and the WireGuard
config for gluetun:
[TorGuard port forwarding with gluetun (Docker)](https://torguard.net/support/articles/TorGuard-Software-Features/torguard-port-forwarding-gluetun-docker.php).

1. In the TorGuard dashboard, generate a new WireGuard config for the
   server in use. Note the endpoint port: the gateway NetworkPolicy in
   `values.yaml` only allows UDP 1443 out, so a config with a different
   port needs that policy (and `VPN_TRAFFIC_PORT`) updated to match.
2. Write the values to OpenBao by hand — never paste secret values into
   chat, git, or shell history:

   ```bash
   bao kv put secret/torrent/pod-gateway \
     DNS=<dns> \
     WIREGUARD_ADDRESSES=<address> \
     WIREGUARD_ENDPOINT_IP=<endpoint-ip> \
     WIREGUARD_ENDPOINT_PORT=<endpoint-port> \
     WIREGUARD_PUBLIC_KEY=<server-public-key> \
     WIREGUARD_PRIVATE_KEY=<client-private-key> \
     WIREGUARD_PERSISTENT_KEEPALIVE_INTERVAL=<keepalive>s
   ```

   The source copy lives in the private repo at
   `~/repositories/k8s-home-secrets/openbao/secret/torrent/pod-gateway.env`;
   update it there too. The ExternalSecret
   ([templates/torguard-wireguard-externalsecret.yaml](./templates/torguard-wireguard-externalsecret.yaml))
   refreshes hourly (`refreshInterval: 1h`); force it with
   `kubectl annotate externalsecret torguard-wireguard -n torrent \
   force-sync=$(date +%s)`.
3. Roll the gateway and verify the handshake actually completes:

   ```bash
   kubectl rollout restart deploy/pod-gateway-main -n torrent
   kubectl logs -n torrent deploy/pod-gateway-main -c gluetun -f
   # No more healthcheck restarts; then:
   kubectl exec -n torrent deploy/pod-gateway-main -c gluetun -- \
     sh -c 'cat /sys/class/net/wg0/statistics/rx_bytes'
   kubectl exec -n torrent deploy/deluge -- ping -c2 1.1.1.1
   ```

   RX must be > 0 and growing, and the routed pod must reach the internet.
   If a fresh config still gets no handshake reply, the problem is on
   TorGuard's side (endpoint down or key not activated) — try another
   TorGuard server rather than debugging the cluster further.

> The old `scripts/reseal-torguard-wireguard.sh` predates the OpenBao/ESO
> migration (2026-12-08) and writes a SealedSecret template that no longer
> exists. Do not use it; write to OpenBao as above.

## Port forwards: keep four places in sync

Inbound peer ports traverse TorGuard → `wg0` → vxlan → client. Adding or
changing a forward means updating all of:

| Forward | Client | VXLAN IP | TorGuard dashboard | `values.yaml` | Client config |
|---|---|---|---|---|---|
| 20202 TCP+UDP | Deluge | 172.16.0.10 | yes | `publicPorts` + `FIREWALL_VPN_INPUT_PORTS` | `listen_ports` in `virt01/manual/torrent/deluge/maps/core.conf` |
| 20203 TCP+UDP | qBittorrent | 172.16.0.12 | yes | `publicPorts` + `FIREWALL_VPN_INPUT_PORTS` | `TORRENTING_PORT` + `Session\Port` in `virt01/manual/torrent/qbittorrent/` |
| 50300 TCP | slskd | 172.16.0.11 | yes | `publicPorts` + `FIREWALL_VPN_INPUT_PORTS` | `virt01/manual/torrent/slskd/` |

After changing a TorGuard forward, re-verify the handshake per the
section above — that change is the known trigger for the dead-tunnel
failure. Static VXLAN IPs must stay below
`VXLAN_GATEWAY_FIRST_DYNAMIC_IP` (20). For the TorGuard-side steps, see
[TorGuard port forwarding with gluetun (Docker)](https://torguard.net/support/articles/TorGuard-Software-Features/torguard-port-forwarding-gluetun-docker.php).

## Things that are not the problem (checked 2026-12-14)

- **NetworkPolicies.** The only live policy in `torrent` is this chart's
  own `pod-gateway` egress policy (UDP 1443 to `0.0.0.0/0` plus cluster
  CIDRs). The per-client `networkpolicy.yaml` files under
  `virt01/manual/torrent/{deluge,qbittorrent}/` are commented out in
  their Kustomizations and are not applied; even if applied they are
  Egress-only and scoped to a single `app:` label, so they cannot block
  another client.
- **gluetun image.** `latest` on 2026-12-13/14 entered the same restart
  loop; pinned to `v3.41.3` in `values.yaml` (commit `33cbb6d`). The pin
  did not fix the 2026-12-14 outage — the endpoint still never replied.
  Revisit the pin only with a fresh config in hand.
- **The iptables parse errors** in the gluetun log (`parsing destination
  port "spt:68"`) are cosmetic: gluetun fails to remove its input-port
  rules on restart because of the pre-existing vxlan DHCP rule. They do
  not affect the tunnel.

## Secrets

ExternalSecret `torguard-wireguard` reads `secret/torrent/pod-gateway`
(KV v2) from the `openbao` ClusterSecretStore and builds the
`torguard-wireguard` Secret consumed via `envFrom`. No plaintext
credentials in this repo.
