# gluetun-test

Throwaway gluetun pod to check a TorGuard WireGuard config by itself, without
pod-gateway, vxlan or NetworkPolicies involved. Manually deployed, not managed by
Argo CD.

## Deploy

1. Save the TorGuard config as `wg0.conf` in this folder. `*.conf` is
   gitignored. Never commit it.
2. Check that the file has `PrivateKey`, `Address`, `PublicKey` and `Endpoint`:
   ```bash
   grep -cE '^\s*(PrivateKey|Address|PublicKey|Endpoint)\s*=' wg0.conf   # expect 4
   ```
3. Apply:
   ```bash
   kubectl apply -k virt01/manual/torrent/gluetun-test
   ```
   Replacing `wg0.conf` and running the same command again rolls the pod onto
   the new config, because the Secret name carries a content hash.

The Secret is created directly from the local file and never stored in git. It
lives only as long as the namespace, so it isn't put through the SealedSecret
workflow.

## Verify

```bash
NS=gluetun-test
kubectl -n $NS get pods                    # READY 2/2 means gluetun's healthcheck passes
kubectl -n $NS logs deploy/gluetun-test -c gluetun -f

# Handshake + transfer counters ("latest handshake", "transfer: X received")
kubectl -n $NS exec deploy/gluetun-test -c debug -- wg show wg0

# Traffic through the tunnel: should print a TorGuard IP, not your home IP
kubectl -n $NS exec deploy/gluetun-test -c debug -- curl -s --max-time 10 https://ipinfo.io/ip
kubectl -n $NS exec deploy/gluetun-test -c debug -- ping -c3 1.1.1.1

# If traffic fails: see what really crosses the tunnel and the outer UDP link
kubectl -n $NS exec -it deploy/gluetun-test -c debug -- tcpdump -ni wg0
kubectl -n $NS exec -it deploy/gluetun-test -c debug -- tcpdump -ni eth0 udp port 1443
```

## Reading the result

| Symptom | Meaning |
|---|---|
| No `latest handshake` | Server rejects the key, or the endpoint/port is wrong or blocked |
| Handshake OK, `received` near 0, ping/curl fail | Server drops tunnel traffic. The `Address` most likely doesn't match this key/server, or TorGuard hasn't activated the key |
| Works here, fails in pod-gateway | The problem is in the pod-gateway setup, not TorGuard |
| Fails here, works with `image: ghcr.io/qdm12/gluetun:v3.40.0` | Regression in the gluetun `latest` image |

## Teardown

```bash
kubectl delete ns gluetun-test
```
