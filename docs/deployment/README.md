# Rebuilding the virt01 home lab

This runbook takes someone who knows Kubernetes, but not this lab, from a
reinstalled host to a running cluster with all applications restored. Follow the
phases in order: each one depends on the one before it.

| Document | Use it for |
|---|---|
| This file | Order of operations and what must be in hand first |
| [manual-apps.md](manual-apps.md) | Deploying the apps Argo CD does not manage |
| [review-findings.md](review-findings.md) | Known defects that affect a rebuild, and their fixes |
| [CHECKLIST.md](CHECKLIST.md) | Open work from the review, with progress |
| [`ref/k8s-install-ubuntu/readme.md`](../../ref/k8s-install-ubuntu/readme.md) | Exact host commands (phase 1 and 2) |
| [`ref/k8s-install-ubuntu/backup_restore.md`](../../ref/k8s-install-ubuntu/backup_restore.md) | Velero restore commands (phase 7) |

> **Status:** first draft, written from a repository review on 2026-12-08 and
> checked against the live cluster at that date. Lines marked **TODO(owner)**
> could not be answered from the repository and need the lab owner. Read
> [review-findings.md](review-findings.md) before a real rebuild: several
> defects listed there break a clean build today.

## The lab at a glance

- **One node**, `virt01`: Dell R730, Ubuntu 26.04, kubeadm, Kubernetes v1.36.
  The control plane also runs workloads.
- **Storage:** ZFS pools `ssd01` (etcd, containerd, kubelet, app volumes through
  OpenEBS ZFS) and `hdd01` (media). Media tiering uses MergerFS; see
  [`ref/mergerFS/`](../../ref/mergerFS/).
- **GPU:** NVIDIA Tesla P40, host driver 580-server, plus the GPU Operator.
- **Networking:** Calico (VXLAN, BGP off), MetalLB L2, Traefik ingress, Multus.
- **GitOps:** Argo CD deploys everything under `virt01/automated/`. Apps under
  `virt01/manual/` are applied by hand.
- **Secrets:** OpenBao (`virt01/automated/openbao/`, Argo CD Application `openbao`), read by the External
  Secrets Operator through the `openbao` ClusterSecretStore. Paths follow
  `secret/<namespace>/<app>`. Bitnami Sealed Secrets remains for what has to
  exist before OpenBao runs. Source material lives in the private repository
  `nforceroh/k8s-home-secrets`.
- **Backups:** Velero. Daily local snapshots, plus weekly copies to Cloudflare
  R2.

### Key network values

| Item | Value |
|---|---|
| Node / control-plane endpoint | `10.0.0.100` |
| Node interface Calico binds to | `eno1.1000` |
| Pod CIDR | `10.244.0.0/16`, `fd00:244::/64` |
| Service CIDR | `10.96.0.0/16`, `fd00:96::/112` |
| MetalLB pools | `10.0.1.100-200`, `10.0.1.3-90`, `10.0.0.3-10` (source: `virt01/automated/operators/metallb/templates/ipAddressPool.yaml`) |
| Internal DNS (PowerDNS) | `10.0.0.2`; zones `nf.lab`, `k3s.nf.lab`, `test.nf.lab` |
| Internal CA (ACME) | `https://ca.nf.lab/acme/acme/directory` |
| Public zone | `nforcer.com` (Cloudflare) |

## Dependency chain: read this first

Each item can only be recovered if you have the item before it:

```
sealed-secrets key (nf-lab)  ──►  SealedSecrets in git decrypt
                                    ├─► Velero R2 credentials (cf-credentials) ──► OpenBao volume restore
                                    ├─► cert-manager TSIG key + smallstep       ──► internal TLS (nf-lab issuer)
                                    └─► deluge WireGuard config (manual app)
OpenBao static unseal key  ──►  OpenBao data (restored by Velero or Raft snapshot)
                                    └─► External Secrets (ClusterSecretStore "openbao")
                                          ├─► Cloudflare / PowerDNS keys  ──► public TLS and DNS records
                                          ├─► database credentials (mariadb, postgresql)
                                          └─► app secrets (mail, media, iot, tools, torrent, ...)
```

Most app secrets now come from OpenBao, so **OpenBao must be restored before
most apps can start**. Only what OpenBao itself needs stays sealed: Velero's
credentials (to restore OpenBao's volume), the TSIG key and smallstep (internal
certificates), and a few manual-app secrets.

If the sealed-secrets key is lost, Velero cannot reach the offsite backups until
`cf-credentials` is re-created by hand, and so OpenBao cannot be restored from
Velero (a Raft snapshot still works). If the OpenBao unseal key is lost, its
data cannot be decrypted at all.

## Phase 0: Gather access and secret material

Do not start until you have all of these.

**Accounts and access**

- [ ] GitHub: `nforceroh/k8s-home` (public) and `nforceroh/k8s-home-secrets` (private)
- [ ] iDRAC console for the R730
- [ ] OPNsense and PowerDNS at `10.0.0.2` (DNS records, RFC2136 key for cert-manager)
- [ ] Cloudflare account: `nforcer.com` zone and the R2 bucket `velero`

**Secret material** (keep it offline or in `k8s-home-secrets`, never in this repository)

- [ ] **Sealed-secrets private key**, in `k8s-home-secrets/sealed-secrets/`
      (`nf-lab.crt`, `nf-lab.key`). The cluster also holds a key the controller
      generated, `sealed-secrets-keynrnl5`. It was never used and does not need
      restoring.
- [ ] OpenBao static unseal key: `k8s-home-secrets/openbao/static-unseal.key`
- [ ] OpenBao recovery keys (offline)
- [ ] Copy of `/etc/kubernetes/pki` (only needed for the restore path; normally
      kept on ZFS at `/mnt/ssd01/os-backup/etc-kubernetes/`)

**Workstation tools**

| Tool | Version used in the lab |
|---|---|
| kubectl | 1.36 |
| helm | v3 or v4 (`bootstrap.sh` installs v3) |
| kubeseal | 0.39.0 |
| velero CLI | 1.18.2 |
| git | Clone with `--recurse-submodules` |

```bash
git clone --recurse-submodules git@github.com:nforceroh/k8s-home.git
git clone git@github.com:nforceroh/k8s-home-secrets.git ~/repositories/k8s-home-secrets
```

## Phase 1: Prepare the host

Follow sections 1 to 16 of
[`ref/k8s-install-ubuntu/readme.md`](../../ref/k8s-install-ubuntu/readme.md):
package cleanup, AppArmor off, ZFS pool import, netplan VLANs and bridges,
containerd with `SystemdCgroup = true`, swap off, kernel modules, sysctl, kubelet
packages, racadm, and the NVIDIA driver and container toolkit.

Then set up the media storage tiers in [`ref/mergerFS/`](../../ref/mergerFS/)
and the NFS mounts. Media apps expect `/mnt/emby_unified` to exist (see
[ADR 0001](../adr/0001-unified-media-mount.md)).

**Check before you continue:**

```bash
zpool status ssd01 hdd01                 # both ONLINE
df -h | grep -E 'etcd|containerd|kubelet' # mounted from ssd01
nvidia-smi                               # Tesla P40 listed
free -h | grep -i swap                   # 0B
```

> The Ansible roles under `ansible-k8s/` cover part of this phase, but there is no
> playbook or inventory and they target Kubernetes 1.33. Do not use them; the
> reference document above is authoritative.

## Phase 2: Initialise Kubernetes

Choose your path.

### Path A: Restore (ZFS pools intact)

This is the path the lab has used so far. etcd data survives on
`ssd01/etcd`, so the whole cluster state comes back, including Argo CD,
Calico and all Secrets. Follow section 17 of the reference document: restore
PKI, run `kubeadm init` with `--ignore-preflight-errors=DirAvailable--var-lib-etcd`,
configure kubectl, remove the control-plane taint.

After a restore you can usually go straight to **phase 6 (verify)**. If Calico
fails with RBAC or migration errors, use the "Fix Calico RBAC after etcd restore"
section of the reference document.

### Path B: Clean build (no usable etcd)

```bash
sudo kubeadm init \
  --control-plane-endpoint 10.0.0.100 \
  --pod-network-cidr=10.244.0.0/16,fd00:244::/64 \
  --service-cidr=10.96.0.0/16,fd00:96::/112

mkdir -p ~/.kube && sudo cp /etc/kubernetes/admin.conf ~/.kube/config && sudo chown $(id -u):$(id -g) ~/.kube/config
kubectl taint nodes --all node-role.kubernetes.io/control-plane-
kubectl label nodes virt01 node.kubernetes.io/exclude-from-external-load-balancers-
```

Then set kubelet `maxPods: 200` (section 12b of the reference document).

Do **not** apply section 22 of the reference document (kube-proxy IPVS and
`strictARP`). The live cluster runs kube-proxy in iptables mode, and MetalLB
works with that.

## Phase 3: Install the CNI (clean build only)

Argo CD cannot start without a pod network, so Calico is applied once by
`bootstrap.sh` (phase 5) with the same chart version and values Argo CD uses.
Argo CD then adopts it through the `calico-operator` Application (sync wave -2).

`bootstrap.sh` skips this when a Calico Installation already exists (restore
path). To do it by hand instead, follow the Calico block in
[`virt01/bootstrap.sh`](../../virt01/bootstrap.sh). It takes two passes,
because the chart has no CRDs: the operator creates them when it starts.

## Phase 4: Restore the sealed-secrets key (clean build only)

This must happen **before** the sealed-secrets controller starts; otherwise it
generates a new key and nothing in git decrypts. `bootstrap.sh` (phase 5) does
it from `~/repositories/k8s-home-secrets/sealed-secrets/` (override with
`SEALED_SECRETS_KEY_DIR`). By hand:

```bash
KEYS=~/repositories/k8s-home-secrets/sealed-secrets
kubectl create namespace sealed-secrets
kubectl -n sealed-secrets create secret tls nf-lab \
  --cert="$KEYS/nf-lab.crt" --key="$KEYS/nf-lab.key"
kubectl -n sealed-secrets label secret nf-lab \
  sealedsecrets.bitnami.com/sealed-secrets-key=active
```

If the controller is already running when you add the key, restart it:
`kubectl -n sealed-secrets delete pod -l app.kubernetes.io/name=sealed-secrets`.

## Phase 5: Bootstrap Argo CD

```bash
virt01/bootstrap.sh
```

Every step checks first and skips what exists, so it is safe to rerun. It:

1. applies Calico when there is none (phase 3),
2. restores the sealed-secrets key when it is missing (phase 4); it stops if the
   key files are not found,
3. installs the Prometheus Operator CRDs, pinned to the version
   kube-prometheus-stack uses (Traefik and Argo CD render ServiceMonitors),
4. Helm-installs `virt01/argocd` as release `argocd` in namespace `argocd`. The
   chart installs the Argo CD CRDs; existing ones (restore path) are labelled
   so Helm adopts them.

When `updatecli` bumps the Calico or kube-prometheus-stack versions, update
`CALICO_VERSION` and `PROM_OPERATOR_VERSION` at the top of the script.

The `argocd` chart creates the `appsconfigurator` Application. That Application
deploys `virt01/appsConfigurator/templates/`, which in turn creates one
Application or ApplicationSet per folder under `virt01/automated/`.

Argo CD itself is **not** managed by Argo CD. To upgrade it later, follow
[`virt01/argocd/readme.md`](../../virt01/argocd/readme.md).

### Sync order

Sync waves in `virt01/appsConfigurator/templates/` set the order:

| Wave | What |
|---|---|
| -2 | `calico-operator` |
| -1 | `sealed-secrets` |
| 0 | `external-secrets`, `mariadb-operator`, `cnpg-operator` |
| 1 | `cert-manager`; ApplicationSets `csi`, `databases`, `iot`, `mail`, `media`, `tools`, `torrent`; `velero` |
| 2 | other operators (`gpu-operator`, `multus`, `traefik`, `metallb`, `external-dns-*`, `adguard-dns-sync`, `reloader`, `smallstep`, `silence-operator`); ApplicationSets `ai`, `camera` |
| 3 | `monitoring` ApplicationSet |

Waves only order the first apply. Apps that start before their dependency
retry for up to about 10 minutes and then stay degraded until you sync them
again. On a clean build, every app whose secret comes from OpenBao waits for
phase 7.

## Phase 6: Verify the platform

```bash
kubectl get applications -n argocd \
  -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status
```

After a **restore**, every Application should be Synced and Healthy (57 on
2026-12-08). On a **clean build**, apps that use ExternalSecrets stay degraded
until OpenBao is back (phase 7); everything else should be healthy. Then check:

```bash
kubectl get tigerastatus                              # all Available
kubectl get ipaddresspools -n metallb-system
kubectl get clusterissuer                             # nf-lab Ready (letsencrypt-production needs OpenBao)
kubectl get backupstoragelocation -n velero           # default: Available
kubectl get clustersecretstore openbao                # Valid once OpenBao is up
kubectl get pods -A | grep -vE 'Running|Completed'
```

Open `https://argo.k3s.nf.lab` and log in as `admin`. The password's bcrypt
hash is in the private repository, `k8s-home-secrets/argocd/admin-password-values.yaml`,
which `bootstrap.sh` passes to Helm (override with `ARGOCD_ADMIN_VALUES`).
The plaintext is not written down anywhere; the owner knows it. If it is lost,
generate a new hash (see `virt01/argocd/readme.md`) and rerun the `helm upgrade`.

## Phase 7: Restore OpenBao, then application data (clean build only)

**First, OpenBao.** Follow "Restore onto a new Kubernetes cluster" in
[`virt01/automated/openbao/readme.md`](../../virt01/automated/openbao/readme.md):
create the `openbao-static-seal` and `openbao-bootstrap` Secrets, then either
restore a Raft snapshot into the fresh instance Argo CD creates (simplest), or
pause auto-sync and restore the `data-openbao-0` volume with Velero (Argo CD
creates an empty volume first; the readme gives the steps). Then redo step 1 of
[`virt01/automated/operators/external-secrets/readme.md`](../../virt01/automated/operators/external-secrets/readme.md)
if the restored data lacks the Kubernetes auth setup. Check:

```bash
kubectl get clustersecretstore openbao        # Valid, Ready True
kubectl get externalsecrets -A | grep -v SecretSynced   # should list nothing
```

**Then application data.** Velero runs 48 schedules (daily local, weekly to R2);
the list is in [`virt01/automated/velero/readme.md`](../../virt01/automated/velero/readme.md).
To restore one app:

1. Pause Argo CD so it does not fight the restore:
   `kubectl scale deploy,sts -n argocd --all --replicas=0`
2. Pick a backup: `velero get backups | grep <app>`
3. Restore it with the command in
   [`backup_restore.md`](../../ref/k8s-install-ubuntu/backup_restore.md).
4. Scale Argo CD back: rerun `helm upgrade` from phase 5, or scale the
   deployments and statefulsets back to 1.

Home Assistant is not in Velero: after phase 8, restore it from its own menus
(Settings → System → Backups) onto the fresh `ha-config-pvc`.

Suggested order (**TODO(owner):** confirm): OpenBao → `databases` (postgresql,
influxdb, valkey) → `smallstep` → `mail` → `iot` → `tools` → `media` →
`torrent` → `camera`.

## Phase 8: Deploy the manual apps

Follow [manual-apps.md](manual-apps.md). Most are Kustomize directories applied
with `kubectl apply -k`. Many expect PersistentVolumeClaims that phase 7
restores, so restore data first.

## Phase 9: Final checks

- [ ] Every Application Synced and Healthy
- [ ] Each manual app in the inventory responds at its Ingress hostname
- [ ] `velero backup create --from-schedule <one schedule>` completes
- [ ] Alertmanager sends a test e-mail through `smtp.nf.lab`
- [ ] DNS: `dig argo.k3s.nf.lab @10.0.0.2` resolves to the Traefik address
