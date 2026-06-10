#!/usr/bin/env python3
import json
import sys
import time
import tomllib
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


ACCOUNT_ID = "cbe99eea7a3062601170e6b35dcb630d"
HOME_LAB_TUNNEL_ID = "f6e5f285-9614-4bcc-afc6-36d8b65b1145"
ZONE_NAME = "kanadome.com"
BASE_URL = "https://api.cloudflare.com/client/v4"

EXPECTED_INGRESS = {
    "kite.home-lab.kanadome.com": "http://kite.kite-system.svc.cluster.local:8080",
    "kite.kanadome.com": "http://kite.kite-system.svc.cluster.local:8080",
    "hubble.kanadome.com": "http://hubble-ui.kube-system.svc.cluster.local:80",
    "ceph.kanadome.com": "http://rook-ceph-mgr-dashboard.rook-ceph.svc.cluster.local:7000",
    "kubevirt-manager.kanadome.com": "http://kubevirt-manager.kubevirt-manager.svc.cluster.local:8080",
    "*.knative.kanadome.com": "http://kourier.kourier-system.svc.cluster.local:80",
    "flux.kanadome.com": "http://flux-operator.flux-system.svc.cluster.local:9080",
    "prometheus.kanadome.com": "http://kube-prometheus-stack-prometheus.monitoring.svc.cluster.local:9090",
    "grafana.kanadome.com": "http://kube-prometheus-stack-grafana.monitoring.svc.cluster.local:80",
    "crossview.kanadome.com": "http://crossview-service.crossview.svc.cluster.local:80",
    "vcluster.kanadome.com": "http://loft.vcluster-platform.svc.cluster.local:80",
}

FORBIDDEN_SERVICE_PATTERNS = (
    "traefik",
    "cozy.local",
    "svc.cozy.local",
)


def wrangler_oauth_token():
    path = Path.home() / ".config/.wrangler/config/default.toml"
    if not path.exists():
        raise RuntimeError(f"Wrangler OAuth config not found: {path}")
    data = tomllib.loads(path.read_text())
    token = data.get("oauth_token")
    if not token:
        raise RuntimeError("Wrangler OAuth token is missing")
    return token


def cf_get(token, path):
    request = urllib.request.Request(
        f"{BASE_URL}{path}",
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        },
    )
    for attempt in range(1, 4):
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                payload = json.loads(response.read())
            break
        except urllib.error.HTTPError as error:
            body = error.read().decode("utf-8", "replace")
            return None, f"HTTP {error.code}: {body[:200]}"
        except urllib.error.URLError as error:
            if attempt == 3:
                return None, f"URL error after {attempt} attempts: {error.reason}"
            time.sleep(2 * attempt)

    if not payload.get("success"):
        return None, json.dumps(payload.get("errors"), ensure_ascii=False)
    return payload.get("result"), None


def tunnel_summary(tunnel):
    return {
        "id": tunnel.get("id"),
        "name": tunnel.get("name"),
        "status": tunnel.get("status"),
        "created_at": tunnel.get("created_at"),
        "tun_type": tunnel.get("tun_type"),
    }


def main():
    token = wrangler_oauth_token()
    failures = []

    tunnels, error = cf_get(token, f"/accounts/{ACCOUNT_ID}/cfd_tunnel")
    if error:
        print(f"[WARN] unable to list tunnels: {error}")
        tunnels = []

    print("== tunnels ==")
    for tunnel in tunnels:
        print(json.dumps(tunnel_summary(tunnel), ensure_ascii=False))

    config, error = cf_get(token, f"/accounts/{ACCOUNT_ID}/cfd_tunnel/{HOME_LAB_TUNNEL_ID}/configurations")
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

    fallback_rules = [rule for rule in ingress if "hostname" not in rule]
    if fallback_rules != [{"service": "http_status:404"}]:
        failures.append(f"Home-lab fallback is not exactly http_status:404: {fallback_rules}")

    for rule in ingress:
        service = rule.get("service", "")
        if any(pattern in service for pattern in FORBIDDEN_SERVICE_PATTERNS):
            failures.append(f"forbidden tunnel origin service in Home-lab config: {service}")

    print("== Access apps ==")
    apps, error = cf_get(token, f"/accounts/{ACCOUNT_ID}/access/apps")
    if error:
        print(f"[WARN] unable to list Access apps: {error}")
    else:
        for app in apps:
            print(json.dumps({key: app.get(key) for key in ("name", "domain", "type", "updated_at")}, ensure_ascii=False))

    print("== DNS records ==")
    zones, error = cf_get(token, f"/zones?name={urllib.parse.quote(ZONE_NAME)}")
    if error or not zones:
        print(f"[WARN] unable to find zone {ZONE_NAME}: {error}")
    else:
        zone_id = zones[0]["id"]
        records, error = cf_get(token, f"/zones/{zone_id}/dns_records?per_page=200")
        if error:
            print(f"[WARN] unable to list DNS records: {error}")
        else:
            expected_names = set(EXPECTED_INGRESS)
            for record in records:
                if record.get("name") in expected_names:
                    print(json.dumps({key: record.get(key) for key in ("type", "name", "content", "proxied")}, ensure_ascii=False))

    if failures:
        print("== failures ==", file=sys.stderr)
        for failure in failures:
            print(f"[FAIL] {failure}", file=sys.stderr)
        return 1

    print("[PASS] Home-lab tunnel inventory matches expected ingress and fallback")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
