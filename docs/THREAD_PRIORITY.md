# Thread Priorities

Pisco / Shochu maps Windows thread priority levels to Linux `setpriority(2)` niceness. Most default Linux setups disallow raising thread priority without a limits entry.

Add a minimum nice floor (e.g. `-15`, range `[-20, 0]`) in `/etc/security/limits.conf` or `/etc/security/limits.d/99-pisco-nice.conf`:

```text
*   hard  nice    -15
```

Lower values grant high-priority game threads more CPU time at the expense of other processes.
