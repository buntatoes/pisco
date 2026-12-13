# ICMP ECHO (Ping)

Pisco / Shochu supports ICMP ECHO via RAW sockets (requires privileges) or unprivileged DGRAM ICMP sockets.

Enable DGRAM ICMP sockets until reboot:

```bash
sudo sysctl -w net.ipv4.ping_group_range="0 4294967295"
```

To persist across reboots, add `net.ipv4.ping_group_range="0 4294967295"` to `/etc/sysctl.d/99-ping.conf` (or replace with a narrower `<low> <high>` GID range).
