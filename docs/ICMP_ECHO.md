# ICMP ECHO (Ping)

Pisco / Shochu supports ICMP ECHO via RAW sockets (requires elevated privileges) or unprivileged DGRAM ICMP sockets.

## Linux Hosts

Enable DGRAM ICMP sockets until reboot:

```bash
sudo sysctl -w net.ipv4.ping_group_range="0 4294967295"
```

To persist across reboots, add `net.ipv4.ping_group_range="0 4294967295"` to `/etc/sysctl.d/99-ping.conf` (or replace with a narrower `<low> <high>` GID range).

## FreeBSD Hosts

FreeBSD does not use `net.ipv4.ping_group_range`. If an unprivileged Windows or Linuxulator workload requires ICMP ECHO and raw sockets are unavailable, verify whether your FreeBSD kernel configuration or jail/MAC policy permits raw ICMP sockets for the target user.
