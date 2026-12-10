# Kubernetes Upgrade Runbook (Single Node, Ubuntu 26.04, kubeadm)

Last reviewed: 2026-12-10 (planned path: 1.36.2 control plane -> 1.36.8 -> 1.37.4).

Use one variable for the target Kubernetes version, then run the commands in order.
A human runs every command that changes the cluster. Read each command's output
before moving to the next step.

## 0. Ground rules

- Paste only command lines, not the markdown fence lines (` ```bash ` or ` ``` `).
- If your shell prompt changes to `>`, cancel with `Ctrl+C` and re-run the command.
- Keep all variable commands in the same shell session. If the session is lost, redo step 1.
- Upgrade one minor version at a time (for example 1.36 -> 1.37). Patch upgrades
  within a minor can jump straight to the newest patch.
- Do not use `exit` in pasted blocks: on a remote shell it closes your SSH session.
  Blocks print `STOP:` instead. Stop when you see it.
- Expect a short API outage while the control-plane static pods restart. This is a
  single-node cluster, so there is no failover.

### Facts about this cluster

| Item | Value |
|---|---|
| Node | `virt01` (only node, control plane and workloads) |
| etcd | local (kubeadm-managed), data on ZFS dataset `ssd01/etcd` mounted at `/var/lib/etcd` |
| containerd | on ZFS dataset `ssd01/containerd` |
| kubelet `maxPods` | `200` (kubeadm resets it to 110 unless it is in the `kubelet-config` ConfigMap, see step 8) |
| Drain | **Not used.** `pg-db-primary` and `guacamole-db-primary` (CloudNativePG) and `calico-kube-controllers` have 0 allowed disruptions, so a drain hangs. |
| CNI and add-ons to recheck after a minor upgrade | Calico + Tigera operator, Multus (`v3.8`, old), Antrea `cni-dhcp-daemon` and `route-override` (`:latest`), MetalLB, Traefik, CloudNativePG, Argo CD, Velero, cert-manager, External Secrets, Sealed Secrets, OpenBao |

## 1. Choose the target version

```bash
# Newest release overall, and newest patch in each minor you care about
curl -fsSL https://dl.k8s.io/release/stable.txt; echo
curl -fsSL https://dl.k8s.io/release/stable-1.36.txt; echo
curl -fsSL https://dl.k8s.io/release/stable-1.37.txt; echo
```

`apt-cache madison kubeadm` only lists the minor your apt repo currently points
to, so it cannot discover the next minor. Use the URLs above, then set:

```bash
# Edit this
TARGET_K8S_VERSION="1.37.4"

# Derived values (do not edit)
TARGET_K8S_MINOR="${TARGET_K8S_VERSION%.*}"
TARGET_K8S_DEB_VERSION="${TARGET_K8S_VERSION}-1.1"
NODE_NAME="$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')"

# Fail early if any variable is empty
: "${TARGET_K8S_VERSION:?required}"
: "${TARGET_K8S_MINOR:?required}"
: "${TARGET_K8S_DEB_VERSION:?required}"
: "${NODE_NAME:?required}"
echo "target=v${TARGET_K8S_VERSION} deb=${TARGET_K8S_DEB_VERSION} node=${NODE_NAME}"
```

## 2. Preflight

### 2.1 Cluster state

```bash
kubectl version
kubectl get nodes -o wide
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
kubectl get pdb -A
kubectl -n kube-system get pods -o custom-columns=N:.metadata.name,I:.spec.containers[*].image
kubectl get --raw /metrics | grep '^apiserver_requested_deprecated_apis'
sudo kubeadm certs check-expiration
```

Notes:
- Fix or explain any non-Running pod before you start, so it is not blamed on the upgrade.
- Kubelet must not be newer than the apiserver. If `kubectl version` shows the node/kubelet ahead of
  the server, a previous upgrade stopped before `kubeadm upgrade apply`. Finish that first.
- `kubeadm upgrade apply` renews the certificates that are in the `kubeadm-config` managed set.

### 2.2 Read the release notes (minor upgrades: required, patches: skim)

Open the changelog for the target minor and read **Urgent Upgrade Notes**, **Deprecation** and
**Removal** (`https://github.com/kubernetes/kubernetes/blob/master/CHANGELOG/CHANGELOG-<minor>.md`).
Then check this node for the usual breakers:

```bash
# Flags that a newer kubelet may reject
sudo cat /var/lib/kubelet/kubeadm-flags.env
sudo cat /etc/default/kubelet
systemctl cat kubelet --no-pager

# Kubelet config that changed meaning between versions
sudo grep -nE -A3 'maxPods|eventRecordQPS|eventBurst|featureGates' /var/lib/kubelet/config.yaml
sudo grep -E '^kubelet:' /etc/subuid /etc/subgid
```

Checked for 1.37 on 2026-12-10 (all clear on this node):

| 1.37 change | Check | Result |
|---|---|---|
| Removed cAdvisor kubelet flags (`--containerd` and others) fail kubelet start | `kubeadm-flags.env`, `/etc/default/kubelet`, unit drop-ins | Empty / stock |
| `eventRecordQPS: 0` now means unlimited | `config.yaml` | Not set |
| User-namespace ID range (`/etc/subuid`) must end below 4294967295 | `/etc/subuid`, `hostUsers: false` pods | No kubelet entry, no such pods |
| `scheduling.k8s.io/v1alpha2` removed | `kubectl api-resources --api-group=scheduling.k8s.io` | Only `v1` served |
| SELinuxMount GA | `/sys/fs/selinux` | Not present (Ubuntu) |
| Default etcd becomes 3.7.0 | `kubeadm upgrade apply` upgrades etcd | Expect 3.6.x -> 3.7.0, so take backups first |
| kube-proxy default mode | `kube-proxy` ConfigMap `mode: ""` | iptables, unchanged |

For 1.38 and later, repeat this review. Do not assume the table above still applies.

## 3. Backups (do not skip)

Take the etcd snapshot and the ZFS snapshot before changing any package.

```bash
BACKUP_DIR="/root/k8s-upgrade-backup-$(date +%F-%H%M%S)"
sudo mkdir -p "${BACKUP_DIR}" && sudo chmod 700 "${BACKUP_DIR}"

# 1. etcd snapshot (written into the host's /var/lib/etcd via the pod's hostPath mount)
kubectl -n kube-system exec "etcd-${NODE_NAME}" -- etcdctl \
  --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /var/lib/etcd/pre-upgrade.db
sudo cp -a /var/lib/etcd/pre-upgrade.db "${BACKUP_DIR}/etcd-snapshot.db"
kubectl -n kube-system exec "etcd-${NODE_NAME}" -- etcdutl snapshot status /var/lib/etcd/pre-upgrade.db -w table

# 2. ZFS snapshot of the etcd dataset (taken after the snapshot file exists, so it contains it)
sudo zfs snapshot "ssd01/etcd@pre-upgrade-$(date +%F)"
sudo zfs list -t snapshot -o name,creation | grep 'ssd01/etcd'

# 3. Config, PKI (contains private keys: keep this directory private), kubelet and apt state
sudo cp -a /etc/kubernetes "${BACKUP_DIR}/etc-kubernetes"
sudo cp -a /var/lib/kubelet/config.yaml /var/lib/kubelet/kubeadm-flags.env "${BACKUP_DIR}/"
sudo cp -a /etc/apt/sources.list.d/kubernetes.list /etc/apt/keyrings/kubernetes-apt-keyring.gpg "${BACKUP_DIR}/"
kubectl -n kube-system get configmap kubeadm-config -o yaml | sudo tee "${BACKUP_DIR}/kubeadm-config.yaml" >/dev/null
kubectl -n kube-system get configmap kubelet-config -o yaml | sudo tee "${BACKUP_DIR}/kubelet-config.yaml" >/dev/null
kubectl get nodes -o wide | sudo tee "${BACKUP_DIR}/nodes.txt" >/dev/null
kubectl get pods -A -o wide | sudo tee "${BACKUP_DIR}/pods.txt" >/dev/null
echo "Backup written to ${BACKUP_DIR}"
```

Notes:
- Confirm `etcdutl snapshot status` prints a hash and revision. If it errors, the snapshot is not usable: stop.
- Copy `${BACKUP_DIR}` off this host (it lives on the same machine as the cluster). It holds the cluster PKI.
- Velero covers workload data, not the control plane. Confirm its latest backups are recent, but do not rely on it here.
- Keep the backup and ZFS snapshot until the cluster has been stable for a few days, then
  `sudo zfs destroy ssd01/etcd@pre-upgrade-<date>` and remove old `/root/k8s-upgrade-backup-*`.
- If `kubeadm certs check-expiration` shows expired etcd or apiserver-etcd-client certs, renew them
  (`sudo kubeadm certs renew all`) before running `kubeadm upgrade apply`.

### 3.1 Sanity-check `kubeadm-config`

This cluster uses local etcd, and `kubeadm-config` has no `extraArgs`. Confirm that is still true:

```bash
kubectl -n kube-system get configmap kubeadm-config -o jsonpath='{.data.ClusterConfiguration}' \
  | grep -nE 'etcd:|local:|external:|extraArgs|certFile|keyFile'
sudo grep -E 'etcd-(certfile|keyfile)' /etc/kubernetes/manifests/kube-apiserver.yaml
```

Expected: `local:` under `etcd:`, no `external:`, and the apiserver manifest points at
`apiserver-etcd-client.crt` / `apiserver-etcd-client.key`.

**Also compare the ConfigMap's networking with what is actually running.** `kubeadm upgrade apply` regenerates the
control-plane manifests from this ConfigMap, so a wrong value becomes a crash-looping controller-manager:

```bash
kubectl -n kube-system get configmap kubeadm-config -o jsonpath='{.data.ClusterConfiguration}' | grep -A4 '^networking'
kubectl get node "${NODE_NAME}" -o jsonpath='{.spec.podCIDRs}{"\n"}'
kubectl -n kube-system get pod "kube-controller-manager-${NODE_NAME}" \
  -o jsonpath='{range .spec.containers[0].command[*]}{@}{"\n"}{end}' | grep -E 'cluster-cidr|service-cluster'
kubectl -n kube-system get pod "kube-apiserver-${NODE_NAME}" \
  -o jsonpath='{range .spec.containers[0].command[*]}{@}{"\n"}{end}' | grep service-cluster
kubectl -n kube-system get configmap kube-proxy -o jsonpath='{.data.config\.conf}' | grep clusterCIDR
```

Expected for this cluster (see `docs/deployment/README.md`): `podSubnet: 10.244.0.0/16,fd00:244::/64`,
`serviceSubnet: 10.96.0.0/16,fd00:96::/112`, node `podCIDRs` `["10.244.0.0/24","fd00:244::/64"]`, and the live
`--cluster-cidr` / `--service-cluster-ip-range` flags equal to the ConfigMap, and the `kube-proxy` ConfigMap's
`clusterCIDR` equal to `10.244.0.0/16,fd00:244::/64`. `kubeadm upgrade apply` also warns about the last one at the
start (`The recommended value for "clusterCIDR" in "KubeProxyConfiguration" is: ...; the provided value is: ...`):
treat that warning as a stop sign, not noise. **Fix any difference before step 7.**

History (2026-12-10): the ConfigMap held `2001:db8:42::` ranges, copied from the install guide's "Reset / Change IP"
block. The first `kubeadm upgrade apply` regenerated the controller manager with `--cluster-cidr=...2001:db8:42::/56`;
it then exited at startup with `cidr fd00:244::/64 is out the range of cluster cidr 2001:db8:42::/56`, and the next
apply stopped at the `CreateJob` preflight check because no controller manager was running to create the Job's pod.

History: an earlier upgrade kept rewriting kube-apiserver with `--etcd-certfile=.../etcd/server.crt` because
`kubeadm-config` carried an `etcd.external` block with the wrong certs. If that reappears, fix the
ConfigMap (`etcd.external.certFile/keyFile` must be the `apiserver-etcd-client` pair; in
`kubeadm.k8s.io/v1beta4` any `extraArgs` is a list of `{name, value}` entries, not a map) and re-run step 7.

## 4. Drain (this cluster: skip)

Do not drain `virt01`. The CloudNativePG primaries and `calico-kube-controllers` have 0 allowed
disruptions, so `kubectl drain` blocks, and the only node has nowhere to move workloads anyway.

Expect most containers to keep running through the control-plane restart. A kubelet upgrade can change
a container's spec hash and restart some of them, so brief pod restarts are normal.

If you ever do drain (for example a future multi-node cluster), run
`kubectl drain "${NODE_NAME}" --ignore-daemonsets --delete-emptydir-data` and finish step 10 with
`kubectl uncordon "${NODE_NAME}"`.

## 5. Point the apt repo at the target minor

For a patch upgrade this is a no-op. Running it anyway is safe: it overwrites the sources file, which also
repairs a malformed one.

```bash
sudo mkdir -p /etc/apt/keyrings

echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v${TARGET_K8S_MINOR}/deb/ /" \
  | sudo tee /etc/apt/sources.list.d/kubernetes.list >/dev/null

curl -fsSL "https://pkgs.k8s.io/core:/stable:/v${TARGET_K8S_MINOR}/deb/Release.key" \
  | sudo gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg

sudo apt-get update
apt-cache madison kubeadm | head -n 5
```

## 6. Upgrade kubeadm

```bash
if apt-cache madison kubeadm | awk '{print $3}' | grep -qx "${TARGET_K8S_DEB_VERSION}"; then
  sudo apt-mark unhold kubeadm
  sudo apt-get install -y "kubeadm=${TARGET_K8S_DEB_VERSION}"
  sudo apt-mark hold kubeadm
  kubeadm version -o short
else
  echo "STOP: kubeadm=${TARGET_K8S_DEB_VERSION} is not in the repo. Available:"
  apt-cache madison kubeadm | head -n 10
fi
```

The installed `kubeadm` must be exactly `v${TARGET_K8S_VERSION}` before step 7. If it is not,
stop and fix `TARGET_K8S_VERSION` or the repo. There is no silent fallback to another patch.

## 7. Plan, dry-run and apply the control-plane upgrade

Pre-pull the images first. It shortens the outage during apply.

```bash
sudo kubeadm config images pull --kubernetes-version "v${TARGET_K8S_VERSION}"
sudo kubeadm upgrade plan
sudo kubeadm upgrade apply "v${TARGET_K8S_VERSION}" --dry-run
```

Read the plan: it lists the component versions it will move to, including the etcd version. Then apply.
`kubeadm` asks `[y/N]`: read the prompt and answer `y`. Do not add `-y`.

```bash
sudo kubeadm upgrade apply "v${TARGET_K8S_VERSION}"
```

**Do not add `--ignore-preflight-errors=CreateJob` as a reflex.** That check creates a short-lived Job, and Jobs only
get pods when `kube-controller-manager` is running. If it fails, diagnose first:

```bash
kubectl -n kube-system get pods | grep -E 'etcd|apiserver|controller-manager|scheduler'
kubectl -n kube-system logs "kube-controller-manager-${NODE_NAME}" --tail=30
kubectl -n kube-system get jobs
```

A `CrashLoopBackOff` controller manager is a real fault: fix it (step 3.1 covers the usual cause) and re-run. Only
if every control-plane pod is healthy and the Job still times out is the flag reasonable. If a failed attempt left
`upgrade-health-check-*` Jobs behind, they are harmless and can be deleted by a human afterwards.

Notes:
- `kubeadm` backs up the manifests and the etcd data to `/etc/kubernetes/tmp/kubeadm-backup-*` before
  changing them, and rolls back on failure. Do not delete those directories until the cluster is stable.
- The apiserver is unreachable for a short time while its static pod restarts. `kubectl` errors during
  that window are expected: wait and retry.
- If the apply fails, compare the live and generated `kube-apiserver` manifests and confirm the etcd client
  cert paths still point at `apiserver-etcd-client.crt` and `.key` (step 3.1).

### Gate: do not continue unless the control plane is on the target

```bash
SERVER_VER="$(kubectl version | awk '/Server Version/ {print $3}')"
if [ "${SERVER_VER}" = "v${TARGET_K8S_VERSION}" ]; then
  echo "OK: control plane is ${SERVER_VER}"
else
  echo "STOP: server is '${SERVER_VER}', expected v${TARGET_K8S_VERSION}. Do not upgrade the kubelet yet."
fi
kubectl -n kube-system get pods -o custom-columns=N:.metadata.name,I:.spec.containers[*].image
```

The kubelet and kubectl upgrade in step 9 must only run after this prints `OK`. Installing a newer kubelet
while the control plane is older breaks the version skew rules.

## 8. Keep `maxPods` at 200

`kubeadm upgrade apply` regenerates `/var/lib/kubelet/config.yaml` from the `kubelet-config` ConfigMap.
If `maxPods` is not in that ConfigMap, the kubelet goes back to 110 and rejects new pods on a node with
many workloads.

History: during the 1.36.8 upgrade `maxPods` came back as 110 and had to be added by hand. As of 2026-12-10
the `kubelet-config` ConfigMap contains `maxPods: 200`, so the one-time fix below is already done. Still
run the checks: confirm the node file after apply, and confirm the ConfigMap after the 1.37 upgrade.

One-time fix (skip it if the first command below prints a `maxPods` line):

```bash
kubectl -n kube-system get configmap kubelet-config -o jsonpath='{.data.kubelet}' | grep -n maxPods
# If that printed nothing, add "maxPods: 200" at the top level of the kubelet document:
kubectl -n kube-system edit configmap kubelet-config
```

After step 7, check the node file and fix it before the kubelet package is installed (installing the
package can restart the kubelet):

```bash
sudo grep -n maxPods /var/lib/kubelet/config.yaml
# Only if it is missing or not 200:
sudo sed -i '/^maxPods:/d' /var/lib/kubelet/config.yaml
echo "maxPods: 200" | sudo tee -a /var/lib/kubelet/config.yaml >/dev/null
```

## 9. Upgrade kubelet and kubectl

Run this only after the step 7 gate printed `OK`.

```bash
sudo apt-mark unhold kubelet kubectl
sudo apt-get install -y "kubelet=${TARGET_K8S_DEB_VERSION}" "kubectl=${TARGET_K8S_DEB_VERSION}"
sudo apt-mark hold kubelet kubectl
sudo systemctl daemon-reload
sudo systemctl restart kubelet
```

## 10. Verify cluster health

```bash
kubelet --version
kubectl version
kubectl get nodes -o wide
kubectl get node "${NODE_NAME}" -o jsonpath='{.status.capacity.pods}{"\n"}'
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
kubectl -n kube-system get pods -o custom-columns=N:.metadata.name,I:.spec.containers[*].image
kubectl get --raw '/readyz?verbose' | tail -n 3
sudo kubeadm certs check-expiration | head -n 6
apt-mark showhold
journalctl -u kubelet -n 50 --no-pager

# Workloads and operators that depend on the API
kubectl -n argocd get applications
kubectl get clusters.postgresql.cnpg.io -A
kubectl -n tigera-operator get pods
kubectl get pods -A | grep -iE 'multus|calico-node|metallb|traefik'
```

Expect:
- Node `Ready` at `v${TARGET_K8S_VERSION}`, capacity pods `200`.
- apiserver, controller-manager, scheduler **and kube-proxy** images at `v${TARGET_K8S_VERSION}`. If kube-proxy still
  runs the old image (the DaemonSet template is updated but the pod keeps the old image), check
  `kubectl -n kube-system rollout status ds/kube-proxy`, then `kubectl -n kube-system rollout restart ds/kube-proxy`.
  etcd and CoreDNS versions are chosen by kubeadm and may legitimately differ from the target.
- `apt-mark showhold` lists `kubeadm`, `kubelet` and `kubectl`.
- No pods stuck in `CreateContainerError` or `ContainerCreating` apart from ones you already knew about.
- Argo CD applications `Synced` and `Healthy` (give them a few minutes to reconcile), CloudNativePG clusters healthy.
- After a minor upgrade, check the Multus pod and a pod that uses a `NetworkAttachmentDefinition`
  (`camera`, `home-assistant`): Multus `v3.8` is old and not covered by the release notes.
- `uncordon` only if you drained in step 4.

### 10.1 Optional: OS updates and reboot

Do this only after step 10 is clean, and as a separate change from the Kubernetes upgrade, so a problem can be
attributed to one or the other. The Kubernetes packages are held, so `apt-get upgrade` leaves them alone.

Before rebooting, make sure the modules this node depends on will load on the new kernel:

```bash
apt-mark showhold                          # kubeadm, kubelet and kubectl must be listed
sudo apt-get update && apt list --upgradable
sudo apt-get upgrade -y
dkms status 2>/dev/null                    # NVIDIA / ZFS modules, if built through DKMS, must show "installed" for the new kernel
zfs version
```

Reboot, then wait a few minutes before judging anything. After a boot, the kubelet accepts pods before the
NVIDIA device plugin and the ZFS CSI driver have re-registered, so GPU and CSI-backed pods can be rejected once and
recreated:

```bash
uname -r
kubectl get nodes -o wide
kubectl get node "${NODE_NAME}" -o jsonpath='{.status.allocatable.nvidia\.com/gpu}{"\n"}'
kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
kubectl get csidrivers
```

Expect:
- Node `Ready`, GPU allocatable restored, `zfs.csi.openebs.io` listed under CSI drivers.
- Replacement pods `Running`. The old ones remain as `Unknown`/`Failed` with
  `UnexpectedAdmissionError ... no healthy devices present ... nvidia.com/gpu` or
  `driver name zfs.csi.openebs.io not found`. This is stale, not a fault.
  Review them, then remove the stale records with `kubectl -n <ns> delete pod <name>`.
- CronJobs that ran during the restart window may report one failed run. Argo CD shows the app `Degraded` until the
  next hourly run succeeds.

## 11. Rollback

Reinstalling older packages is not a rollback. After `kubeadm upgrade apply` the control-plane manifests
and, on some upgrades, the etcd data format have moved on. Use these in order of severity:

```bash
# Quick signals
kubectl get events -A --sort-by=.lastTimestamp | tail -n 50
journalctl -u kubelet -n 200 --no-pager
sudo ls /etc/kubernetes/tmp/
```

1. **The apply failed.** kubeadm restores the manifests and etcd data from `/etc/kubernetes/tmp/kubeadm-backup-*` on its own.
   Read its output, then fix the cause and re-run step 7.
2. **The apply succeeded but the control plane is broken.** Restore the old manifests from
   `/etc/kubernetes/tmp/kubeadm-backup-manifests-*` (or `${BACKUP_DIR}/etc-kubernetes/manifests`) into
   `/etc/kubernetes/manifests/` and let the kubelet restart the static pods.
3. **etcd is damaged (last resort, review each command before running).** Stop the control plane by moving
   `/etc/kubernetes/manifests/*.yaml` out of the way and waiting until `sudo crictl ps` shows no
   `etcd` or `kube-apiserver`. Then either:
   - `sudo zfs rollback ssd01/etcd@pre-upgrade-<date>`, or
   - restore the snapshot: `etcdutl snapshot restore "${BACKUP_DIR}/etcd-snapshot.db" --data-dir /var/lib/etcd-restored`,
     move the old `/var/lib/etcd/member` aside and put the restored `member` directory in its place.
   Put the manifests back (use the **old** version's manifests from the backup so versions match the data), and verify with step 10.

## 12. Optional containerd cleanup

Run this only after the cluster has been stable for a few days. `crictl rmi --prune` deletes images that no
pod uses, including the previous control-plane images you would need for a rollback.

```bash
sudo du -sh /var/lib/containerd
sudo crictl images | wc -l
sudo crictl ps -a | wc -l

sudo crictl ps -a --state Exited -q | xargs -r sudo crictl rm
sudo crictl pods --state NotReady -q | xargs -r sudo crictl rmp
sudo crictl rmi --prune

sudo du -sh /var/lib/containerd
kubectl get nodes -o wide
```

Restarting `containerd` or the kubelet is not needed after pruning.
