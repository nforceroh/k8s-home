#!/usr/bin/env bash
# Prove that a Velero backup of OpenBao can actually be restored.
#
#   1. creates a throw-away KV mount (restore-test/) with 3 fictional secrets in the LIVE instance
#   2. takes a Velero backup of the OpenBao PVC (CSI/ZFS snapshot)
#   3. deletes the 3 secrets from the live instance
#   4. restores the backup into a SCRATCH namespace and starts a second OpenBao on it
#   5. checks the 3 deleted secrets are readable there
#   6. cleans up (asks first)
#
# The live PVC is never overwritten: Velero does not restore over an existing PVC, and a test
# should not risk the real data. Every cluster-changing step asks for confirmation.
# Run it yourself (it changes the cluster); DRY_RUN=1 only prints the plan.
#
#   ./test-velero-restore.sh              # creates its own test data (restore-test/: db, mail, api)
#   EXISTING=1 ./test-velero-restore.sh   # reuse the test data you already created (readme, "Step 1")
#   DRY_RUN=1 ./test-velero-restore.sh    # only print the plan
set -euo pipefail

NS="${NS:-tools}"                       # namespace of the live OpenBao
POD="${POD:-openbao-0}"
SCRATCH="${SCRATCH:-openbao-restore-test}"
SPOD="openbao-restore-test"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="openbao-restore-test-${STAMP}"
RESTORE="openbao-restore-test-${STAMP}"
MOUNT="restore-test"
DRY_RUN="${DRY_RUN:-0}"
EXISTING="${EXISTING:-0}"               # 1 = the test data already exists in the live instance
CREATED=0                               # set to 1 only if this script created the mount
PW=""
trap 'PW=""; unset PW' EXIT

say()  { printf '\n\033[1m== %s\033[0m\n' "$*"; }
ok()   { printf '   \033[32mOK\033[0m   %s\n' "$*"; }
bad()  { printf '   \033[31mFAIL\033[0m %s\n' "$*" >&2; }
die()  { bad "$*"; exit 1; }
confirm() {
  [ "$DRY_RUN" = 1 ] && { echo "   [dry-run] would ask: $1"; return 0; }
  read -r -p "   $1 [y/N] " a; [ "$a" = y ] || [ "$a" = Y ] || { echo "   stopped."; exit 1; }
}
live()      { kubectl exec -n "$NS" "$POD" -- env BAO_ADDR=http://127.0.0.1:8200 "$@"; }
scratch()   { kubectl exec -n "$SCRATCH" "$SPOD" -- "$@"; }
# -i (forward stdin) only where a password is piped in, so terminal input is never swallowed
live_in()   { kubectl exec -i -n "$NS" "$POD" -- env BAO_ADDR=http://127.0.0.1:8200 "$@"; }
scratch_in() { kubectl exec -i -n "$SCRATCH" "$SPOD" -- "$@"; }
wait_phase() {  # <kind> <name> <ns> <seconds>  -> prints final phase
  local kind=$1 name=$2 ns=$3 t=$4 p="" i
  for ((i = 0; i < t; i += 5)); do
    p=$(kubectl get "$kind" "$name" -n "$ns" -o jsonpath='{.status.phase}' 2>/dev/null || true)
    case "$p" in Completed|PartiallyFailed|Failed|FailedValidation) echo "$p"; return;; esac
    sleep 5
  done
  echo "Timeout(${p:-none})"
}

if [ "$DRY_RUN" = 1 ]; then
  say "DRY RUN - plan only"
  cat <<EOF
   live OpenBao         : $NS/$POD
   scratch namespace    : $SCRATCH (pod $SPOD)
   Velero backup/restore: $BACKUP / $RESTORE
   test KV mount        : $MOUNT/ (3 fictional secrets: db, mail, api)
   Steps: precheck -> admin login -> create secrets -> backup -> delete secrets
          -> restore PVC into scratch -> start scratch OpenBao -> verify -> cleanup
EOF
  exit 0
fi

say "1/7 Pre-checks"
echo "   kube context: $(kubectl config current-context)"
confirm "This is the cluster you mean to test against?"
for c in kubectl jq; do command -v "$c" >/dev/null || die "$c not found"; done
kubectl get pod -n "$NS" "$POD" >/dev/null || die "pod $NS/$POD not found"
live bao status >/dev/null || die "live OpenBao is sealed or not initialized"
ok "live OpenBao is initialized and unsealed"
[ "$(kubectl -n velero get backupstoragelocations default -o jsonpath='{.status.phase}')" = Available ] \
  || die "Velero backup storage location 'default' is not Available"
ok "Velero backup storage location is Available"
kubectl get ns "$SCRATCH" >/dev/null 2>&1 && die "namespace $SCRATCH already exists - clean it up first"
IMAGE="$(kubectl get sts -n "$NS" openbao -o jsonpath='{.spec.template.spec.containers[0].image}')"
ok "OpenBao image for the scratch instance: $IMAGE"

say "2/7 Log in as admin and create 3 fictional test secrets (live instance)"
read -r -s -p "   admin password: " PW; echo
printf %s "$PW" | live_in bao login -no-print -method=userpass username=admin password=- || die "admin login failed"
ok "logged in"
MOUNT_EXISTS=$(live bao secrets list -format=json | jq -e --arg m "$MOUNT/" 'has($m)' >/dev/null && echo 1 || echo 0)
if [ "$EXISTING" = 1 ]; then
  [ "$MOUNT_EXISTS" = 1 ] || die "EXISTING=1 but mount $MOUNT/ does not exist - create the test data first (readme, Step 1)"
  for s in db mail api; do
    live bao kv get "$MOUNT/$s" >/dev/null 2>&1 || die "$MOUNT/$s is missing - create the test data first (readme, Step 1)"
  done
  ok "using the existing test data in $MOUNT/ (db, mail, api)"
else
  [ "$MOUNT_EXISTS" = 0 ] || die "mount $MOUNT/ already exists - to test with its data run: EXISTING=1 $0"
  confirm "Enable a throw-away kv-v2 mount at $MOUNT/ in the LIVE OpenBao and write 3 fake secrets?"
  live bao secrets enable -path="$MOUNT" kv-v2 >/dev/null
  CREATED=1
  live bao kv put "$MOUNT/db"   username=demo-user  password=fictional-db-pass-1   >/dev/null
  live bao kv put "$MOUNT/mail" username=demo-mail  password=fictional-mail-pass-2 >/dev/null
  live bao kv put "$MOUNT/api"  token=fictional-token-3 >/dev/null
  ok "3 secrets written: $(live bao kv list -format=json "$MOUNT" | jq -r 'join(", ")')"
fi
sleep 5   # let any recent writes reach disk before the snapshot

say "3/7 Velero backup of the OpenBao volume"
confirm "Create Velero Backup $BACKUP (PVC snapshot, auto-expires in 24h)?"
kubectl apply -f - <<EOF >/dev/null
apiVersion: velero.io/v1
kind: Backup
metadata:
  name: $BACKUP
  namespace: velero
spec:
  includedNamespaces: [$NS]
  includedResources: ['*']
  labelSelector:
    matchLabels:
      app.kubernetes.io/name: openbao
  snapshotVolumes: true
  snapshotMoveData: false
  ttl: 24h0m0s
EOF
PHASE="$(wait_phase backups.velero.io "$BACKUP" velero 900)"
echo "   backup phase: $PHASE"
if [ "$PHASE" != Completed ]; then
  kubectl -n velero get backups.velero.io "$BACKUP" -o jsonpath='   errors={.status.errors} warnings={.status.warnings}{"\n"}'
  die "backup did not complete - stopping BEFORE deleting anything. See: velero backup logs $BACKUP"
fi
kubectl -n velero get backups.velero.io "$BACKUP" \
  -o jsonpath='   csi snapshots attempted={.status.csiVolumeSnapshotsAttempted} completed={.status.csiVolumeSnapshotsCompleted}{"\n"}'
ok "backup completed"

say "4/7 Delete the 3 test secrets from the live instance"
confirm "Permanently delete $MOUNT/db, $MOUNT/mail, $MOUNT/api from the LIVE OpenBao?"
for s in db mail api; do live bao kv metadata delete "$MOUNT/$s" >/dev/null; done
for s in db mail api; do   # only these three: the mount may hold other test secrets (e.g. note)
  if live bao kv get "$MOUNT/$s" >/dev/null 2>&1; then die "$MOUNT/$s is still present after delete"; fi
done
ok "live instance no longer has db, mail or api"

say "5/7 Restore the backup into scratch namespace $SCRATCH"
confirm "Create namespace $SCRATCH, copy the seal Secret into it, and run a Velero Restore (PVC only)?"
kubectl create namespace "$SCRATCH" >/dev/null
kubectl get secret -n "$NS" openbao-static-seal -o json \
  | jq --arg ns "$SCRATCH" 'del(.metadata.resourceVersion,.metadata.uid,.metadata.creationTimestamp,.metadata.managedFields,.metadata.ownerReferences) | .metadata.namespace=$ns' \
  | kubectl apply -f - >/dev/null
ok "seal Secret copied (cluster-internal copy of the key)"
kubectl apply -f - <<EOF >/dev/null
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: $RESTORE
  namespace: velero
spec:
  backupName: $BACKUP
  includedNamespaces: [$NS]
  # A CSI restore builds the volume from the backed-up VolumeSnapshot, so it must be included
  # (PVC-only restores leave the PVC Pending: "volumesnapshots ... not found").
  includedResources:
    - persistentvolumeclaims
    - volumesnapshots.snapshot.storage.k8s.io
    - volumesnapshotcontents.snapshot.storage.k8s.io
  namespaceMapping:
    $NS: $SCRATCH
  restorePVs: true
EOF
PHASE="$(wait_phase restores.velero.io "$RESTORE" velero 900)"
echo "   restore phase: $PHASE"
if [ "$PHASE" != Completed ]; then
  if command -v velero >/dev/null; then velero restore describe "$RESTORE" 2>/dev/null | sed -n '/^Errors:/,/^Backup:/p' | cut -c1-250 >&2; fi
  kubectl get events -n "$SCRATCH" --field-selector reason=ProvisioningFailed -o jsonpath='{.items[-1].message}' 2>/dev/null | cut -c1-400 >&2 || true
  die "restore did not complete (scratch namespace left in place). More: velero restore logs $RESTORE"
fi
kubectl wait -n "$SCRATCH" --for=jsonpath='{.status.phase}'=Bound pvc/data-openbao-0 --timeout=300s >/dev/null \
  || die "restored PVC did not become Bound: kubectl describe pvc -n $SCRATCH data-openbao-0"
ok "PVC data-openbao-0 restored and Bound in $SCRATCH"

say "6/7 Start a second OpenBao on the restored volume"
kubectl apply -f - <<EOF >/dev/null
apiVersion: v1
kind: ConfigMap
metadata: {name: restore-test-config, namespace: $SCRATCH}
data:
  config.hcl: |
    listener "tcp" {
      address         = "127.0.0.1:8200"
      cluster_address = "127.0.0.1:8201"
      tls_disable     = 1
    }
    storage "raft" {
      path    = "/openbao/data"
      node_id = "openbao-0"
    }
    seal "static" {
      current_key_id = "homelab-static-key-1"
      current_key    = "file:///openbao/secrets/unseal.key"
    }
---
apiVersion: v1
kind: Pod
metadata: {name: $SPOD, namespace: $SCRATCH}
spec:
  securityContext: {runAsUser: 1000, runAsGroup: 1000, runAsNonRoot: true, fsGroup: 1000}
  containers:
    - name: openbao
      image: $IMAGE
      command: [bao, server, -config=/cfg/config.hcl]
      env:
        - {name: BAO_ADDR, value: "http://127.0.0.1:8200"}
        - {name: BAO_API_ADDR, value: "http://127.0.0.1:8200"}
        - {name: BAO_CLUSTER_ADDR, value: "http://127.0.0.1:8201"}
        - {name: HOME, value: /tmp}
      volumeMounts:
        - {name: data, mountPath: /openbao/data}
        - {name: seal, mountPath: /openbao/secrets, readOnly: true}
        - {name: cfg,  mountPath: /cfg, readOnly: true}
  volumes:
    - {name: data, persistentVolumeClaim: {claimName: data-openbao-0}}
    - {name: seal, secret: {secretName: openbao-static-seal, defaultMode: 288}}
    - {name: cfg,  configMap: {name: restore-test-config}}
EOF
kubectl wait -n "$SCRATCH" --for=condition=Ready "pod/$SPOD" --timeout=180s >/dev/null 2>&1 || true
UP=0
for _ in $(seq 1 24); do
  if scratch bao status >/dev/null 2>&1; then UP=1; break; fi
  sleep 5
done
if [ "$UP" != 1 ]; then
  bad "restored OpenBao did not come up unsealed. Last log lines:"
  kubectl logs -n "$SCRATCH" "$SPOD" --tail=15 | cut -c1-200 >&2
  die "see above; the scratch namespace is left in place for inspection"
fi
ok "restored instance is initialized and auto-unsealed from the saved data"

say "7/7 Verify the deleted secrets are in the restored copy"
printf %s "$PW" | scratch_in bao login -no-print -method=userpass username=admin password=- \
  || die "admin login failed on the RESTORED instance (password differs or user data missing)"
ok "admin login works on the restored instance"
RESULT=PASS
for pair in "db:username:demo-user" "mail:username:demo-mail" "api:token:fictional-token-3"; do
  IFS=: read -r s f want <<<"$pair"
  got="$(scratch bao kv get -field="$f" "$MOUNT/$s" 2>/dev/null || true)"
  if [ "$got" = "$want" ]; then ok "$MOUNT/$s ($f) recovered"; else bad "$MOUNT/$s ($f) missing or wrong"; RESULT=FAIL; fi
done
echo
[ "$RESULT" = PASS ] && printf '\033[32mRESULT: PASS - OpenBao data was restored from the Velero backup.\033[0m\n' \
                    || printf '\033[31mRESULT: FAIL\033[0m\n'

say "Cleanup"
echo "   To remove: scratch namespace $SCRATCH (pod, restored PVC, copied seal key), the $MOUNT/ mount in the live"
echo "   instance, and the live admin token cached in the pod. The Velero Backup expires by itself in 24h."
confirm "Clean up now?"
kubectl delete namespace "$SCRATCH" --wait=false >/dev/null && ok "namespace $SCRATCH deleting"
if [ "$CREATED" = 1 ]; then
  live bao secrets disable "$MOUNT" >/dev/null && ok "mount $MOUNT/ removed from live instance"
else
  echo "   mount $MOUNT/ left in place (you created it): remove it with 'bao secrets disable $MOUNT' when done."
fi
live bao token revoke -self >/dev/null 2>&1 && ok "cached live admin token revoked" || true
[ "$RESULT" = PASS ]
