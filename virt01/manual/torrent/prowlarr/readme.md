# Prowlarr

Prowlarr manages indexers for the *arr apps (image
`harbor.nf.lab/proxy.docker.io/linuxserver/prowlarr:nightly`). It runs in the
`torrent` namespace and is managed by hand, outside Argo CD.

## Status

Running (Deployment `prowlarr`).

## Deploy or update

Apply `../namespace.yaml` first if the `torrent` namespace does not exist.

```bash
kubectl diff -k virt01/manual/torrent/prowlarr
kubectl apply -k virt01/manual/torrent/prowlarr
kubectl rollout status deploy/prowlarr -n torrent
```

The Deployment uses `strategy: Recreate`. The pod has the
`setGateway: "true"` annotation, so the pod-gateway webhook routes its
traffic through the VPN.

## Secrets

None.

## Storage

- PVC `prowlarr-pvc` (`/config`). The Kustomization does not include
  `pvc.yaml`; the PVC comes back with a Velero restore.
- Velero schedules `torrent-prowlarr-daily-local` and
  `torrent-prowlarr-weekly-offsite-cfr2` (in
  `virt01/automated/velero/templates/`). `velero-schedule.md` in this folder
  is an old OpenShift (`openshift-adp`) schedule and is not used.

## Access

[https://prowlarr.k3s.nf.lab](https://prowlarr.k3s.nf.lab), `nf-lab`
certificate issuer, DNS pointing to `traefik.k3s.nf.lab`.
