from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[2]
PATCH = ROOT / "dev/bootstrap/plain-talos/patches/kubelet-serving-certificates.yaml"
APPROVER = (
    ROOT
    / "k8s/infrastructure/security/kubelet-serving-cert-approver/resources.yaml"
)


def load_documents(path: Path):
    with path.open() as stream:
        return list(yaml.safe_load_all(stream))


def find_document(documents, kind: str, name: str):
    return next(
        document
        for document in documents
        if document["kind"] == kind and document["metadata"]["name"] == name
    )


def test_every_talos_node_requests_a_trusted_kubelet_serving_certificate():
    patch = load_documents(PATCH)[0]

    assert patch["machine"]["kubelet"]["extraArgs"] == {
        "rotate-server-certificates": True,
    }


def test_approver_is_included_and_restricted_to_kubelet_serving_signer():
    infrastructure = load_documents(
        ROOT / "k8s/infrastructure/kustomization.yaml"
    )[0]
    documents = load_documents(APPROVER)
    cluster_role = find_document(
        documents, "ClusterRole", "certificates:kubelet-serving-cert-approver"
    )

    assert "security/kubelet-serving-cert-approver" in infrastructure["resources"]
    signer_rule = next(rule for rule in cluster_role["rules"] if "signers" in rule["resources"])
    assert signer_rule["resourceNames"] == ["kubernetes.io/kubelet-serving"]
    assert signer_rule["verbs"] == ["approve"]


def test_approver_is_ha_hardened_and_image_is_immutable():
    deployment = find_document(
        load_documents(APPROVER), "Deployment", "kubelet-serving-cert-approver"
    )
    pod_spec = deployment["spec"]["template"]["spec"]
    container = pod_spec["containers"][0]

    assert deployment["spec"]["replicas"] == 2
    assert "@sha256:" in container["image"]
    assert container["securityContext"]["readOnlyRootFilesystem"] is True
    assert container["securityContext"]["allowPrivilegeEscalation"] is False
    assert container["securityContext"]["capabilities"]["drop"] == ["ALL"]
    assert pod_spec["securityContext"]["seccompProfile"]["type"] == "RuntimeDefault"
