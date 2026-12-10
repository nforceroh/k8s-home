# slskd

slskd is a Soulseek client with a web interface (image `slskd/slskd:latest`).
It runs in the `torrent` namespace and is managed by hand, outside Argo CD.

## Status

Running (Deployment `slskd`).

## Deploy or update

Apply `../namespace.yaml` first if the `torrent` namespace does not exist.

```bash
kubectl diff -k virt01/manual/torrent/slskd
kubectl apply -k virt01/manual/torrent/slskd
kubectl get externalsecret slskd-config -n torrent      # SecretSynced
kubectl rollout status deploy/slskd -n torrent
```

The Deployment uses `strategy: Recreate`. The pod has the
`setGateway: "true"` annotation, so the pod-gateway webhook routes its
traffic through the VPN. Because of that, kubelet HTTP probes time out, so
the probes run `wget` against `localhost:5030/health` inside the container.

## Secrets

ExternalSecret `slskd-config` reads `secret/torrent/slskd` from the `openbao`
ClusterSecretStore; the whole Secret is loaded as environment variables.
OpenBao and the store must be ready first.

## Storage

- PVC `slskd-pvc` (`/app`), created by the Kustomization.
- Host path `/mnt/ssd01/Music` (`/music`): downloads go to
  `downloads/slskd/`, and `Cleaned/` is shared.
- No Velero schedule.

## Access

[https://slskd.k3s.nf.lab](https://slskd.k3s.nf.lab), `nf-lab` certificate
issuer, DNS pointing to `traefik.k3s.nf.lab`. Service `slskd-svc` also
exposes the Soulseek listen port 50300.
