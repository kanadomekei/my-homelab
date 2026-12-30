#!/usr/bin/env python3
import argparse
import datetime as dt
import json
import shutil
import subprocess
import sys
from pathlib import Path


ROOT_DIR = Path(__file__).resolve().parents[2]
DEFAULT_LEDGER = ROOT_DIR / "docs/runbooks/restore-drill-evidence.json"


def parse_time(value):
    return dt.datetime.fromisoformat(value.replace("Z", "+00:00"))


def run_jsonpath(kind, namespace, name, path):
    command = [
        "kubectl",
        "-n",
        namespace,
        "get",
        kind,
        name,
        "-o",
        f"jsonpath={path}",
    ]
    result = subprocess.run(command, check=False, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode != 0:
        return None, result.stderr.strip()
    return result.stdout.strip(), None


VELERO_RESOURCES = {
    "backup": "backups.velero.io",
    "restore": "restores.velero.io",
}


def check_velero_resource(kind, name):
    resource = VELERO_RESOURCES[kind]
    phase, error = run_jsonpath(resource, "velero", name, "{.status.phase}")
    if error:
        if "NotFound" in error or "not found" in error:
            return True, f"{kind}/{name} is no longer present; relying on ledger evidence after Velero TTL cleanup"
        return False, f"{kind}/{name} unreadable: {error}"
    if phase != "Completed":
        return False, f"{kind}/{name} phase is {phase or 'empty'}, expected Completed"
    return True, f"{kind}/{name} is Completed"


def main():
    parser = argparse.ArgumentParser(description="Validate recurring restore drill evidence.")
    parser.add_argument("--ledger", type=Path, default=DEFAULT_LEDGER)
    parser.add_argument("--offline", action="store_true", help="Only validate the ledger format. Overdue drills are warnings.")
    args = parser.parse_args()

    data = json.loads(args.ledger.read_text())
    entries = data.get("entries", [])
    now = dt.datetime.now(dt.UTC)
    failures = []

    if not entries:
        failures.append("ledger has no entries")

    kubectl_available = shutil.which("kubectl") is not None

    for entry in entries:
        drill_id = entry.get("id", "<missing-id>")
        name = entry.get("name", drill_id)
        print(f"== {name} ==")

        try:
            last_success = parse_time(entry["last_success_at"])
            cadence = int(entry["cadence_days"])
        except (KeyError, ValueError) as error:
            failures.append(f"{drill_id}: invalid cadence metadata: {error}")
            continue

        due_at = last_success + dt.timedelta(days=cadence)
        if now <= due_at:
            print(f"[PASS] cadence ok; due by {due_at.date().isoformat()}")
        elif args.offline:
            # CI must not block an unrelated or urgent fix because a date passed.
            print(f"[WARN] overdue since {due_at.date().isoformat()}")
        else:
            failures.append(f"{drill_id}: overdue since {due_at.date().isoformat()}")
            print(f"[FAIL] overdue since {due_at.date().isoformat()}")

        artifact = entry.get("local_artifact")
        if artifact:
            artifact_path = ROOT_DIR / artifact
            if args.offline:
                print(f"[WARN] local artifact check skipped in offline mode: {artifact}")
            elif artifact_path.exists():
                print(f"[PASS] local artifact exists: {artifact}")
            else:
                failures.append(f"{drill_id}: local artifact missing: {artifact}")
                print(f"[FAIL] local artifact missing: {artifact}")

        if args.offline:
            continue

        if not kubectl_available:
            failures.append("kubectl is required for live Velero evidence checks")
            continue

        for kind_key in ("backup", "restore"):
            resource_name = entry.get(kind_key)
            if not resource_name:
                continue
            ok, message = check_velero_resource(kind_key, resource_name)
            print(f"[{'PASS' if ok else 'FAIL'}] {message}")
            if not ok:
                failures.append(f"{drill_id}: {message}")

    if failures:
        print("\n== failures ==", file=sys.stderr)
        for failure in failures:
            print(f"[FAIL] {failure}", file=sys.stderr)
        return 1

    print("\n[PASS] restore drill ledger is valid" if args.offline else "\n[PASS] restore drill evidence is current")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
