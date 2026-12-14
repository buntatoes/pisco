# Unix / FreeBSD & Linux Debugging Tips

## Unstripped Debug Builds

Preserve symbols for GDB or LLDB backtraces across PE/Unix boundaries:

```bash
make unstripped=1 install          # Full install (or make UNSTRIPPED_BUILD=1 install out-of-tree)
zig build                          # Standalone Debug build (DWARF symbols in zig-out/)
```

## Attaching GDB

Attach directly to a running Windows `.exe` under Shochu or a native Linux game under FreeBSD Linuxulator:

```bash
ps aux | grep Game
gdb -ex "attach <PID>" -ex "bt"
```

To pause before launching a Windows `.exe`, set Steam Launch Options to `PROTON_WAIT_ATTACH=1 %command%` and enable `set follow-fork-mode child` in GDB.

## Debugging Native Linux Games on FreeBSD (`Pisco Linux Runtime`)

For Linux targets launched through **Pisco Linux Runtime** (`pisco 0.1-linux`):

- **Session Logs & Crash Traces:** Set `PISCO_LOG=1 %command%` (or `PISCO_CRASH_TRACE=1 %command%`) to log `LD_LIBRARY_PATH` / `LD_PRELOAD` resolution and preload `libSegFault.so` (`SEGFAULT_SIGNALS="segv bus abrt ill fpe"`). On FreeBSD Source Engine targets, Pisco automatically appends `-nobreakpad` when tracing is enabled (override with `PISCO_KEEP_BREAKPAD=1`).
- **Heap Debugging:** Set `PISCO_MALLOC_CHECK=1 %command%` to preload `libc_malloc_debug.so.0` with `GLIBC_TUNABLES=glibc.malloc.check=3`.
- **Isolating Compatibility Layers:** Toggle individual layers with `PISCO_NO_LXSHIM=1` (disables `libpisco_lxshim.so`), `PISCO_NO_LXPDEV=1` (disables `libpdev.so.1` / `libudev.so.{1,0}`), `PISCO_NO_LX_PULSE=1` (forces OSS/ALSA audio fallback), or `PISCO_NO_OVERLAY=1` (strips `gameoverlayrenderer.so`).

## Shell Inside the Steam Runtime

Set Steam Launch Options to:

```bash
PROTON_LOG=1 STEAM_COMPAT_LAUNCHER_SERVICE=proton %command%
```

Inspect `steam-$APPID.log` for the `steam-runtime-launch-client` bus command (or use predictable bus name `com.steampowered.App<APPID>`), then launch a shell inside the container with `SHOCHUPREFIX` preconfigured (e.g., `shochu shochudbg`).

## Launching an Alternate Binary

- **Command substitution:**
  ```bash
  echo "%command%" | sed 's/pisco waitforexitandrun .*/pisco waitforexitandrun shochucfg/' | sh
  ```
- **Pressure-Vessel shell:** Set `PRESSURE_VESSEL_SHELL=instead %command%` to open a shell where `$@` holds the original launch command, then run `"$HOME/.steam/root/compatibilitytools.d/Pisco/pisco" waitforexitandrun shochucfg`.

## Crash & Trace Log Triage (Dev-Only)

Summarize large `PISCO_LOG=1` / `BITTERS_TRACE=1` logs (SEH faults, unresolved imports, DXBC/SPIR-V/Vulkan errors, frame progress, and pre-crash context) with the optional F# script (requires `.NET SDK`):

```bash
dotnet fsi tools/pisco-triage.fsx ~/steam-$APPID.log
```
