# Relayer

Relayer (image `ghcr.io/nforceroh/relayer:latest`) receives every message
Dovecot delivers, through a Sieve `pipe` to its `/ingest` endpoint, and
decides what to do with it. It runs in the `mail` namespace and is managed by
hand, outside Argo CD.

## Status

Running (Deployment `relayer`).

## Deploy or update

Apply Relayer before `mail/dovecot`: Dovecot mounts the `INGEST_TOKEN` key of
the `relayer-secrets` Secret created here.

```bash
kubectl diff -k virt01/manual/mail/relayer
kubectl apply -k virt01/manual/mail/relayer
kubectl get externalsecret relayer-secrets -n mail      # SecretSynced
kubectl rollout status deploy/relayer -n mail
```

## Secrets

ExternalSecret `relayer-secrets` reads `secret/mail/relayer` from the `openbao`
ClusterSecretStore (keys `DB_PASSWORD`, `ADMIN_PASS`, `INGEST_TOKEN`,
`SECRET_KEY`). OpenBao and the store must be ready first.

## Dependencies

- MariaDB at `mariadb.databases.svc.cluster.local:3306`, database `mail`,
  user `relayer`.
- Postfix at `smtp.nf.lab:25`.

## Storage and access

- No PVC. No Velero schedule.
- [https://relayer.k3s.nf.lab](https://relayer.k3s.nf.lab), `nf-lab`
  certificate issuer, DNS pointing to `traefik.k3s.nf.lab`.
