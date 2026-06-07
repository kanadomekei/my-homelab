#!/usr/bin/env python3
import argparse
import json
import socket
import subprocess
import sys
import time
import urllib.parse
import urllib.request


PROMETHEUS_SERVICE = "svc/kube-prometheus-stack-prometheus"
PROMETHEUS_NAMESPACE = "monitoring"
LOCAL_PORT = 19090

EXPECTED_ALERTS = {
    "FluxControllerReconcileErrors",
    "FluxControllerReconcilePanics",
    "VeleroBackupFailed",
    "VeleroBackupPartiallyFailed",
    "VeleroRestorePartiallyFailed",
    "VaultSealed",
    "VaultMetricsMissing",
    "CephHealthNotOk",
    "CephOsdDown",
    "CephOsdOut",
    "CephClusterNearFull",
}

EXPECTED_QUERIES = {
    "flux controller metrics": 'count(controller_runtime_reconcile_total{namespace="flux-system"})',
    "velero target": 'count(up{job="velero"} == 1)',
    "vault target": 'count(up{job="vault"} == 1)',
    "rook ceph mgr target": 'count(up{job="rook-ceph-mgr"} == 1)',
}


def pass_(message):
    print(f"[PASS] {message}")


def fail(message, failures):
    print(f"[FAIL] {message}", file=sys.stderr)
    failures.append(message)


def warn(message):
    print(f"[WARN] {message}", file=sys.stderr)


def wait_for_port(port, timeout=15):
    deadline = time.time() + timeout
    while time.time() < deadline:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
            sock.settimeout(1)
            if sock.connect_ex(("127.0.0.1", port)) == 0:
                return True
        time.sleep(0.2)
    return False


def start_port_forward():
    command = [
        "kubectl",
        "-n",
        PROMETHEUS_NAMESPACE,
        "port-forward",
        PROMETHEUS_SERVICE,
        f"{LOCAL_PORT}:9090",
    ]
    return subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def prometheus_get(path, params=None):
    query = ""
    if params:
        query = "?" + urllib.parse.urlencode(params)
    with urllib.request.urlopen(f"http://127.0.0.1:{LOCAL_PORT}{path}{query}", timeout=10) as response:
        payload = json.loads(response.read())
    if payload.get("status") != "success":
        raise RuntimeError(json.dumps(payload, ensure_ascii=False))
    return payload["data"]


def query_scalar(query):
    data = prometheus_get("/api/v1/query", {"query": query})
    result = data.get("result", [])
    if not result:
        return 0.0
    return float(result[0]["value"][1])


def check_alert_rules(failures):
    data = prometheus_get("/api/v1/rules")
    observed = set()
    for group in data.get("groups", []):
        for rule in group.get("rules", []):
            if rule.get("type") == "alerting":
                observed.add(rule.get("name"))

    missing = sorted(EXPECTED_ALERTS - observed)
    if missing:
        fail(f"missing expected alert rules: {', '.join(missing)}", failures)
    else:
        pass_("expected home-lab alert rules are loaded")


def check_queries(failures):
    for label, query in EXPECTED_QUERIES.items():
        value = query_scalar(query)
        if value > 0:
            pass_(f"{label} query returned {value:g}")
        else:
            fail(f"{label} query returned {value:g}: {query}", failures)


def check_active_alert_api(failures, fail_on_firing_alerts):
    data = prometheus_get("/api/v1/alerts")
    alerts = data.get("alerts", [])
    severe = [
        alert
        for alert in alerts
        if alert.get("state") == "firing"
        and alert.get("labels", {}).get("severity") in {"warning", "critical"}
        and alert.get("labels", {}).get("alertname") != "Watchdog"
    ]
    if severe:
        names = sorted({alert.get("labels", {}).get("alertname", "<unknown>") for alert in severe})
        message = f"warning/critical alerts are firing: {', '.join(names)}"
        if fail_on_firing_alerts:
            fail(message, failures)
        else:
            warn(message)
    else:
        pass_("no warning/critical alerts are firing")


def main():
    parser = argparse.ArgumentParser(description="Validate Prometheus alerting and scrape health.")
    parser.add_argument("--skip-firing-alerts", action="store_true", help="Do not inspect currently firing alerts.")
    parser.add_argument(
        "--fail-on-firing-alerts",
        action="store_true",
        help="Fail when warning or critical alerts are currently firing.",
    )
    args = parser.parse_args()

    failures = []
    process = start_port_forward()
    try:
        if not wait_for_port(LOCAL_PORT):
            stderr = process.stderr.read() if process.stderr else ""
            fail(f"Prometheus port-forward did not become ready: {stderr.strip()}", failures)
        else:
            check_alert_rules(failures)
            check_queries(failures)
            if not args.skip_firing_alerts:
                check_active_alert_api(failures, args.fail_on_firing_alerts)
    finally:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()

    if failures:
        print("\n== failures ==", file=sys.stderr)
        for failure in failures:
            print(f"[FAIL] {failure}", file=sys.stderr)
        return 1

    print("\n[PASS] monitoring checks passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
