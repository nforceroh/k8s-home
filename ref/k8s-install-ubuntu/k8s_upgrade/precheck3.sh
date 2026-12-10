#!/usr/bin/env bash
# Node-local pre-checks for the 1.37 upgrade. Read-only.
# Every step has a timeout and prints live progress, so a stall shows which step it is.
OUT=$HOME/precheck3.txt
: > "$OUT"

step() {  # step "<title>" <command...>
  local title="$1"; shift
  echo ">>> ${title}" >&2
  { echo "### ${title}"; timeout 15 "$@" 2>&1 || echo "(exit $?)"; } >> "$OUT"
}

step "kubelet kubeadm-flags.env (1.37 removed cAdvisor flags such as --containerd)" \
  cat /var/lib/kubelet/kubeadm-flags.env
step "kubelet systemd unit and drop-ins" \
  systemctl cat kubelet --no-pager
step "kubelet config: eventRecordQPS (1.37: 0 = unlimited), featureGates" \
  grep -nE -A3 'eventRecordQPS|eventBurst|featureGates' /var/lib/kubelet/config.yaml
step "subuid/subgid for kubelet (1.37 refuses a range ending at/after 4294967295)" \
  grep -E '^kubelet:' /etc/subuid /etc/subgid
step "SELinux present? (1.37 SELinuxMount GA)" \
  ls /sys/fs/selinux
step "AppArmor enabled?" \
  cat /sys/module/apparmor/parameters/enabled

echo "done: $(wc -l < "$OUT") lines in $OUT" >&2
