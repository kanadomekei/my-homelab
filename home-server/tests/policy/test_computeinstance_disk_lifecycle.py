from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
COMPUTEINSTANCE = (
    ROOT / "home-server/gitops/platform/services/compute/computeinstance"
)
EXAMPLES = ROOT / "home-server/examples/computeinstance"


def load_document(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def compute_disk_lifecycle(spec):
    storage = spec.get("storage", {})
    existing_root_pvc = storage.get("existingRootPVC")
    deletion_policy = storage.get("deletionPolicy", "Delete")

    if existing_root_pvc:
        deletion_policy = "Retain"

    return {
        "diskDeletionPolicy": deletion_policy,
        "rootDiskSource": "ExistingPVC" if existing_root_pvc else "Generated",
        "rootDiskManaged": not bool(existing_root_pvc),
        "rootDiskRetainedOnDelete": deletion_policy == "Retain",
    }


def test_computeinstance_xrd_exposes_disk_lifecycle_status_fields():
    xrd = load_document(COMPUTEINSTANCE / "xrd.yaml")
    printer_columns = {
        column["name"]: column["jsonPath"]
        for column in xrd["spec"]["versions"][0]["additionalPrinterColumns"]
    }
    status_properties = (
        xrd["spec"]["versions"][0]["schema"]["openAPIV3Schema"]["properties"][
            "status"
        ]["properties"]
    )

    assert printer_columns["DiskSrc"] == ".status.rootDiskSource"
    assert printer_columns["KeepDisk"] == ".status.rootDiskRetainedOnDelete"
    assert status_properties["rootDiskSource"]["enum"] == [
        "Generated",
        "ExistingPVC",
    ]
    assert status_properties["rootDiskManaged"]["type"] == "boolean"
    assert status_properties["rootDiskRetainedOnDelete"]["type"] == "boolean"


def test_computeinstance_composition_derives_disk_lifecycle_status():
    composition = load_document(COMPUTEINSTANCE / "composition.yaml")
    template = composition["spec"]["pipeline"][0]["input"]["inline"]["template"]

    expected_snippets = [
        '{{- $rootDiskSource := "Generated" -}}',
        '{{- if ne $existingRootPVC "" -}}{{- $rootDiskSource = "ExistingPVC" -}}{{- end -}}',
        '{{- $rootDiskManaged := eq $existingRootPVC "" -}}',
        '{{- $rootDiskRetainedOnDelete := eq $effectiveDeletionPolicy "Retain" -}}',
        'rootDiskSource: {{ $rootDiskSource | quote }}',
        "rootDiskManaged: {{ $rootDiskManaged }}",
        "rootDiskRetainedOnDelete: {{ $rootDiskRetainedOnDelete }}",
    ]

    for snippet in expected_snippets:
        assert snippet in template

    assert template.count("rootDiskSource: {{ $rootDiskSource | quote }}") == 2
    assert template.count("rootDiskManaged: {{ $rootDiskManaged }}") == 2
    assert (
        template.count(
            "rootDiskRetainedOnDelete: {{ $rootDiskRetainedOnDelete }}"
        )
        == 2
    )


def test_computeinstance_examples_cover_disk_lifecycle_cases():
    cases = {
        "debian-12.example.yaml": {
            "diskDeletionPolicy": "Delete",
            "rootDiskSource": "Generated",
            "rootDiskManaged": True,
            "rootDiskRetainedOnDelete": False,
        },
        "debian-12-retain.example.yaml": {
            "diskDeletionPolicy": "Retain",
            "rootDiskSource": "Generated",
            "rootDiskManaged": True,
            "rootDiskRetainedOnDelete": True,
        },
        "debian-12-existing-root-pvc.example.yaml": {
            "diskDeletionPolicy": "Retain",
            "rootDiskSource": "ExistingPVC",
            "rootDiskManaged": False,
            "rootDiskRetainedOnDelete": True,
        },
    }

    for filename, expected in cases.items():
        example = load_document(EXAMPLES / filename)
        assert compute_disk_lifecycle(example["spec"]) == expected
