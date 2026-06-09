#!/usr/bin/env python3
import argparse
import stat
import subprocess
import sys
from pathlib import Path


ROOT_DIR = Path(__file__).resolve().parents[3]
VAULT_INIT = ROOT_DIR / ".local/vault-init.json"
VAULT_SNAPSHOT_DIR = ROOT_DIR / ".local/vault-snapshots"
SENSITIVE_PATHS = (
    ".local/vault-init.json",
    ".local/vault-snapshots",
)


def run_git(*args):
    return subprocess.run(
        ["git", *args],
        cwd=ROOT_DIR,
        check=False,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )


def file_mode(path):
    return stat.S_IMODE(path.stat().st_mode)


def pass_(message):
    print(f"[PASS] {message}")


def fail(message, failures):
    print(f"[FAIL] {message}", file=sys.stderr)
    failures.append(message)


def check_git_state(failures):
    tracked = run_git("ls-files", "--", ".local", "kubeconfig", "talosconfig", "secrets.yaml", "secrets.encrypted.yaml")
    if tracked.returncode != 0:
        fail(f"git ls-files failed: {tracked.stderr.strip()}", failures)
    elif tracked.stdout.strip():
        fail(f"sensitive local files are tracked by Git: {tracked.stdout.strip()}", failures)
    else:
        pass_("no sensitive local files are tracked by Git")

    for path in SENSITIVE_PATHS:
        ignored = run_git("check-ignore", "-q", path)
        if ignored.returncode == 0:
            pass_(f"{path} is ignored by Git")
        else:
            fail(f"{path} is not ignored by Git", failures)


def check_local_material(failures):
    if not VAULT_INIT.exists():
        fail(".local/vault-init.json is missing", failures)
    else:
        mode = file_mode(VAULT_INIT)
        if mode == 0o600:
            pass_(".local/vault-init.json exists with mode 0600")
        else:
            fail(f".local/vault-init.json mode is {mode:04o}, expected 0600", failures)

    if not VAULT_SNAPSHOT_DIR.exists():
        fail(".local/vault-snapshots is missing", failures)
    else:
        mode = file_mode(VAULT_SNAPSHOT_DIR)
        if mode & 0o077 == 0:
            pass_(f".local/vault-snapshots directory mode is {mode:04o}")
        else:
            fail(f".local/vault-snapshots directory mode is {mode:04o}, expected no group/other access", failures)

        snapshots = sorted(VAULT_SNAPSHOT_DIR.glob("*.snap"))
        if snapshots:
            pass_(f"{len(snapshots)} Vault Raft snapshot artifact(s) exist")
        else:
            fail("no Vault Raft snapshot artifacts found", failures)

        for snapshot in snapshots:
            mode = file_mode(snapshot)
            relative = snapshot.relative_to(ROOT_DIR)
            if mode == 0o600:
                pass_(f"{relative} mode is 0600")
            else:
                fail(f"{relative} mode is {mode:04o}, expected 0600", failures)


def main():
    parser = argparse.ArgumentParser(description="Validate Vault recovery material handling.")
    parser.add_argument(
        "--ci",
        action="store_true",
        help="Only validate repository rules that do not require local secret material.",
    )
    args = parser.parse_args()

    failures = []
    check_git_state(failures)

    if not args.ci:
        check_local_material(failures)

    if failures:
        print("\n== failures ==", file=sys.stderr)
        for failure in failures:
            print(f"[FAIL] {failure}", file=sys.stderr)
        return 1

    print("\n[PASS] Vault recovery material checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
