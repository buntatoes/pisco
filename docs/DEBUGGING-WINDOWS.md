# Windows Developer Debugging Tips

## Local Symbols

Pisco does not host a remote symbol server. Preserve local debug symbols with `make unstripped=1 install` (or `zig build` for standalone Debug builds). To index local `.pdb` files into a Microsoft symbol-store tree, use `zig/src/symstore.zig` (temporary Zig utility while migrating to H).

## Minidumps

Capture crash dumps via Steam Launch Options:

```bash
PROTON_CRASH_REPORT_DIR=/tmp/pisco-dumps %command%
```

- **Visual Studio:** Open the `.dmp`, add your `.pdb` / local `symstore` folder under **Tools -> Options -> Debugging -> Symbols**, and run **Debug with Native Only**.
- **WinDbg:** Set `.sympath srv*C:\symbols*C:\path\to\local_symstore;C:\path\to\game_pdbs`, run `.reload`, then `!analyze -v` and `k`.

## Startup Attach & Logs

- **Pause before start:** `PROTON_WAIT_ATTACH=1 %command%` (see [DEBUGGING-LINUX.md](DEBUGGING-LINUX.md) for GDB).
- **General log:** `PISCO_LOG=1 %command%` writes `$HOME/steam-$APPID.log` (or `$PROTON_LOG_DIR`).
- **Graphics trace:** Add `BITTERS_TRACE=1` for opt-in Bitters D3D/Vulkan tracing.
