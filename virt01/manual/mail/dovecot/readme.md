# Dovecot

Dovecot (image `ghcr.io/nforceroh/dovecot:latest`) is the IMAP, POP3, LMTP and
ManageSieve server for `imap.nforcer.com`. It runs in the `mail` namespace and
is managed by hand, outside Argo CD.

## Status

Running (Deployment `dovecot`).

## Deploy or update

Apply `mail/relayer` first: Dovecot mounts the `INGEST_TOKEN` key of Relayer's
`relayer-secrets` Secret, and a Sieve `before` script pipes every message to
Relayer.

```bash
kubectl diff -k virt01/manual/mail/dovecot
kubectl apply -k virt01/manual/mail/dovecot
kubectl get externalsecret dovecot-secrets -n mail      # SecretSynced
kubectl rollout status deploy/dovecot -n mail
```

The Deployment uses `strategy: Recreate`. Environment settings are in
`maps/env.txt`; the Sieve files are in `maps/`.

## Secrets

- ExternalSecret `dovecot-secrets` reads `secret/mail/dovecot` from the
  `openbao` ClusterSecretStore.
- `relayer-secrets` from `mail/relayer` (see above).
- `secrets.yaml` holds the plain `dovecot-dhparam` Secret (DH parameters).
- `dovecot-cert-tls` comes from the Certificate `dovecot-cert`
  (`letsencrypt-production`, `imap.nforcer.com`).

## Dependencies

MariaDB (`mariadb.databases.svc.cluster.local`) and Rspamd
(`rspamd-svc.mail.svc.cluster.local:11334`).

## Storage

PVC `dovecot-pvc`. The Kustomization does not include `pvc.yaml`; the PVC
comes back with a Velero restore. Velero schedules
`mail-dovecot-daily-local` and `mail-dovecot-weekly-offsite-cfr2`.

## Access

No Ingress. Service `dovecot-svc` is a MetalLB `LoadBalancer` on
`10.0.1.116` (pool `vlan1000-apps`, DNS `dovecot.k3s.nf.lab`) with ports 24,
110, 143, 993, 3333, 4190 and 12345. The DNSEndpoint publishes
`imap.nforcer.com` as a CNAME to `ipv4.nforcer.com`.
