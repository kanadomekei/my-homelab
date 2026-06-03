# Cloudflared Secrets

Store only SOPS-encrypted Cloudflare Tunnel token Secrets here.

Expected Secret:

```text
namespace: cloudflared
name: cloudflared-tunnel-token
key: TUNNEL_TOKEN
```

Do not commit the raw tunnel token.

