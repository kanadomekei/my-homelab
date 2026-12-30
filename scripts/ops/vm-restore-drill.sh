#!/usr/bin/env bash
# Restore a VM disk from the newest VM backup in R2 into a scratch namespace,
# check it, and delete the namespace. The running VM is not touched.
# usage: vm-restore-drill.sh [BACKUP_NAME]
set -euo pipefail

SOURCE_NS=vm-workloads
PVC=debian-12-lan-root
DRILL_NS=vm-restore-drill

backup="${1:-$(kubectl -n velero get backups.velero.io -l velero.io/schedule-name=velero-vm-weekly -o json |
	jq -r '[.items[] | select(.status.phase == "Completed")] | sort_by(.metadata.creationTimestamp) | last.metadata.name // empty')}"
[[ -n "$backup" ]] || { echo "[FAIL] no completed VM backup found" >&2 && exit 1; }
restore="vm-restore-drill-$(date +%Y%m%d%H%M%S)"

if kubectl get namespace "$DRILL_NS" >/dev/null 2>&1; then
	echo "[FAIL] namespace/$DRILL_NS already exists" >&2
	exit 1
fi
trap 'kubectl delete namespace "$DRILL_NS" --ignore-not-found --wait=false' EXIT

kubectl create -f - <<YAML
apiVersion: velero.io/v1
kind: Restore
metadata:
  name: $restore
  namespace: velero
spec:
  backupName: $backup
  includedNamespaces: [$SOURCE_NS]
  includedResources: [persistentvolumeclaims, persistentvolumes]
  namespaceMapping:
    $SOURCE_NS: $DRILL_NS
  restorePVs: true
  # Skip the empty blocks. Writing them all slows every Ceph disk for minutes.
  uploaderConfig:
    writeSparseFiles: true
YAML

# The disk is only provisioned once a Pod asks for it, so create the Pod first.
for _ in $(seq 60); do
	kubectl -n "$DRILL_NS" get "pvc/$PVC" >/dev/null 2>&1 && break
	sleep 2
done
kubectl -n "$DRILL_NS" apply -f - <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: check
spec:
  restartPolicy: Never
  securityContext:
    runAsUser: 107
    runAsNonRoot: true
    fsGroup: 107
    seccompProfile: {type: RuntimeDefault}
  containers:
    - name: check
      image: docker.io/library/busybox:1.38.0
      # A boot sector signature, the GPT header, and an ext4 superblock.
      command: [sh, -ec]
      args:
        - |
          disk=/disk/disk.img
          hex() { od -An -v -tx1 -j "\$1" -N "\$2" "\$disk" | tr -d ' \n'; }
          ls -l "\$disk"
          [ "\$(hex 510 2)" = 55aa ] || { echo "no boot signature"; exit 1; }
          [ "\$(hex 512 8)" = 4546492050415254 ] || { echo "no GPT header"; exit 1; }
          # The first GPT entry is the root partition. Its start sector is at byte 32.
          start="\$(od -An -tu8 -j 1056 -N 8 "\$disk" | tr -d ' ')"
          [ "\$(hex "\$((start * 512 + 1080))" 2)" = 53ef ] || { echo "no ext4 at sector \$start"; exit 1; }
          echo "root filesystem found at sector \$start"
      securityContext:
        allowPrivilegeEscalation: false
        capabilities: {drop: [ALL]}
      volumeMounts:
        - {name: disk, mountPath: /disk, readOnly: true}
  volumes:
    - name: disk
      persistentVolumeClaim: {claimName: $PVC}
YAML
# Reading the whole disk back from R2 takes tens of minutes.
for _ in $(seq 540); do
	phase="$(kubectl -n velero get "restores.velero.io/$restore" -o jsonpath='{.status.phase}')"
	case "$phase" in
	Completed) break ;;
	Failed | PartiallyFailed | FailedValidation | WaitingForPluginOperationsPartiallyFailed) break ;;
	esac
	sleep 10
done
[[ "$phase" == "Completed" ]] || { echo "[FAIL] restore/$restore phase is $phase" >&2 && exit 1; }

for _ in $(seq 60); do
	phase="$(kubectl -n "$DRILL_NS" get pod/check -o jsonpath='{.status.phase}')"
	[[ "$phase" == Succeeded || "$phase" == Failed ]] && break
	sleep 5
done
kubectl -n "$DRILL_NS" logs check
[[ "$phase" == Succeeded ]] || { echo "[FAIL] the restored disk did not pass the check" >&2 && exit 1; }
echo "[PASS] $backup restores: record it in docs/runbooks/restore-drill-evidence.json"
