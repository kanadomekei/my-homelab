"""Prove that the policy check catches the mistakes it exists for."""

import importlib.util
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/ci/validate-gitops-policy.py"
spec = importlib.util.spec_from_file_location("policy", SCRIPT)
policy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(policy)


def document(kind, name="x", namespace="x", api="v1", **fields):
    return {"apiVersion": api, "kind": kind, "metadata": {"name": name, "namespace": namespace}, **fields}


def pool(name, start, stop):
    return document("CiliumLoadBalancerIPPool", name, spec={"blocks": [{"start": start, "stop": stop}]})


FLUX = "kustomize.toolkit.fluxcd.io/v1"


@pytest.mark.parametrize(
    ("documents", "message"),
    [
        ([document("Kustomization", api=FLUX, spec={})], "must set suspend: false"),
        ([document("Kustomization", api=FLUX, spec={"dependsOn": [{"name": "gone"}]})], "depends on missing unit gone"),
        ([document("Namespace", "vault")], "Namespace vault must set prune: disabled"),
        ([], "HelmRelease vault/vault is missing"),
        ([document("HelmRelease", spec={"values": {"a": {"existingSecret": "s"}}})], "no ExternalSecret creates"),
        ([document("Secret", stringData={"a": "b"})], "has its value in Git"),
        ([document("Backup", api="velero.io/v1")], "is a run result"),
        ([document("Deployment", spec={"containers": [{"image": "busybox"}]})], "floating image: busybox"),
        ([document("Deployment", spec={"containers": [{"image": "r:5000/a:latest"}]})], "floating image"),
        (
            [document("HelmRelease", "velero", "velero", spec={"values": {"schedules": {"vm-weekly": {"template": {}}}}})],
            "must copy the snapshot out",
        ),
        ([pool("a", "10.0.0.1", "10.0.0.9"), pool("b", "10.0.0.9", "10.0.0.12")], "overlap"),
    ],
)
def test_mistake_is_reported(documents, message):
    assert any(message in failure for failure in policy.check(documents))
