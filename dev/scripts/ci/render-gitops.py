#!/usr/bin/env python3
"""Render everything Flux applies into one directory, one file per unit.

Starts at the cluster root and follows every Flux Kustomization it finds.
With --helm, also templates every HelmRelease with its values.
"""

import argparse
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[3]
CLUSTER = "k8s/clusters/plain-talos"
Loader = getattr(yaml, "CSafeLoader", yaml.SafeLoader)


def run(*command):
    result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True, check=False)
    if result.returncode:
        raise RuntimeError(f"{' '.join(command)}\n{result.stderr.strip()}")
    return result.stdout


def key(document):
    metadata = document["metadata"]
    return document["kind"], metadata.get("namespace"), metadata["name"]


def render_units(out):
    documents, done, queue = [], set(), [("flux-system", CLUSTER)]
    while queue:
        name, path = queue.pop()
        if path in done:
            continue
        done.add(path)
        text = run("kubectl", "kustomize", path)
        (out / f"{name}.yaml").write_text(text)
        rendered = [d for d in yaml.load_all(text, Loader) if d]
        documents += rendered
        queue += [
            (d["metadata"]["name"], d["spec"]["path"].removeprefix("./"))
            for d in rendered
            if d["kind"] == "Kustomization" and d["apiVersion"].startswith("kustomize.toolkit.fluxcd.io/")
        ]
    return documents


def merge(base, extra):
    for name, value in extra.items():
        if isinstance(value, dict) and isinstance(base.get(name), dict):
            merge(base[name], value)
        else:
            base[name] = value
    return base


def release_values(release, sources):
    """Merge valuesFrom ConfigMaps and inline values, as Flux does."""
    values = {}
    for ref in release["spec"].get("valuesFrom", []):
        if ref["kind"] != "ConfigMap":
            continue  # Secrets are not in Git; the chart defaults stand in for them.
        config = sources["ConfigMap", release["metadata"]["namespace"], ref["name"]]
        merge(values, yaml.load(config["data"][ref.get("valuesKey", "values.yaml")], Loader) or {})
    return merge(values, release["spec"].get("values", {}))


def template_release(release, sources, out, kube_version):
    spec, metadata = release["spec"], release["metadata"]
    chart = spec["chart"]["spec"]
    ref = chart["sourceRef"]
    source = sources[ref["kind"], ref.get("namespace", metadata["namespace"]), ref["name"]]
    url = source["spec"]["url"].rstrip("/")
    location = [f"{url}/{chart['chart']}"] if url.startswith("oci://") else [chart["chart"], "--repo", url]
    with tempfile.NamedTemporaryFile("w", suffix=".yaml") as values:
        yaml.safe_dump(release_values(release, sources), values)
        values.flush()
        text = run(
            "helm", "template", spec.get("releaseName", metadata["name"]), *location,
            "--version", str(chart["version"]), "--namespace", spec.get("targetNamespace", metadata["namespace"]),
            "--kube-version", kube_version, "--values", values.name,
        )
    (out / f"helm-{metadata['namespace']}-{metadata['name']}.yaml").write_text(text)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--helm", action="store_true")
    parser.add_argument("--kube-version", default="1.34.0")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    documents = render_units(args.out)
    releases = [d for d in documents if d["kind"] == "HelmRelease"]
    print(f"[PASS] rendered {len(list(args.out.glob('*.yaml')))} Flux units, {len(documents)} objects")
    if not args.helm:
        return 0

    sources = {key(d): d for d in documents if d["kind"] in ("HelmRepository", "ConfigMap")}
    failures = []
    with ThreadPoolExecutor(4) as pool:
        jobs = {key(r): pool.submit(template_release, r, sources, args.out, args.kube_version) for r in releases}
    for name, job in jobs.items():
        if job.exception():
            failures.append(name)
            print(f"[FAIL] {name[1]}/{name[2]}: {job.exception()}", file=sys.stderr)
    print(f"[{'FAIL' if failures else 'PASS'}] templated {len(jobs) - len(failures)}/{len(jobs)} Helm releases")
    return bool(failures)


if __name__ == "__main__":
    sys.exit(main())
