# Linux / Shochu Debugging Tips

## Unstripped Debug Builds

Preserve symbols for GDB backtraces across PE/Unix boundaries:

```bash
make unstripped=1 install          # Full install (or make UNSTRIPPED_BUILD=1 install out-of-tree)
zig build                          # Standalone Debug build (DWARF symbols in zig-out/)
```

## Attaching GDB

Attach directly to a running Windows `.exe` under Shochu:

```bash
ps aux | grep Game
gdb -ex "attach <PID>" -ex "bt"
```

To pause before launching the target `.exe`, set Steam Launch Options to `PROTON_WAIT_ATTACH=1 %command%` and enable `set follow-fork-mode child` in GDB.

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
