# Cilium L2 VM LAN Exposure

This directory contains the production Cilium LB IPAM pool and L2 announcement
policy for KubeVirt VM LAN access.

The reserved VM LAN range is `192.168.11.240-192.168.11.249`.

Router DHCP must exclude this range. The repository can reserve the range for
Cilium, but it cannot enforce the router's DHCP scope. Before assigning a new
VM address, confirm the address is outside DHCP and does not respond on the LAN.

Services must opt in with both labels:

```yaml
exposure.kanadome.com/l2: "true"
exposure.kanadome.com/lb-pool: vm-lan
```

Do not create another `CiliumLoadBalancerIPPool` that overlaps this range. The
disposable canary helper creates its own pool, so it must use an address
outside this range unless the helper is changed to reuse `vm-lan`.
