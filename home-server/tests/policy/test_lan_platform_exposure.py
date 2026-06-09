from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[3]
CILIUM_L2 = ROOT / "home-server/gitops/infrastructure/network/cilium-l2"
CERT_MANAGER = ROOT / "home-server/gitops/infrastructure/security/cert-manager"


def load_yaml(path: Path):
    with path.open() as stream:
        return yaml.safe_load(stream)


def test_platform_lan_pool_is_separate_from_vm_pool():
    platform_pool = load_yaml(CILIUM_L2 / "platform-lan-ip-pool.yaml")
    vm_pool = load_yaml(CILIUM_L2 / "vm-lan-ip-pool.yaml")
    platform_policy = load_yaml(CILIUM_L2 / "platform-lan-l2-policy.yaml")

    assert platform_pool["kind"] == "CiliumLoadBalancerIPPool"
    assert platform_pool["metadata"]["name"] == "platform-lan"
    assert platform_pool["spec"]["blocks"] == [
        {"start": "192.168.11.230", "stop": "192.168.11.239"}
    ]
    assert platform_pool["spec"]["serviceSelector"]["matchLabels"] == {
        "exposure.kanadome.com/l2": "true",
        "exposure.kanadome.com/lb-pool": "platform-lan",
    }

    assert vm_pool["spec"]["blocks"] == [
        {"start": "192.168.11.240", "stop": "192.168.11.249"}
    ]
    assert platform_policy["spec"]["loadBalancerIPs"] is True
    assert platform_policy["spec"]["serviceSelector"]["matchLabels"] == {
        "exposure.kanadome.com/l2": "true",
        "exposure.kanadome.com/lb-pool": "platform-lan",
    }


def test_cloudflare_dns01_clusterissuer_uses_vault_backed_token():
    external_secret = load_yaml(CERT_MANAGER / "cloudflare-dns-externalsecret.yaml")
    issuer = load_yaml(CERT_MANAGER / "clusterissuer-letsencrypt-cloudflare.yaml")

    assert external_secret["spec"]["secretStoreRef"] == {
        "kind": "ClusterSecretStore",
        "name": "vault",
    }
    assert external_secret["spec"]["target"]["name"] == "cloudflare-dns-api-token"
    assert external_secret["spec"]["data"] == [
        {
            "secretKey": "api-token",
            "remoteRef": {
                "key": "cert-manager/cloudflare-dns",
                "property": "api-token",
            },
        }
    ]

    acme = issuer["spec"]["acme"]
    assert issuer["metadata"]["name"] == "letsencrypt-cloudflare-dns01"
    assert acme["server"] == "https://acme-v02.api.letsencrypt.org/directory"
    assert acme["privateKeySecretRef"]["name"] == (
        "letsencrypt-cloudflare-dns01-account-key"
    )
    assert acme["solvers"] == [
        {
            "dns01": {
                "cloudflare": {
                    "apiTokenSecretRef": {
                        "name": "cloudflare-dns-api-token",
                        "key": "api-token",
                    }
                }
            },
            "selector": {"dnsZones": ["kanadome.com"]},
        }
    ]
