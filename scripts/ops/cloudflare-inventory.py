#!/usr/bin/env python3
"""Check the Cloudflare Tunnel, Access, and DNS inventory through the `cf` CLI.

Authentication comes from `cf auth login` or `CLOUDFLARE_API_TOKEN`; this
script never reads or handles credentials itself.
"""
import json
import os
import subprocess
import sys
import time


ACCOUNT_ID = "cbe99eea7a3062601170e6b35dcb630d"
HOME_LAB_TUNNEL_ID = "f6e5f285-9614-4bcc-afc6-36d8b65b1145"
ZONE_NAME = "kanadome.com"

EXPECTED_INGRESS = {
    "kite.kanadome.com": "http://kite.kite-system.svc.cluster.local:8080",
    "hubble.kanadome.com": "http://hubble-ui.kube-system.svc.cluster.local:80",
    "ceph.kanadome.com": "http://rook-ceph-mgr-dashboard.rook-ceph.svc.cluster.local:7000",
    "kubevirt-manager.kanadome.com": "http://kubevirt-manager.kubevirt-manager.svc.cluster.local:8080",
    "flux.kanadome.com": "http://flux-operator.flux-system.svc.cluster.local:9080",
    "prometheus.kanadome.com": "http://kube-prometheus-stack-prometheus.monitoring.svc.cluster.local:9090",
    "grafana.kanadome.com": "http://kube-prometheus-stack-grafana.monitoring.svc.cluster.local:80",
}

FORBIDDEN_SERVICE_PATTERNS = (
    "traefik",
    "cozy.local",
    "svc.cozy.local",
)


def cf_json(*args):
    """Run a read-only `cf` command and return (result, error).

    `cf` prints only the API result as JSON on stdout and errors on stderr,
    and exits non-zero on failure.
    """
    env = {**os.environ}
    env.setdefault("CLOUDFLARE_ACCOUNT_ID", ACCOUNT_ID)
    for attempt in range(1, 4):
        try:
            completed = subprocess.run(
                ["cf", *args],
                capture_output=True,
                text=True,
                timeout=60,
                env=env,
            )
        except FileNotFoundError:
            return None, "cf CLI not found; run inside `nix develop`"
        except subprocess.TimeoutExpired:
            if attempt == 3:
                return None, f"cf {' '.join(args)} timed out after {attempt} attempts"
            time.sleep(2 * attempt)
            continue
        if completed.returncode == 0:
            break
        if attempt == 3:
            return None, completed.stderr.strip()[:300]
        time.sleep(2 * attempt)

    try:
        return json.loads(completed.stdout or "null"), None
    except json.JSONDecodeError as error:
        return None, f"unexpected cf output: {error}"


def tunnel_summary(tunnel):
    return {
        "id": tunnel.get("id"),
        "name": tunnel.get("name"),
        "status": tunnel.get("status"),
        "created_at": tunnel.get("created_at"),
        "tun_type": tunnel.get("tun_type"),
    }


def main():
    failures = []

    tunnels, error = cf_json("tunnels", "list", "--tun-types", "cfd_tunnel", "--is-deleted=false")
    if error:
        print(f"[WARN] unable to list tunnels: {error}")
        tunnels = []

    print("== tunnels ==")
    for tunnel in tunnels:
        print(json.dumps(tunnel_summary(tunnel), ensure_ascii=False))

    config, error = cf_json("tunnels", "config", "get", HOME_LAB_TUNNEL_ID)
    print("== Home-lab ingress ==")
    ingress = []
    if error:
        failures.append(f"unable to read Home-lab tunnel config: {error}")
    else:
        ingress = config.get("config", {}).get("ingress", [])
        for rule in ingress:
            print(json.dumps({"hostname": rule.get("hostname"), "service": rule.get("service")}, ensure_ascii=False))

    observed = {rule.get("hostname"): rule.get("service") for rule in ingress if rule.get("hostname")}
    for hostname, expected_service in EXPECTED_INGRESS.items():
        if observed.get(hostname) != expected_service:
            failures.append(f"Home-lab ingress mismatch for {hostname}: {observed.get(hostname)} != {expected_service}")
    for hostname in sorted(set(observed) - set(EXPECTED_INGRESS)):
        failures.append(f"unexpected Home-lab ingress: {hostname} -> {observed[hostname]}")

    fallback_rules = [rule for rule in ingress if "hostname" not in rule]
    if fallback_rules != [{"service": "http_status:404"}]:
        failures.append(f"Home-lab fallback is not exactly http_status:404: {fallback_rules}")

    for rule in ingress:
        service = rule.get("service", "")
        if any(pattern in service for pattern in FORBIDDEN_SERVICE_PATTERNS):
            failures.append(f"forbidden tunnel origin service in Home-lab config: {service}")

    print("== Access apps ==")
    apps, error = cf_json("zero-trust", "access", "applications", "list", "--per-page", "100")
    if error:
        failures.append(f"unable to list Access apps: {error}")
    else:
        protected = set()
        for app in apps:
            print(json.dumps({key: app.get(key) for key in ("name", "domain", "type", "updated_at")}, ensure_ascii=False))
            if any(policy.get("decision") == "bypass" for policy in app.get("policies") or []):
                failures.append(f"Access app {app.get('name')} lets everyone in")
            else:
                protected.update([app.get("domain"), *(app.get("self_hosted_domains") or [])])
        for hostname in sorted(set(observed) - protected):
            failures.append(f"{hostname} has no Access application")

    print("== DNS records ==")
    records, error = cf_json("dns", "records", "list", "--zone", ZONE_NAME, "--per-page", "200")
    if error:
        print(f"[WARN] unable to list DNS records for {ZONE_NAME}: {error}")
    else:
        expected_names = set(EXPECTED_INGRESS)
        for record in records or []:
            if record.get("name") in expected_names:
                print(json.dumps({key: record.get(key) for key in ("type", "name", "content", "proxied")}, ensure_ascii=False))

    if failures:
        print("== failures ==", file=sys.stderr)
        for failure in failures:
            print(f"[FAIL] {failure}", file=sys.stderr)
        return 1

    print("[PASS] Home-lab tunnel inventory matches the expected routes, and each one needs a login")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
