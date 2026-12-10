# Argo CD (manual Helm release)

Argo CD is installed by `virt01/bootstrap.sh` as the Helm release `argocd` in
namespace `argocd`. **Argo CD does not manage itself.** A change to this folder,
including a version bump merged by updatecli, does nothing until someone runs
`helm upgrade` by hand.

| File | Purpose |
|---|---|
| `Chart.yaml` | Wrapper chart. `dependencies[0].version` is the upstream [argo-cd chart](https://github.com/argoproj/argo-helm/tree/main/charts/argo-cd) version |
| `values.yaml` | Values for the upstream chart (under `argo-cd:`) |
| `~/repositories/k8s-home-secrets/argocd/admin-password-values.yaml` | **Private repo.** The `admin` password hash and its mtime. Pass it as a second `-f` to every `helm upgrade` and `helm template`: without it the release drops the admin password |
| `templates/` | AppProject `argocd-virt01`, the `appsconfigurator` Application, cluster and OCI repo Secrets, alert rules |
| `updatecli.yaml` | Monthly patch bumps of the upstream chart, opened as pull requests |

## When to upgrade

- After merging an updatecli pull request that changes `virt01/argocd/Chart.yaml`.
- After changing `values.yaml` or `templates/`.
- Check whether the cluster is behind:

```bash
helm list -n argocd                                                         # CHART column: live wrapper version
grep -E '^version|^  version' virt01/argocd/Chart.yaml                      # repo wrapper / upstream chart
kubectl get deploy argocd-server -n argocd -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

## Upgrade procedure

Run from the repository root, on an up-to-date `main`. Nothing below changes
the cluster until step 5.

**1. Fetch the chart.**

```bash
git switch main && git pull
CHART=virt01/argocd
ADMIN_VALUES=~/repositories/k8s-home-secrets/argocd/admin-password-values.yaml   # private repo
test -f $ADMIN_VALUES || echo "missing $ADMIN_VALUES: pull k8s-home-secrets first"
helm dependency build $CHART
```

**2. Find the Argo CD versions involved.**

```bash
kubectl get deploy argocd-server -n argocd -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'   # current
helm show chart $CHART/charts/argo-cd-*.tgz | grep appVersion                                            # new
```

**3. Read the upgrade notes for every minor version crossed.** For example,
v3.4 → v3.6 means reading both
<https://argo-cd.readthedocs.io/en/stable/operator-manual/upgrading/3.4-3.5/> and
<https://argo-cd.readthedocs.io/en/stable/operator-manual/upgrading/3.5-3.6/>.
Patch releases within a minor version have no notes. Look in particular for
anything about Helm or Kustomize rendering, `ServerSideApply`, health checks
(this repository has custom Lua checks for MariaDB in `values.yaml`), and
removed settings.

**4. Preview the change.** Compare the values the release was installed with
against the repository (parsed, so comments and key order do not show), then the
rendered objects. `--api-versions` makes the local render include the
ServiceMonitor and PrometheusRule objects, as the real upgrade will:

```bash
norm() { python3 -c 'import sys,yaml; print(yaml.safe_dump(yaml.safe_load(sys.stdin), sort_keys=True))'; }
# merge FILE...: deep-merge YAML files in order, as helm does with several -f
merge() { python3 -c 'import sys,yaml
def m(a,b):
    for k,v in b.items(): a[k]=m(a[k],v) if isinstance(v,dict) and isinstance(a.get(k),dict) else v
    return a
r={}
for f in sys.argv[1:]: r=m(r,yaml.safe_load(open(f)) or {})
print(yaml.safe_dump(r))' "$@"; }
diff -u <(helm get values argocd -n argocd -o yaml | norm) \
        <(merge $CHART/values.yaml $ADMIN_VALUES | norm)

diff -u <(helm get manifest argocd -n argocd) \
        <(helm template argocd $CHART -n argocd -f $CHART/values.yaml -f $ADMIN_VALUES \
            --api-versions monitoring.coreos.com/v1) | less
```

Expect image tags, `helm.sh/chart` labels and config checksums to change.
Look closely at anything **removed**, at RBAC, and at the `argocd-cm` and
`argocd-cmd-params-cm` ConfigMaps.

**5. Upgrade.**

```bash
helm upgrade argocd $CHART -n argocd -f $CHART/values.yaml -f $ADMIN_VALUES --wait --timeout 10m
```

The chart also upgrades the Argo CD CRDs (`crds.install: true`). Applications
keep running while the Argo CD pods restart; syncing pauses for a minute or two.

**6. Verify.**

```bash
helm list -n argocd                                                       # STATUS deployed, new CHART
kubectl get pods -n argocd                                                # all Running and Ready
kubectl get deploy argocd-server -n argocd -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
kubectl get applications -n argocd --no-headers | awk '{print $2, $3}' | sort | uniq -c   # all Synced Healthy
```

Then log in at <https://argo.k3s.nf.lab>. Allow a few minutes for every
Application to refresh. If an Application stays `OutOfSync` with no real change,
open its diff in the UI. A diff caused only by a new comparison mode (for
example server-side diff, the default for `ServerSideApply` apps since v3.6) can
be switched off per app with the annotation
`argocd.argoproj.io/compare-options: ServerSideDiff=false`.

## Roll back

```bash
helm history argocd -n argocd           # find the last "deployed" revision
helm rollback argocd <revision> -n argocd --wait
```

Rolling back across a minor version is not guaranteed by Argo CD; prefer fixing
forward when the upgrade notes mention migrations.

## Upgrade log

| Date | Wrapper chart | argo-cd chart | Argo CD | Notes |
|---|---|---|---|---|
| 2026-07-20 | 1.0.19 | 10.1.3 | v3.4.5 | |
| 2026-12-08 | 1.0.24 | 10.20.2 | v3.6.3 | Crossed 3.5 and 3.6 notes; server-side diff for `ServerSideApply` apps; notifications ClusterRole dropped (not needed). 57/57 Synced Healthy afterwards |
