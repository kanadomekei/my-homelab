# Cloudflared

This directory runs the Cloudflare Tunnel connector for public ingress.

Create a new remotely managed tunnel in Cloudflare Zero Trust:

```text
name: home-cloud-public
public hostname: public-smoke.kanadome.com
service: http://traefik.traefik.svc.cluster.local
```

Required Secret:

```text
namespace: cloudflared
name: cloudflared-tunnel-token
key: TUNNEL_TOKEN
```

The encrypted Secret is managed from `../../secrets/cloudflared`.
