# Pisco Linux Runtime (Linux-to-FreeBSD)

**Pisco Linux Runtime** (`pisco 0.1-linux`, registered via `compatibilitytool_linux.vdf`) runs native Linux Steam games (`x86_64` and `i386` ELF binaries and shell launchers) directly through Pisco on the FreeBSD Linuxulator.

## Target Detection & Isolation

When invoked with `run` or `waitforexitandrun`, `h/internal/linux_target.hln` inspects the launch command before initializing a Windows prefix:

- **Windows PE (`MZ` or `.exe`/`.msi`/`.bat`/`.cmd`):** Routes to the Windows compatibility path (`Shochu` + `Bitters` + `Tonic`). On FreeBSD, `sanitize_freebsd_windows_env_map` strips Linux `LD_PRELOAD`, Linux `LD_LIBRARY_PATH` directories, `LIBGL_DRIVERS_PATH`, and `LSU_*` variables so Windows and Linuxulator workloads never mix.
- **Linux ELF (`PT_INTERP` `ld-linux*` / `ld-musl*`):** Routes to the Linux runtime path without creating `pfx/drive_c` or setting `SHOCHUPREFIX` / `SHOCHUDLLPATH`.
- **FreeBSD ELF (`OSABI=9` or `PT_INTERP` `ld-elf*`):** Classified as native FreeBSD ELF and never treated as a Linux target.
- **Shell Launchers (`#!`):** Resolves `/bin/bash` and Linux script interpreters inside `/compat/linux` when running in a Linux game context on FreeBSD.

Linux launches still acquire `compat.prefix_lock` (`pfx.lock`) to serialize Steam Runtime pinning and session setup safely across concurrent launches.

## Environment, Library Pinning & Audio Routing

On FreeBSD, `configure_linux_environment` in `h/internal/linux_target.hln` prepares the Linuxulator environment:

1. **LSU Reclamation & Path Ordering:** Restores `LSU_LINUX_*` environment variables and clears `LSU_FBSD_*` / `LD_LIBMAP` / `LD_32_LIBMAP` / `SHOCHU*` variables. Prepends `/usr/bin:/bin` to `PATH` so Rocky Linuxulator core utilities are not shadowed by FreeBSD host binaries.
2. **`LD_LIBRARY_PATH` Precedence:**
   - Pisco clean-room device enumeration shims (`files/lib/linux/{lib,lib64}/`)
   - Non-conflicting host Linuxulator shims (e.g. `fakepulse`/`fakenm`, omitting `fakeudev` when `libpdev.so.1` is active)
   - Session compatibility pins (such as `PISCO_LINUX_PIN_PANGO=1`, which pins 32-bit `libpango-1.0.so.0`, `libpangocairo-1.0.so.0`, and `libpangoft2-1.0.so.0` from the Steam Runtime for Source Engine titles)
   - Steam Runtime `pinned_libs_32` and `pinned_libs_64`
   - Game `bin/`, `lib/`, and install directories
   - Linuxulator system directories (`/usr/lib`, `/usr/lib64`, `/lib`, `/lib64`) ahead of unpinned Steam Runtime so host Mesa and `libgcc_s` stay matched
   - Steam client `linux32`, `linux64`, `ubuntu12_32`, and `ubuntu12_64` directories
   - Unpinned Steam Runtime libraries and preserved user entries
3. **Audio Routing:** Probes `$XDG_RUNTIME_DIR/pulse/native` and `/tmp/pulse-*.sock`. When an active PulseAudio socket is found, Pisco sets `PULSE_SERVER`, upgrades `SDL_AUDIODRIVER=pulseaudio`, sets `ALSOFT_DRIVERS=pulse,oss`, appends PulseAudio library paths, and omits `fakepulse`. Otherwise it falls back to `SDL_AUDIODRIVER=alsa` and `ALSOFT_DRIVERS=oss`.

## Clean-Room FreeBSD Linuxulator Shims (`h/lxshim/`)

Both Linuxulator shims are written in `--no-gc` H (`x86_64` and `i386` ELF shared libraries) with zero `ptrace` attachment, zero process-memory injection, zero runtime `.text` patching, and zero hooks on game binaries or game libraries.

### `libpisco_lxshim.so` (`LD_PRELOAD` Syscall & Sysfs Layer)

Scoped strictly to libc/kernel boundaries (`open`, `open64`, `openat`, `openat64`, `fopen`, `fopen64`, `stat`/`lstat`/`__xstat*`/`fstatat*`/`statx`, `access`/`faccessat`, `readlink*`, `realpath*`, `ioctl`, and `epoll_ctl`):

- **DRM Sysfs Render-Node Mapping:** Remaps `/sys/dev/char/226:<128+N>` to `226:<N>` and `/sys/class/drm/renderD<128+N>` to `card<N>` so Mesa and Vulkan drivers resolve FreeBSD DRM nodes cleanly.
- **DRM Client Auth Fallback:** When `DRM_IOCTL_GET_CLIENT` fails on a DRM file descriptor, returns authenticated status (`auth = 1`).
- **`epoll_ctl` Compatibility:** Clears `EPOLLEXCLUSIVE` (`1 << 28`) on non-delete `epoll_ctl` calls where FreeBSD Linuxulator rejects it with `EINVAL`, without mutating caller memory.
- **Hot-Path Efficiency:** Resolves `RTLD_NEXT` function pointers atomically once on first call, performs zero per-call heap allocations, and skips paths that do not start with `/sys/`.
- **Space-Free Symlink Staging:** If Pisco's installation directory contains spaces, Pisco stages a space-free symlink before setting `LD_PRELOAD` with `${LIB}`.

Disable with `PISCO_NO_LXSHIM=1`.

### `libpdev.so.1` (`libudev` Compatibility Library)

Pisco's clean-room device enumeration library installed under `files/lib/linux/{lib,lib64}/` via `LD_LIBRARY_PATH`, providing `libudev.so.1` and `libudev.so.0` compatibility aliases:

- Enumerates real `/dev/input/event*` devices via `evdev` ioctls (`EVIOCGID`, `EVIOCGNAME`, `EVIOCGBIT`) and classifies keyboards, mice, touchpads, and joysticks/gamepads (`ID_INPUT_*`, vendor/product/version attributes, capability bitmasks).
- Enumerates `/dev/dri/{card*,renderD*}` DRM nodes and PCI vendor/device attributes without `fakeudev` or systemd sysfs trees.
- Exports the standard `udev_*`, `udev_device_*`, `udev_enumerate_*`, `udev_monitor_*`, `udev_queue_*`, `udev_list_entry_*`, and `udev_hwdb_*` C-ABI surface.

Disable with `PISCO_NO_LXPDEV=1`.

## Launch & Debugging Flags

| Variable | Effect |
| :--- | :--- |
| `PISCO_NO_LXSHIM=1` | Disable `libpisco_lxshim.so` in `LD_PRELOAD` |
| `PISCO_NO_LXPDEV=1` | Disable `libpdev.so.1` (`libudev.so.1`/`libudev.so.0`) in `LD_LIBRARY_PATH` |
| `PISCO_NO_HOST_LX_SHIMS=1` | Skip host `/usr/local/steam-utils` Linuxulator shim directories |
| `PISCO_NO_LX_PULSE=1` | Skip PulseAudio socket detection and force OSS/ALSA fallback |
| `PISCO_KEEP_SDL_AUDIODRIVER=1` | Keep an existing `SDL_AUDIODRIVER=alsa` setting even when PulseAudio is active |
| `PISCO_LINUX_PIN_PANGO=1` | Pin 32-bit Pango libraries from the Steam Runtime (enabled by default in Tier 2 `source`) |
| `PISCO_NO_OVERLAY=1` | Strip `gameoverlayrenderer.so` from `LD_PRELOAD` |
| `PISCO_CRASH_TRACE=1` / `PISCO_LOG=1` | Preload `libSegFault.so` (`SEGFAULT_SIGNALS="segv bus abrt ill fpe"`, altstack enabled) and append `-nobreakpad` for Source Engine targets on FreeBSD |
| `PISCO_KEEP_BREAKPAD=1` | Keep Breakpad active on traced Source Engine launches |
| `PISCO_LINUX_STACK_KIB=<K>` | Cap child `RLIMIT_STACK` in KiB before `execve` (defaults to `2048` for 32-bit Linux targets on FreeBSD to avoid 16 MiB pthread stack VA exhaustion; `0` disables) |
| `PISCO_LINUX_CPU_LIMIT=<N>` | Narrow the child CPU affinity mask to at most `N` logical CPUs before `execve` (`cpuset_setaffinity` on FreeBSD, `0` disables) |
| `PISCO_AMD_USE_ACO=1` | Set `AMD_DEBUG=useaco` automatically when an AMD primary GPU is detected and `AMD_DEBUG` is unset (`0` disables) |
| `PISCO_MALLOC_CHECK=1` | Preload `libc_malloc_debug.so.0` with `GLIBC_TUNABLES=glibc.malloc.check=3` instead of `libSegFault.so` |
