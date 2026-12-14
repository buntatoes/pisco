# Thread Priorities

Pisco / Shochu maps Windows thread priority levels to Unix `setpriority(2)` niceness. Most default Unix setups disallow raising thread priority (negative nice values) without a resource-limit entry.

## FreeBSD Hosts

Adjust the `priority` capability in `/etc/login.conf` for the target login class (then rebuild the database with `cap_mkdb /etc/login.conf` and re-login).

## Linux Hosts

Add a minimum nice floor (e.g. `-15`, range `[-20, 0]`) in `/etc/security/limits.conf` or `/etc/security/limits.d/99-pisco-nice.conf`:

```text
*   hard  nice    -15
```

Lower values grant high-priority game threads more CPU time at the expense of other processes.
