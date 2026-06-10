#!/usr/bin/env python3
import sys
from pathlib import Path

import yaml


CRITICAL_HELMRELEASES = {
    ("kube-system", "cilium"),
    ("rook-ceph", "rook-ceph"),
    ("rook-ceph", "rook-ceph-cluster"),
    ("vault", "vault"),
    ("velero", "velero"),
}

CRITICAL_KUSTOMIZATIONS = {
    ("flux-system", "cdi-operator"),
    ("flux-system", "cdi-instance"),
    ("flux-system", "kubevirt-operator"),
    ("flux-system", "kubevirt-instance"),
    ("flux-system", "kubevirt-manager"),
    ("flux-system", "compute-vm-catalog"),
    ("flux-system", "crossplane-packages"),
    ("flux-system", "computeinstance-service"),
    ("flux-system", "computeinstance-backup"),
    ("flux-system", "vm-workloads"),
    ("flux-system", "knative-serving-crds"),
    ("flux-system", "knative-serving-core"),
    ("flux-system", "knative-kourier"),
}

EXPECTED_VELERO_SCHEDULES = {
    "cluster-resources-daily": ("168h", False),
    "app-data-daily": ("168h", True),
    "cluster-resources-weekly": ("672h", False),
    "app-data-weekly": ("672h", True),
    "cluster-resources-monthly": ("2160h", False),
    "app-data-monthly": ("2160h", True),
}


def documents(path):
    with Path(path).open() as stream:
        for document in yaml.safe_load_all(stream):
            if document:
                yield document


def metadata_key(document):
    metadata = document.get("metadata", {})
    return metadata.get("namespace", "default"), metadata.get("name")


def nested_get(value, path):
    current = value
    for part in path:
        if not isinstance(current, dict) or part not in current:
            return None
        current = current[part]
    return current


def main():
    if len(sys.argv) != 2:
        print("usage: validate-gitops-policy.py <rendered-yaml>", file=sys.stderr)
        return 2

    rendered = list(documents(sys.argv[1]))
    externalsecret_targets = set()
    failures = []

    for document in rendered:
        if document.get("kind") != "ExternalSecret":
            continue
        namespace, name = metadata_key(document)
        target_name = nested_get(document, ["spec", "target", "name"]) or name
        externalsecret_targets.add((namespace, target_name))

    for document in rendered:
        namespace, name = metadata_key(document)
        spec = document.get("spec", {})

        if document.get("kind") == "Kustomization":
            if (namespace, name) in CRITICAL_KUSTOMIZATIONS and spec.get("suspend") is not False:
                failures.append(f"critical Kustomization {namespace}/{name} must declare spec.suspend: false")
            continue

        if document.get("kind") != "HelmRelease":
            continue

        values = spec.get("values", {})

        if (namespace, name) in CRITICAL_HELMRELEASES and spec.get("suspend") is not False:
            failures.append(f"critical HelmRelease {namespace}/{name} must declare spec.suspend: false")

        existing_secret = nested_get(values, ["credentials", "existingSecret"])
        if existing_secret and (namespace, existing_secret) not in externalsecret_targets:
            failures.append(
                f"HelmRelease {namespace}/{name} uses credentials.existingSecret={existing_secret} "
                "without a matching ExternalSecret target"
            )

        grafana_admin_secret = nested_get(values, ["grafana", "admin", "existingSecret"])
        if grafana_admin_secret and (namespace, grafana_admin_secret) not in externalsecret_targets:
            failures.append(
                f"HelmRelease {namespace}/{name} uses grafana.admin.existingSecret={grafana_admin_secret} "
                "without a matching ExternalSecret target"
            )

        if (namespace, name) == ("velero", "velero"):
            schedules = values.get("schedules", {})
            for schedule_name, (expected_ttl, expected_fs_backup) in EXPECTED_VELERO_SCHEDULES.items():
                template = nested_get(schedules, [schedule_name, "template"])
                if not isinstance(template, dict):
                    failures.append(f"Velero schedule {schedule_name} is missing")
                    continue
                if template.get("ttl") != expected_ttl:
                    failures.append(
                        f"Velero schedule {schedule_name} ttl={template.get('ttl')} expected {expected_ttl}"
                    )
                if template.get("defaultVolumesToFsBackup") is not expected_fs_backup:
                    failures.append(
                        f"Velero schedule {schedule_name} defaultVolumesToFsBackup="
                        f"{template.get('defaultVolumesToFsBackup')} expected {expected_fs_backup}"
                    )

    if failures:
        for failure in failures:
            print(f"[FAIL] {failure}", file=sys.stderr)
        return 1

    print("[PASS] GitOps policy checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
