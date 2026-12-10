OUT=$HOME/precheck.txt
{
echo "### versions";            kubectl version; kubeadm version -o short; kubelet --version
echo "### nodes";               kubectl get nodes -o wide
echo "### node conditions/taints"; kubectl get nodes -o jsonpath='{range .items[*]}{.status.capacity.pods}{" pods; taints="}{.spec.taints}{"\n"}{end}'
echo "### pods not healthy";    kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded
echo "### kube-system images";  kubectl -n kube-system get pods -o custom-columns=N:.metadata.name,I:.spec.containers[*].image
echo "### kubeadm-config";      kubectl -n kube-system get cm kubeadm-config -o jsonpath='{.data.ClusterConfiguration}'
echo "### kubelet-config";      kubectl -n kube-system get cm kubelet-config -o jsonpath='{.data.kubelet}' | grep -iE 'maxPods|cgroupDriver'
echo "### deprecated API usage (apiserver metric)"; kubectl get --raw /metrics | grep '^apiserver_requested_deprecated_apis'
echo "### PDBs";                kubectl get pdb -A
echo "### CNI / operators";     kubectl get pods -A | grep -iE 'calico|tigera|cilium|argocd|cert-manager|sealed|external-secrets|openbao|velero'
echo "### apt repo";            cat /etc/apt/sources.list.d/kubernetes.list; apt-mark showhold
echo "### apt candidates";      apt-cache madison kubeadm | head -5
echo "### certs";               kubeadm certs check-expiration
echo "### kubelet cfg";         grep -E 'maxPods|cgroupDriver' /var/lib/kubelet/config.yaml
echo "### apiserver manifest etcd flags"; grep -E 'etcd-(certfile|keyfile|cafile|servers)' /etc/kubernetes/manifests/kube-apiserver.yaml
echo "### disk";                df -h / /var/lib/etcd /var/lib/containerd 2>/dev/null
echo "### latest backups";      ls -dt /root/k8s-upgrade-backup-* 2>/dev/null | head -3
} > "$OUT" 2>&1; echo done: $(wc -l < "$OUT") lines
