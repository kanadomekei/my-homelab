#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
KUBECONFIG_PATH="${KUBECONFIG:-${ROOT_DIR}/kubeconfig}"
STRICT="${STRICT:-false}"

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl is not installed" >&2
  exit 2
fi

if [[ ! -f "$KUBECONFIG_PATH" ]]; then
  echo "kubeconfig not found: $KUBECONFIG_PATH" >&2
  exit 2
fi

python3 - "$KUBECONFIG_PATH" "$ROOT_DIR" "$STRICT" <<'PY'
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict

kubeconfig, root_dir, strict = sys.argv[1], sys.argv[2], sys.argv[3].lower() == "true"
failures = 0
warnings = 0


def kubectl(*args):
    try:
        return subprocess.check_output(
            ["kubectl", "--kubeconfig", kubeconfig, *args],
            stderr=subprocess.STDOUT,
            text=True,
        )
    except subprocess.CalledProcessError as exc:
        return None


def kubectl_json(*args):
    raw = kubectl(*args, "-o", "json")
    if raw is None:
        return None
    return json.loads(raw)


def emit(status, gate, message):
    global failures, warnings
    if status == "FAIL":
        failures += 1
    elif status == "WARN":
        warnings += 1
    print(f"[{status}] {gate}: {message}")


def quantity_to_gib(value):
    units = {
        "Ki": 1024,
        "Mi": 1024**2,
        "Gi": 1024**3,
        "Ti": 1024**4,
    }
    for suffix, multiplier in units.items():
        if value.endswith(suffix):
            return float(value[: -len(suffix)]) * multiplier / 1024**3
    try:
        return float(value) / 1024**3
    except ValueError:
        return 0.0


print("## Ceph cutover gate")
print()
print("This is read-only. FAIL means the current cluster is not ready to retire")
print("Cozystack/LINSTOR/tenant-root assumptions yet.")
print()

storageclasses = kubectl_json("get", "storageclass")
if storageclasses is None:
    emit("FAIL", "storageclasses", "could not read StorageClasses")
    storageclasses = {"items": []}
scs = {item["metadata"]["name"]: item for item in storageclasses.get("items", [])}
default_scs = [
    name
    for name, item in scs.items()
    if item.get("metadata", {}).get("annotations", {}).get(
        "storageclass.kubernetes.io/is-default-class"
    )
    == "true"
]
if "ceph-block" in scs and scs["ceph-block"].get("provisioner") == "rook-ceph.rbd.csi.ceph.com":
    emit("PASS", "ceph-block", "Rook/Ceph RBD StorageClass exists")
else:
    emit("FAIL", "ceph-block", "Rook/Ceph RBD StorageClass is missing or unexpected")

if default_scs == ["ceph-block"]:
    emit("PASS", "default-storageclass", "ceph-block is the only default StorageClass")
else:
    emit("FAIL", "default-storageclass", f"default StorageClass is {default_scs or '<none>'}, not ceph-block")

ceph_cluster = kubectl_json("get", "cephcluster", "-n", "rook-ceph", "rook-ceph")
if ceph_cluster is None:
    emit("FAIL", "rook-ceph-health", "CephCluster rook-ceph is not readable")
else:
    status = ceph_cluster.get("status", {})
    phase = status.get("phase")
    health = status.get("ceph", {}).get("health")
    if phase == "Ready" and health == "HEALTH_OK":
        emit("PASS", "rook-ceph-health", "CephCluster is Ready / HEALTH_OK")
    else:
        emit("FAIL", "rook-ceph-health", f"CephCluster phase={phase} health={health}")

pvc_list = kubectl_json("get", "pvc", "-A")
if pvc_list is None:
    emit("FAIL", "pvc-inventory", "could not read PVCs")
    pvc_list = {"items": []}

by_sc = defaultdict(lambda: {"count": 0, "gib": 0.0})
for pvc in pvc_list.get("items", []):
    spec = pvc.get("spec", {})
    sc = spec.get("storageClassName") or "<none>"
    size = spec.get("resources", {}).get("requests", {}).get("storage", "0")
    by_sc[sc]["count"] += 1
    by_sc[sc]["gib"] += quantity_to_gib(size)

linstor_pvcs = {
    sc: values for sc, values in by_sc.items() if sc in {"replicated", "local"}
}
if linstor_pvcs:
    details = ", ".join(
        f"{sc}: {values['count']} PVCs/{values['gib']:.3f}Gi"
        for sc, values in sorted(linstor_pvcs.items())
    )
    emit("FAIL", "linstor-pvcs", f"LINSTOR-backed PVCs remain: {details}")
else:
    emit("PASS", "linstor-pvcs", "no replicated/local LINSTOR-backed PVCs remain")

rook_osd_pvcs = [
    pvc
    for pvc in pvc_list.get("items", [])
    if pvc.get("metadata", {}).get("namespace") == "rook-ceph"
    and pvc.get("metadata", {}).get("name", "").startswith("pvc-osd-data-")
]
bad_osd_backing = [
    pvc.get("metadata", {}).get("name")
    for pvc in rook_osd_pvcs
    if pvc.get("spec", {}).get("storageClassName") in {"replicated", "local"}
]
if bad_osd_backing:
    emit("FAIL", "ceph-osd-backing", f"PoC OSD PVCs still sit on LINSTOR: {', '.join(bad_osd_backing)}")
elif rook_osd_pvcs:
    emit("WARN", "ceph-osd-backing", "OSDs are PVC-backed; confirm this is intentional for production")
else:
    emit("PASS", "ceph-osd-backing", "no LINSTOR-backed PoC OSD PVCs detected")

pods = kubectl_json("get", "pods", "-n", "rook-ceph")
if pods is not None:
    osd_nodes = Counter()
    for pod in pods.get("items", []):
        name = pod.get("metadata", {}).get("name", "")
        if re.match(r"rook-ceph-osd-[0-9]+-", name):
            node = pod.get("spec", {}).get("nodeName") or "<pending>"
            osd_nodes[node] += 1
    if len(osd_nodes) >= 3:
        emit("PASS", "ceph-osd-placement", f"OSD Pods are spread across {dict(osd_nodes)}")
    elif osd_nodes:
        emit("FAIL", "ceph-osd-placement", f"OSD Pod placement is not failure-domain safe: {dict(osd_nodes)}")
    else:
        emit("WARN", "ceph-osd-placement", "no OSD Pods detected")
else:
    emit("WARN", "ceph-osd-placement", "could not read rook-ceph Pods")

cdiconfig = kubectl_json("get", "cdiconfig", "config")
effective_scratch = None
if cdiconfig is not None:
    effective_scratch = cdiconfig.get("status", {}).get("scratchSpaceStorageClass")
cdi = kubectl_json("get", "cdi", "cdi")
spec_scratch = None
if cdi is not None:
    spec_scratch = cdi.get("spec", {}).get("config", {}).get("scratchSpaceStorageClass")
if effective_scratch == "ceph-block" and spec_scratch == "ceph-block":
    emit("PASS", "cdi-scratch", "CDI scratch is explicitly ceph-block")
else:
    emit("FAIL", "cdi-scratch", f"CDI scratch spec={spec_scratch or '<unset>'} effective={effective_scratch or '<unknown>'}")

kv_hr = kubectl_json("get", "helmrelease", "-n", "cozy-kubevirt", "kubevirt")
cdi_hr = kubectl_json("get", "helmrelease", "-n", "cozy-kubevirt-cdi", "kubevirt-cdi")
cozy_owned = []
for label, hr in (("kubevirt", kv_hr), ("cdi", cdi_hr)):
    if hr is None:
        continue
    owners = hr.get("metadata", {}).get("ownerReferences", [])
    if any(owner.get("kind") == "Package" and "cozystack" in owner.get("name", "") for owner in owners):
        cozy_owned.append(label)
if cozy_owned:
    emit("FAIL", "kubevirt-cdi-ownership", f"Cozystack still owns: {', '.join(cozy_owned)}")
else:
    emit("PASS", "kubevirt-cdi-ownership", "KubeVirt/CDI are not detected as Cozystack Package-owned")

cozystack_resources = []
for resource in (
    "vminstances.apps.cozystack.io",
    "vmdisks.apps.cozystack.io",
    "monitorings.apps.cozystack.io",
    "ingresses.apps.cozystack.io",
    "tenants.apps.cozystack.io",
):
    data = kubectl_json("get", resource, "-A")
    if data is None:
        continue
    count = len(data.get("items", []))
    if count:
        cozystack_resources.append(f"{resource}={count}")
if cozystack_resources:
    emit("FAIL", "cozystack-app-resources", "Cozystack app resources remain: " + ", ".join(cozystack_resources))
else:
    emit("PASS", "cozystack-app-resources", "no checked Cozystack app resources remain")

namespaces = kubectl_json("get", "namespace")
ns_names = {item.get("metadata", {}).get("name") for item in (namespaces or {}).get("items", [])}
if "tenant-root" in ns_names:
    emit("FAIL", "tenant-root", "tenant-root namespace still exists")
else:
    emit("PASS", "tenant-root", "tenant-root namespace is absent")

bsl = kubectl_json("get", "backupstoragelocation", "-n", "velero", "migration-test")
if bsl is None:
    emit("FAIL", "velero-bsl", "BackupStorageLocation velero/migration-test is missing")
else:
    phase = bsl.get("status", {}).get("phase")
    if phase == "Available":
        emit("PASS", "velero-bsl", "migration-test BackupStorageLocation is Available")
    else:
        emit("FAIL", "velero-bsl", f"migration-test BackupStorageLocation phase={phase}")

backups = kubectl_json("get", "backups.velero.io", "-n", "velero")
completed_migration_backups = []
if backups is not None:
    for backup in backups.get("items", []):
        spec = backup.get("spec", {})
        status = backup.get("status", {})
        if spec.get("storageLocation") == "migration-test" and status.get("phase") == "Completed":
            completed_migration_backups.append(backup.get("metadata", {}).get("name"))
if completed_migration_backups:
    emit("PASS", "velero-migration-backup", f"Completed migration-test backups: {', '.join(sorted(completed_migration_backups)[-3:])}")
else:
    emit("FAIL", "velero-migration-backup", "no Completed migration-test backup found")

restores = kubectl_json("get", "restores.velero.io", "-n", "velero")
completed_restores = []
if restores is not None:
    for restore in restores.get("items", []):
        status = restore.get("status", {})
        name = restore.get("metadata", {}).get("name")
        if status.get("phase") == "Completed":
            completed_restores.append(name)
if completed_restores:
    emit("PASS", "velero-restore", f"Completed restores exist: {', '.join(sorted(completed_restores)[-3:])}")
else:
    emit("FAIL", "velero-restore", "no Completed Velero restore found")

argo_apps = kubectl_json("get", "applications", "-n", "argocd")
if argo_apps is None:
    emit("WARN", "argocd", "could not read Argo CD Applications")
else:
    unhealthy = []
    for app in argo_apps.get("items", []):
        status = app.get("status", {})
        sync = status.get("sync", {}).get("status")
        health = status.get("health", {}).get("status")
        if sync != "Synced" or health != "Healthy":
            unhealthy.append(f"{app.get('metadata', {}).get('name')}({sync}/{health})")
    if unhealthy:
        emit("FAIL", "argocd", "Applications not Synced/Healthy: " + ", ".join(unhealthy))
    else:
        emit("PASS", "argocd", "all Argo CD Applications are Synced/Healthy")

patterns = [
    r"apps\.cozystack\.io",
    r"tenant-root",
    r"svc\.cozy\.local",
    r"cozy\.local",
    r"linstor",
]
repo_hits = 0
repo_paths = [
    os.path.join(root_dir, "home-server", "apps"),
    os.path.join(root_dir, "home-server", "gitops"),
    os.path.join(root_dir, ".github", "workflows"),
]
repo_paths = [path for path in repo_paths if os.path.exists(path)]
try:
    proc = subprocess.run(
        [
            "rg",
            "-n",
            "--hidden",
            "--glob",
            "!.git",
            "--glob",
            "!secrets.yaml",
            "--glob",
            "!secrets.encrypted.yaml",
            "--glob",
            "!*.enc.yaml",
            "--glob",
            "!*.encrypted",
            "|".join(patterns),
            *repo_paths,
        ],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    filtered_hits = []
    for line in proc.stdout.splitlines():
        if not line.strip():
            continue
        path, _, remainder = line.partition(":")
        _, _, text = remainder.partition(":")
        if path.endswith((".md", ".txt")):
            continue
        if text.lstrip().startswith("#"):
            continue
        filtered_hits.append(line)
    repo_hits = len(filtered_hits)
except FileNotFoundError:
    repo_hits = -1

if repo_hits == 0:
    emit("PASS", "active-repo-assumptions", "no checked active manifest/workflow references found")
elif repo_hits > 0:
    emit("FAIL", "active-repo-assumptions", f"{repo_hits} checked references remain in active manifest/workflow paths")
    for hit in filtered_hits:
        print(f"       {hit}")
else:
    emit("WARN", "active-repo-assumptions", "rg is not installed")

print()
print(f"Summary: failures={failures} warnings={warnings}")
if strict and failures:
    raise SystemExit(1)
PY
