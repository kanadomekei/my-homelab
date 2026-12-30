#!/usr/bin/env python3
"""Check rules that must hold for everything Flux applies.

Only rules belong here, not copies of configured values: a normal version or
size change must not need a second edit in this file.
"""

import ipaddress
import re
import sys
from pathlib import Path

import yaml

# Losing one of these by accident loses data or the whole cluster.
PROTECTED_NAMESPACES = {"harbor", "kite-system", "monitoring", "rook-ceph", "vault", "velero", "vm-workloads"}
PROTECTED_RELEASES = {
    ("kube-system", "cilium"),
    ("rook-ceph", "rook-ceph"),
    ("rook-ceph", "rook-ceph-cluster"),
    ("vault", "vault"),
    ("velero", "velero"),
    ("harbor", "harbor"),
    ("kite-system", "kite"),
}
# Holds only an SSH public key.
PLAIN_SECRETS = {("vm-workloads", "debian-12-lan-cloudinit")}
WORKLOADS = {"Deployment", "DaemonSet", "StatefulSet", "CronJob", "Job", "Pod"}


def walk(value):
    """Yield every (key, value) pair below value."""
    if isinstance(value, dict):
        for key, item in value.items():
            yield key, item
            yield from walk(item)
    elif isinstance(value, list):
        for item in value:
            yield from walk(item)


def pinned(image):
    if "@sha256:" in image:
        return True
    tag = image.rsplit("/", 1)[-1].partition(":")[2]
    return bool(re.search(r"\d+\.\d+", tag))


def check(documents):
    failures = []

    def key(document):
        metadata = document["metadata"]
        return metadata.get("namespace", "default"), metadata["name"]

    def of(kind, group=""):
        return [d for d in documents if d["kind"] == kind and d["apiVersion"].startswith(group)]

    def prune_disabled(document):
        annotations = document["metadata"].get("annotations") or {}
        return annotations.get("kustomize.toolkit.fluxcd.io/prune") == "disabled"

    units = of("Kustomization", "kustomize.toolkit.fluxcd.io/")
    names = {unit["metadata"]["name"] for unit in units}
    for unit in units:
        name, spec = unit["metadata"]["name"], unit["spec"]
        if name != "flux-system" and spec.get("suspend") is not False:
            failures.append(f"Flux unit {name} must set suspend: false, so a manual suspend is undone")
        for dependency in spec.get("dependsOn", []):
            if dependency["name"] not in names:
                failures.append(f"Flux unit {name} depends on missing unit {dependency['name']}")

    for namespace in of("Namespace", "v1"):
        if namespace["metadata"]["name"] in PROTECTED_NAMESPACES and not prune_disabled(namespace):
            failures.append(f"Namespace {namespace['metadata']['name']} must set prune: disabled")

    releases = {key(release): release for release in of("HelmRelease")}
    for name in PROTECTED_RELEASES:
        if name not in releases:
            failures.append(f"HelmRelease {'/'.join(name)} is missing")
        elif not prune_disabled(releases[name]):
            failures.append(f"HelmRelease {'/'.join(name)} must set prune: disabled")

    managed_secrets = {
        (key(secret)[0], (secret["spec"].get("target") or {}).get("name") or key(secret)[1])
        for secret in of("ExternalSecret")
    }
    for (namespace, name), release in releases.items():
        for field, value in walk(release["spec"].get("values", {})):
            if field.startswith("existingSecret") and not field.endswith("Key") and isinstance(value, str) and value:
                if (namespace, value) not in managed_secrets:
                    failures.append(f"HelmRelease {namespace}/{name} uses Secret {value}, which no ExternalSecret creates")
            if value == "--kubelet-insecure-tls":
                failures.append(f"HelmRelease {namespace}/{name} must verify kubelet certificates")

    for secret in of("Secret", "v1"):
        if key(secret) not in PLAIN_SECRETS and (secret.get("data") or secret.get("stringData")):
            failures.append(f"Secret {'/'.join(key(secret))} has its value in Git")

    for document in documents:
        kind = document["kind"]
        if document["apiVersion"].startswith("velero.io/") and kind in ("Backup", "Restore"):
            failures.append(f"{kind} {'/'.join(key(document))} is a run result, not configuration")
        if kind in WORKLOADS or (kind == "Cluster" and "cnpg.io" in document["apiVersion"]):
            for field, image in walk(document["spec"]):
                if field in ("image", "imageName") and isinstance(image, str) and not pinned(image):
                    failures.append(f"{kind} {'/'.join(key(document))} uses a floating image: {image}")

    schedules = releases.get(("velero", "velero"), {}).get("spec", {}).get("values", {}).get("schedules", {})
    for name, schedule in schedules.items():
        template = schedule["template"]
        if "secrets" not in template.get("excludedResources", []):
            failures.append(f"Velero schedule {name} must not copy Secrets")
        if name.startswith("app-data") and template.get("defaultVolumesToFsBackup") is not True:
            failures.append(f"Velero schedule {name} must copy volume contents")
        if name.startswith("vm") and template.get("snapshotMoveData") is not True:
            failures.append(f"Velero schedule {name} must copy the snapshot out of the cluster")

    ranges = []
    for pool in of("CiliumLoadBalancerIPPool"):
        for block in pool["spec"]["blocks"]:
            start, stop = (ipaddress.ip_address(block[side]) for side in ("start", "stop"))
            for other, low, high in ranges:
                if start <= high and low <= stop:
                    failures.append(f"IP pools {pool['metadata']['name']} and {other} overlap")
            ranges.append((pool["metadata"]["name"], start, stop))

    return failures


def main():
    if len(sys.argv) != 2:
        print("usage: validate-gitops-policy.py <rendered-yaml>", file=sys.stderr)
        return 2
    loader = getattr(yaml, "CSafeLoader", yaml.SafeLoader)
    failures = check([d for d in yaml.load_all(Path(sys.argv[1]).read_text(), loader) if d])
    for failure in failures:
        print(f"[FAIL] {failure}", file=sys.stderr)
    if not failures:
        print("[PASS] GitOps policy checks passed")
    return bool(failures)


if __name__ == "__main__":
    sys.exit(main())
