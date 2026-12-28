# Afterwatcharr

Afterwatcharr records which Emby users watched movies and episodes, applies
append-only managed tags (`watched-<user>`) to Radarr and Sonarr, and provides
a web UI at [https://afterwatcharr.k3s.nf.lab](https://afterwatcharr.k3s.nf.lab).

It is deployed manually in the `media` namespace with SQLite stored on the
`afterwatcharr-data` PVC (`Recreate` strategy, backed up via Velero).

## Secret

Create the `afterwatcharr-config` Secret in `media` before deploying (do not
commit plaintext secrets):

```bash
SECRET_FILE="$HOME/repositories/k8s-home-secrets/afterwatcharr/afterwatcharr-config-sealed.yaml"
mkdir -p "$(dirname "$SECRET_FILE")"

kubectl create secret generic afterwatcharr-config \
  --namespace media \
  --dry-run=client -o yaml \
  --from-literal=DJANGO_SECRET_KEY="$(openssl rand -base64 48)" \
  --from-literal=WEBHOOK_SECRET="$(openssl rand -hex 32)" \
  --from-literal=ADMIN_USERNAME="admin" \
  --from-literal=ADMIN_PASSWORD="<strong-password>" |
  kubeseal --cert "$HOME/repositories/k8s-home-secrets/sealed-secrets/nf-lab.crt" --scope cluster-wide --format=yaml > "$SECRET_FILE"

kubectl apply -f "$SECRET_FILE"
```

Keep `DJANGO_SECRET_KEY` and `WEBHOOK_SECRET` consistent across upgrades.
`ADMIN_USERNAME`/`ADMIN_PASSWORD` only create the initial admin account if it
does not already exist and can be removed after first boot if preferred.

## Deploy

```bash
kubectl apply -k /home/sylvain/gitdev/k8s-home/virt01/manual/media/afterwatcharr
kubectl wait -n media --for=condition=Ready pvc/afterwatcharr-data --timeout=5m
kubectl get pods -n media -l app=afterwatcharr
kubectl wait -n media --for=condition=Ready certificate/afterwatcharr-tls --timeout=5m
```

Health checks are exposed at `/healthz/`.

## Emby & *arr Configuration

After signing in at `https://afterwatcharr.k3s.nf.lab`, open **Settings**:

- **Emby:** configure URL and API key, then test the connection.
- **Radarr / Sonarr:** add named instances (for example `http://radarr-svc.media.svc.cluster.local:7878` and `http://sonarr-svc.media.svc.cluster.local:8989`).
- **Emby Webhooks:** point a webhook at:
  `http://afterwatcharr-svc.media.svc.cluster.local:8000/webhooks/emby/?token=<WEBHOOK_SECRET>`
  with events `playback.stop`, `item.markplayed`, and `item.markunplayed` enabled.
- Run **Sync All** to backfill existing watches and apply managed tags.
