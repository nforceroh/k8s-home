# Mailgallows

Mailgallows (image `ghcr.io/nforceroh/mailgallows:latest`) is a web app on
port 5000 in the `mail` namespace. It is managed by hand, outside Argo CD.

## Status

Running (Deployment `mailgallows`).

## Deploy or update

```bash
kubectl diff -k virt01/manual/mail/mailgallows
kubectl apply -k virt01/manual/mail/mailgallows
kubectl get externalsecret mailgallows-secrets -n mail      # SecretSynced
kubectl rollout status deploy/mailgallows -n mail
```

The Deployment uses `strategy: Recreate`.

## Secrets

ExternalSecret `mailgallows-secrets` reads `secret/mail/mailgallows` from the
`openbao` ClusterSecretStore; the whole Secret is loaded as environment
variables. OpenBao and the store must be ready first.

## Storage and access

- No PVC. No Velero schedule.
- [https://mailgallows.k3s.nf.lab](https://mailgallows.k3s.nf.lab), `nf-lab`
  certificate issuer, DNS pointing to `traefik.k3s.nf.lab`.
- Service `mailgallows-svc` is of type `LoadBalancer` (port 5000, no fixed
  IP; it had `10.0.1.103` on 2026-12-08), so the app is also reachable
  without the Ingress.
