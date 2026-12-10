OUT=$HOME/precheck2.txt
{
echo "### calico/tigera"; kubectl get installation default -o jsonpath='{.status.variant} {.status.calicoVersion}{"\n"}'
echo "### add-on images"; kubectl get pods -A -o jsonpath='{range .items[*]}{.spec.containers[*].image}{"\n"}{end}' | tr ' ' '\n' | grep -iE 'calico|tigera|multus|antrea|metallb|traefik|cnpg|cloudnative|velero|argocd' | sort -u
echo "### operator CRDs"; kubectl get crd | grep -iE 'metallb|cnpg|postgresql|tigera|projectcalico'
echo "### runtime";       containerd --version; uname -r
echo "### etcd health";   kubectl get --raw '/readyz?verbose' | tail -n 8
echo "### zfs snapshots"; zfs list -t snapshot -o name,creation 2>&1 | grep -E 'ssd01/(etcd|containerd)' | tail -n 5
} > "$OUT" 2>&1; echo done: $(wc -l < "$OUT") lines
