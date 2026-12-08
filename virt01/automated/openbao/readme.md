# OpenBao

Argo CD deploys this chart through the dedicated Application
[`appsConfigurator-openbao.yaml`](../../appsConfigurator/templates/appsConfigurator-openbao.yaml)
(release `openbao`, namespace `tools`, sync wave 1, auto-sync with prune and
self-heal). Before 2026-12 it was a manual Helm release under `virt01/manual/tools/openbao`.
Two Secrets are still created by hand, before Argo CD syncs it:
`openbao-static-seal` and `openbao-bootstrap` (see **Install and bootstrap**).

**The data volume is never deleted automatically.** Deleting the PVC `data-openbao-0` is a manual action only:

- The PVC comes from the StatefulSet's `volumeClaimTemplate`, so Argo CD does not track it and never prunes it.
- The StatefulSet keeps it on delete and on scale-down (`persistentVolumeClaimRetentionPolicy` Retain/Retain in `values.yaml`).
- The Application has no `resources-finalizer`, so deleting the Application does not cascade to the workload.
- The PV's reclaim policy is `Delete` (storage-class default): deleting the PVC by hand destroys the data. Optional extra safety: `kubectl patch pv <pv-name> -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'`.


This directory contains a single-replica OpenBao Helm deployment for homelab testing. It uses integrated Raft storage, OpenBao's built-in static-key auto-unseal, and a Traefik Ingress. The OpenBao Service remains ClusterIP; use `kubectl port-forward` for direct troubleshooting access.

Traefik publishes `https://openbao.nf.lab`. cert-manager issues the server certificate from the existing `nf-lab` ClusterIssuer and writes it to the `openbao-tls` Secret used by the Ingress. Traefik terminates external TLS and connects to OpenBao over HTTP on port `8200` inside the cluster. Clients must trust the `nf-lab` CA certificate.

## What must be backed up

OpenBao does not create the static seal key. Generate it once, keep the same key and `current_key_id`, and make a backup before initializing OpenBao.

Four things must survive a rebuild. Keep the first two **apart from each other**: a snapshot is encrypted by the seal key, so anyone holding both can read all your secrets.

- `openbao/static-unseal.key` - the 32-byte static seal key (private `k8s-home-secrets` repository, or offline)
- Backups of the data: Raft snapshots and the Velero volume backup (see **Back up and recover OpenBao**). Store snapshots somewhere other than where the key lives.
- Recovery keys from `bao operator rotate-keys -init -target=recovery` (generated after bootstrap; see below). Offline storage.
- The `admin` password. Self-initialization revokes the initial root token and OpenBao never creates a new one without the recovery keys, so the recovery keys are your only way back in if the password is lost.

The Helm values and static seal configuration are in this public repository. The key itself must not be added here.

## Create and save the static seal key

Run this once on a trusted workstation with OpenSSL and the private repository cloned at `~/repositories/k8s-home-secrets`. The check prevents accidentally replacing an existing key.

```bash
set -eu
KEY_DIR="$HOME/repositories/k8s-home-secrets/openbao"
KEY_FILE="$KEY_DIR/static-unseal.key"

mkdir -p "$KEY_DIR"
if [ -e "$KEY_FILE" ]; then
  echo "Key already exists; do not replace it."
  exit 1
fi

umask 077
openssl rand -out "$KEY_FILE" 32
chmod 600 "$KEY_FILE"
test "$(wc -c < "$KEY_FILE")" -eq 32

git -C "$HOME/repositories/k8s-home-secrets" add openbao/static-unseal.key
git -C "$HOME/repositories/k8s-home-secrets" commit -m "Add OpenBao static seal key"
git -C "$HOME/repositories/k8s-home-secrets" push
```

This is a raw 32-byte file; do not open and resave it in a text editor. Keep the private repository private.

## Agent injector

The OpenBao Agent Injector is disabled in [`values.yaml`](./values.yaml). This avoids a server-side-apply ownership conflict on its mutating webhook during Helm upgrades. It also means pods cannot use OpenBao Agent Injector annotations to inject secrets. This is separate from TLS certificate issuance: cert-manager still issues the Ingress certificate, and the injector is not needed for that.

## Install and bootstrap

OpenBao bootstraps itself on its first start (declarative self-initialization, the `initialize` blocks in [`values.yaml`](./values.yaml)): it enables `userpass`, creates an `admin` policy and an `admin` user, then revokes the temporary root token. You do **not** run `bao operator init`. The admin password is supplied as a **bcrypt hash** through the `openbao-bootstrap` Secret, so no plaintext password is ever stored in git or the cluster.

Self-initialization runs only against an **empty** data store. It is a no-op on an already-initialized instance (for example after a restore).

First create the bcrypt hash. This reads the password from a hidden prompt (nothing in shell history or the process list) and needs `htpasswd` (`httpd-tools` on Fedora):

```bash
read -rsp 'Admin password: ' PW; echo
HASH=$(printf %s "$PW" | htpasswd -niBC 10 "" | tr -d ':\n' | sed 's/^\$2y/\$2a/')
unset PW
```

Build the chart dependency (only needed for a local `helm template`; Argo CD builds it itself) and create both Kubernetes Secrets; Argo CD then installs the chart. The chart creates the Ingress, and cert-manager's ingress-shim creates the certificate from its annotations:

```bash
KEY_FILE="$HOME/repositories/k8s-home-secrets/openbao/static-unseal.key"
CHART_DIR="$HOME/repositories/k8s-home/virt01/automated/openbao"

helm dependency update "$CHART_DIR"
kubectl create namespace tools --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret generic openbao-static-seal -n tools \
  --from-file=unseal.key="$KEY_FILE" --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret generic openbao-bootstrap -n tools \
  --from-file=admin-password-hash=<(printf %s "$HASH") --dry-run=client -o yaml | kubectl apply -f -
unset HASH

# Argo CD installs the chart (Application "openbao") once the Secrets exist.
# To sync now instead of waiting: argocd app sync openbao
# (Without Argo CD, the equivalent is: helm upgrade --install openbao "$CHART_DIR" -n tools)
kubectl wait -n tools --for=condition=Ready certificate/openbao-tls --timeout=5m
kubectl get pods -n tools -l app.kubernetes.io/name=openbao
```

The static-key secret is mounted read-only at `/openbao/secrets`; [`values.yaml`](./values.yaml) points the static seal at `/openbao/secrets/unseal.key`. The `openbao-tls` certificate Secret is used by the Ingress and is not mounted into the OpenBao pod. The chart configuration uses the stable key ID `homelab-static-key-1`. Do not change that ID or generate a new key for an existing OpenBao data store.

For direct troubleshooting access, run:

```bash
kubectl port-forward -n tools service/openbao 8200:8200
```

Within about 10 seconds of the first start the pod becomes Ready and the log shows the bootstrap requests running. Do not set the log level to `trace`: self-initialization then logs request data, which is sensitive.

### Immediately after the first start

1. Log in as `admin` (UI: **Username** method, or CLI `bao login -method=userpass username=admin`).
2. **Generate recovery keys.** Self-initialization creates none, and without them a forgotten password cannot be recovered (there is no root token to fall back on). Store the output offline, separate from the seal key:

   ```bash
   export BAO_ADDR="https://openbao.nf.lab"
   bao login -no-print -method=userpass username=admin
   bao operator rotate-keys -init -key-shares=5 -key-threshold=3 -target=recovery
   ```

3. Do not take a snapshot yet: there is nothing worth backing up. Next, prove that backup and recovery work using test data (see **Back up and recover OpenBao**).

If bootstrap fails, the pod log shows which `request` failed; fix the cause, delete the PVC `data-openbao-0` (the store is only partly initialized) and reinstall. A wrong or missing `openbao-bootstrap` Secret makes the pod fail to start (the hash is `require_present`), so it cannot silently create an account without a password.

## Username/password login

The `admin` user and `admin` policy are created at bootstrap. Use username `admin` with the Username and Password method in the UI. To change the password later, log in as `admin` and run this on your trusted workstation with `bao` and `jq` installed (not inside the pod). It prompts for the new password without echoing it or placing it in shell history, updates OpenBao, and replaces the saved password in the private credentials file. The bootstrap hash is only read on first start, so changing the password here does not need any chart change:

```bash
(
set -euo pipefail
export BAO_ADDR="https://openbao.nf.lab"
bao login -no-print -method=userpass username=admin   # prompts for the current password

CREDENTIALS="$HOME/repositories/k8s-home-secrets/openbao/admin-credentials.json"
umask 077
PASSWORD_FILE="$(mktemp)"
UPDATED_FILE="$(mktemp "$HOME/repositories/k8s-home-secrets/openbao/.admin-credentials.XXXXXX")"
trap 'rm -f "$PASSWORD_FILE" "$UPDATED_FILE"; unset BAO_TOKEN NEW_PASSWORD' EXIT

read -r -s -p "New admin password: " NEW_PASSWORD
printf '\n'
printf '%s' "$NEW_PASSWORD" > "$PASSWORD_FILE"
unset NEW_PASSWORD

bao write auth/userpass/users/admin "password=@$PASSWORD_FILE" token_policies=admin
jq --rawfile password "$PASSWORD_FILE" '.password = $password' "$CREDENTIALS" > "$UPDATED_FILE"
chmod 600 "$UPDATED_FILE"
mv "$UPDATED_FILE" "$CREDENTIALS"
echo "Admin password updated."
)
```

The CLI must trust the `nf.lab` CA when using the HTTPS address above. The temporary files are removed when the command exits.

Check the seal status:

```bash
kubectl exec -n tools openbao-0 -- \
  env BAO_ADDR=http://127.0.0.1:8200 bao status
```

After saving the key and recovery keys, test a normal restart:

```bash
kubectl delete pod -n tools openbao-0
kubectl wait -n tools --for=condition=Ready pod/openbao-0 --timeout=5m
kubectl exec -n tools openbao-0 -- \
  env BAO_ADDR=http://127.0.0.1:8200 bao status
```

The status should report `Initialized: true` and `Sealed: false`. Clients connect through Traefik at `https://openbao.nf.lab`; they must trust the `nf-lab` CA certificate.

## Back up and recover OpenBao

There are two independent backups. Neither is trustworthy until you have restored it at least once, so this section is a walkthrough: create test data, back it up, break something, recover, and verify.

| Backup | What it is | Strength |
| --- | --- | --- |
| Raft snapshot | A consistent export made by OpenBao itself | The one to trust; works on any cluster |
| Velero volume backup | A CSI/ZFS snapshot of the `data-openbao-0` volume, scheduled | Automatic; also copied offsite to R2 weekly |

You need the `bao` CLI, logged in as `admin`, and the `velero` CLI:

```bash
export BAO_ADDR="https://openbao.nf.lab"
bao login -no-print -method=userpass username=admin
```

### Step 1: create test data

All values are fictional. The `note` secret holds a "canary" so you can tell afterwards *which* state you recovered.

```bash
bao secrets enable -path=restore-test kv-v2
bao kv put restore-test/db   username=demo-user password=fictional-db-pass-1
bao kv put restore-test/mail username=demo-mail password=fictional-mail-pass-2
bao kv put restore-test/api  token=fictional-token-3
bao kv put restore-test/note canary=written-BEFORE-backup

bao kv list restore-test        # expect: api, db, mail, note
```

### Step 2: test the Raft snapshot

1. **Back up.**

   ```bash
   umask 077
   mkdir -p "$HOME/openbao-snapshots"
   SNAPSHOT="$HOME/openbao-snapshots/raft-$(date +%Y%m%d-%H%M%S).snap"
   bao operator raft snapshot save "$SNAPSHOT"
   ls -l "$SNAPSHOT"
   ```

2. **Break something** (this is the data that was "lost" after the backup):

   ```bash
   bao kv metadata delete restore-test/mail
   bao kv put restore-test/note canary=written-AFTER-backup
   bao kv get restore-test/mail     # expect: No value found
   ```

3. **Recover** from the snapshot. This replaces all data in the instance with the snapshot's state:

   ```bash
   bao operator raft snapshot restore "$SNAPSHOT"
   ```

4. **Verify.** Your login stays valid because it already existed when the snapshot was taken; if a command says permission denied, log in again.

   ```bash
   bao kv get -field=username restore-test/mail    # expect: demo-mail  (the deleted secret is back)
   bao kv get -field=canary   restore-test/note    # expect: written-BEFORE-backup  (not ...AFTER...)
   ```

   Seeing the `BEFORE` canary proves you recovered the earlier state, not just the current one.

### Step 3: test the Velero backup

The test data from Step 1 is already in place (the Raft restore put it back in its original state). A Velero restore cannot overwrite the live volume, so the script restores the backup into a scratch namespace and checks the data there. It does the whole cycle for you:

```bash
cd ~/repositories/k8s-home/virt01/automated/openbao
DRY_RUN=1 EXISTING=1 ./test-velero-restore.sh    # print the plan first
EXISTING=1 ./test-velero-restore.sh              # then run it
```

What it does, in order, asking before each cluster change:

1. Checks the cluster, Velero storage location, and that the Step 1 data exists.
2. Takes a Velero backup of the OpenBao volume. If it does not complete, the script stops before touching anything.
3. Deletes the `db`, `mail` and `api` secrets from the live instance (the "loss").
4. Restores the backup into namespace `openbao-restore-test` and starts a second OpenBao on the restored volume.
5. Logs in there and checks the three deleted secrets are present. It prints `RESULT: PASS` or `FAIL`.
6. Removes the scratch namespace when you confirm. The Velero backup expires by itself after 24 hours.

It needs `kubectl` and `jq`, and your `admin` password (hidden prompt, never stored). Without `EXISTING=1` it creates its own test data instead.

### Step 4: clean up

```bash
bao secrets disable restore-test
rm -f "$SNAPSHOT"
```

### Routine backups (after both tests pass)

**Raft snapshot (primary).** Repeat the Step 2 "Back up" commands after any significant change and at least weekly. Copy the file to storage that is **separate from `static-unseal.key`**: the snapshot is encrypted by the seal, so anyone holding both can read all your secrets. Do not keep them in the same repository or bucket.

**Velero (second layer).** Two Schedules in [`virt01/automated/velero/templates/tools-openbao-schedule.yaml`](../../../automated/velero/templates/tools-openbao-schedule.yaml) run automatically once Argo CD has synced them:

| Schedule | When | Retention | Where |
| --- | --- | --- | --- |
| `tools-openbao-daily-local` | daily 05:30 (America/New_York) | 7 days | local ZFS snapshot |
| `tools-openbao-weekly-offsite-cfr2` | Wednesday 05:30 | 30 days | moved to Cloudflare R2 |

They select resources by the label `app.kubernetes.io/name: openbao`. The Secrets `openbao-static-seal` and `openbao-bootstrap` have no such label and are **not** backed up, on purpose: the seal key must not be stored next to the data it protects. After a restore you recreate them from **Install and bootstrap**.

Take one on demand, and check it:

```bash
velero backup create openbao-manual-$(date +%Y%m%d-%H%M%S) \
  --include-namespaces tools --selector app.kubernetes.io/name=openbao \
  --snapshot-volumes --wait
velero backup get | grep openbao
```

The volume snapshot is *crash-consistent* (OpenBao is running when it is taken). Raft normally recovers from that state, but it is not guaranteed, which is why the Raft snapshot stays primary. Failed scheduled backups raise the existing `VeleroBackupFailures` alert. Repeat the Step 3 test after upgrading Velero, OpenBao or the storage class; the weekly R2 copy is a separate code path, so also restore once from a backup made with `--snapshot-move-data`.

## Restore onto a new Kubernetes cluster

The key is only the seal key; it does not contain your OpenBao data. You need either a Velero backup of the `data-openbao-0` volume or a Raft snapshot (see **Back up and recover OpenBao**).

1. Rebuild Kubernetes, OpenEBS ZFS and Velero (pointing at the same R2 bucket). Restore cert-manager with the `nf-lab` ClusterIssuer and Traefik. Clone the public `k8s-home` repository and private `k8s-home-secrets` repository.
2. Recreate namespace `tools` and **both** Secrets, `openbao-static-seal` and `openbao-bootstrap`, using the commands in **Install and bootstrap**. Both are needed even for a volume restore: the pod references the bootstrap Secret and will not start without it. (The `openbao-tls` certificate is issued by cert-manager when the chart is applied.)
3. Choose how to restore OpenBao's data:
   - **Velero volume backup:** Argo CD syncs OpenBao as soon as `bootstrap.sh` has run, and the StatefulSet then creates an **empty** `data-openbao-0`. Velero will not restore over it. Stop that first:
     ```bash
     # appsconfigurator self-heals the openbao Application, so pause it first
     kubectl -n argocd patch application appsconfigurator --type=json -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]'
     kubectl -n argocd patch application openbao --type=json -p '[{"op":"remove","path":"/spec/syncPolicy/automated"}]'
     # review first: these delete the empty instance (only on a fresh cluster!)
     kubectl -n tools delete statefulset openbao
     kubectl -n tools delete pvc data-openbao-0
     ```
     Then restore the PVC, for example `velero restore create --from-backup <backup-name> --include-namespaces tools --include-resources persistentvolumeclaims,volumesnapshots.snapshot.storage.k8s.io,volumesnapshotcontents.snapshot.storage.k8s.io --wait` (the snapshot objects must be included: restoring only the PVC leaves it `Pending`), and wait until `data-openbao-0` is `Bound`. Then re-enable sync by re-running the `helm upgrade argocd` command from [`virt01/argocd/readme.md`](../../argocd/readme.md) (it restores `appsconfigurator`, which restores the openbao Application). OpenBao reads the restored data and auto-unseals with the saved key; the bootstrap hash is ignored because the store is already initialized. Velero will not restore over an existing PVC, so delete a stale one first.
   - **Raft snapshot (simplest with Argo CD):** let Argo CD create the empty instance and continue. The fresh instance bootstraps itself (it needs the `openbao-bootstrap` Secret, so create it as in **Install and bootstrap**). Log in as that temporary `admin`, then run `bao operator raft snapshot restore <snapshot-file>`. The restore replaces the temporary instance's data with the snapshot, including its users: afterwards log in with the `admin` password and the recovery keys the original instance had.
4. Check that the Argo CD Application `openbao` is Synced and Healthy; it creates the ClusterIP Service and Traefik Ingress. The StatefulSet claim is named `data-openbao-0`.
5. For a Raft snapshot restore, set `BAO_ADDR` and log in as the temporary `admin` to restore the saved snapshot:
   ```bash
   export BAO_ADDR="https://openbao.nf.lab"
   bao login -method=userpass username=admin
   bao operator raft snapshot restore "$HOME/repositories/k8s-home-secrets/openbao/raft-YYYYMMDD-HHMMSS.snap"
   ```
   `bao login` prompts for the password you hashed into `openbao-bootstrap`. After the restore, sign in again with the original instance's `admin` password.
6. Check `bao status`; the restored instance should report `Initialized: true` and `Sealed: false`.

See the [OpenBao Raft snapshot command documentation](https://openbao.org/docs/commands/operator/raft/) for snapshot save and restore details. Do not use `-force` for routine restores; it bypasses checks that the seal keys match the snapshot.

Keep the key, recovery keys, and data backups available independently of the Kubernetes cluster. If the static key is lost, OpenBao cannot decrypt its stored data.

## References

- [OpenBao static seal documentation](https://openbao.org/docs/configuration/seal/static/)
- [OpenBao seal and unseal concepts](https://openbao.org/docs/concepts/seal/)
- [OpenBao Raft snapshot commands](https://openbao.org/docs/commands/operator/raft/)
- [OpenBao Helm chart](https://github.com/openbao/openbao-helm)
