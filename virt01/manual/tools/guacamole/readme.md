# Guacamole

Apache Guacamole 1.6.0 is a browser-based remote desktop gateway for RDP, VNC
and SSH. It is deployed manually in the `tools` namespace.

- Internal: [https://guacamole.k3s.nf.lab](https://guacamole.k3s.nf.lab)
  (`nf-lab` issuer, DNS to `traefik.k3s.nf.lab`)
- Public: [https://guacamole.nforcer.com](https://guacamole.nforcer.com)
  (`letsencrypt-production` issuer, DNS to `dual.nforcer.com`), in
  `external/` and applied as a separate step

## Components

| Resource | Purpose |
| --- | --- |
| `Deployment/guacamole`, `Service/guacamole-svc` | Web app on port 8080, served at `/` |
| `Deployment/guacd`, `Service/guacd-svc` | Protocol proxy on port 4822; opens the RDP/VNC/SSH connections |
| `ExternalSecret/guacamole-db-app` | Database owner credentials from OpenBao `secret/databases/postgresql/guacamole` |

The database is not in this folder. `Cluster/guacamole-db` (CloudNativePG,
PostgreSQL 18) runs in namespace `databases` and is managed by Argo CD from
`virt01/automated/databases/postgresql/`. Guacamole connects to
`guacamole-db-rw.databases.svc`. Both namespaces read the same OpenBao path,
so the bootstrap owner and the app always use the same password.

The `guacamole` pod has two init containers. `render-schema` runs the
image's own `initdb.sh --postgresql`, so the schema always matches the
Guacamole version. `load-schema` waits for the database, then loads the
schema as the database owner only if `guacamole_user` does not exist yet.
Restarts and upgrades skip it. Upgrade SQL between Guacamole versions is not
applied automatically; check the release notes before changing the image tag.

TOTP is enabled for all users. Guacamole's built-in brute-force ban (on by
default since 1.5) blocks an IP after repeated failed logins.
`REMOTE_IP_VALVE_ENABLED` makes it see client IPs forwarded by Traefik.

## 1. Store the database credentials

A person writes the values to OpenBao. Do not put the password in a file in
this repository:

>Login to OpenBao

```bash
export BAO_ADDR=https://openbao.nf.lab
bao login -method=userpass username=admin
```

```bash
bao kv put secret/databases/postgresql/guacamole \
  username=guacamole \
  password="$(openssl rand -base64 32 | tr -d '/+=')"
```

Do this before the database change reaches `main`. The username must stay
`guacamole`. It matches `bootstrap.initdb.owner` of `guacamole-db` in
`virt01/automated/databases/postgresql/cluster.yaml`. Record the values in
`k8s-home-secrets/openbao/secret/databases/postgresql/guacamole.env` like the
other OpenBao sources.

The password is only read when the database is first created. To change it
later, follow "Option B" in `virt01/automated/databases/postgresql/readme.md`
(using `guacamole-db`), update OpenBao, then restart `deploy/guacamole`.

## 2. Deploy (internal only)

Argo CD creates `guacamole-db` once the change is on `main` (the `postgresql`
app of the `databases` ApplicationSet). Wait for it, then apply the app:

```bash
kubectl wait -n databases --for=condition=Ready cluster/guacamole-db --timeout=10m
kubectl apply -k "$HOME/repositories/k8s-home/virt01/manual/tools/guacamole"
kubectl wait -n tools --for=condition=Ready externalsecret/guacamole-db-app --timeout=2m
kubectl rollout status -n tools deploy/guacd deploy/guacamole --timeout=10m
kubectl logs -n tools deploy/guacamole -c load-schema
kubectl wait -n tools --for=condition=Ready certificate/guacamole-tls --timeout=5m
```

## 3. Replace the default admin (before going public)

The schema creates `guacadmin` with password `guacadmin`. While the app is
reachable only on the LAN, at `https://guacamole.k3s.nf.lab`:

1. Log in as `guacadmin` and enrol TOTP when asked.
2. Create your own user with all administrative permissions, then log out.
3. Log in as the new user, enrol TOTP, and delete `guacadmin` (or set a long
   random password on it and disable it).

## 4. Expose on nforcer.com

```bash
kubectl apply -k "$HOME/repositories/k8s-home/virt01/manual/tools/guacamole/external"
kubectl wait -n tools --for=condition=Ready certificate/guacamole-ext-tls --timeout=10m
dig +short guacamole.nforcer.com
```

ExternalDNS (`external-dns-cf`) creates the Cloudflare record, and Let's Encrypt
issues the certificate through Cloudflare DNS-01. This uses the same pattern as `ha.nforcer.com` and
`movies.nforcer.com`. To remove public access, delete the external Ingress:
`kubectl delete -k .../guacamole/external`.

## Notes

- **Exposure.** This page gives shell and desktop access to anything guacd
  can reach on the network. Keep TOTP on, keep few accounts, and grant
  connections per user instead of making everyone an admin.
- **Backups.** Connection definitions live in `guacamole-db`. No CNPG backup
  is configured, same as `pg-db`. If the cluster is lost, recreate the
  connections by hand.
- **Rebuild.** The `databases` apps come back before `tools`; then apply
  steps 2 and 4 again (step 1 only if OpenBao lost the value). If the database is new,
  `load-schema` brings back the default `guacadmin`, so do step 3 before step 4.
