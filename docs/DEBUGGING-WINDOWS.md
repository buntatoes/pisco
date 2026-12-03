# Pisco Debugging Tips for Windows Developers

*This document is intended for developers who are used to debugging Windows games with Visual Studio or WinDbg and want to inspect crashes or live sessions under Pisco.*

## Table of Contents

- [Generating Local Unstripped Builds & Symbols](#generating-local-unstripped-builds--symbols)
- [Analyzing Minidumps](#analyzing-minidumps)
  - [Visual Studio](#visual-studio)
  - [WinDbg](#windbg)
- [Live Debugging & Attaching Before Startup](#live-debugging--attaching-before-startup)
- [Logging & Graphics Tracing](#logging--graphics-tracing)

---

## Generating Local Unstripped Builds & Symbols

Pisco does not host a remote Valve symbol server. Instead, build an unstripped local Pisco installation so debug symbols are preserved alongside the PE DLLs and native `.so` binaries:

```bash
make unstripped=1 install
```

For standalone Zig development builds without containers, compile in `Debug` mode (`zig build`) so DWARF symbols are kept in `zig-out/`.

If you maintain local `.pdb` files or symbol trees for Windows binaries, Pisco also includes a native Zig `symstore` indexer (`zig/src/symstore.zig`) that builds a standard Microsoft symbol-store directory layout (`<filename>/<id>/<filename>`).

---

## Analyzing Minidumps

To capture crash dumps into a known directory when running a game under Pisco, set `PROTON_CRASH_REPORT_DIR` in your Steam Launch Options:

```bash
PROTON_CRASH_REPORT_DIR=/tmp/pisco-dumps %command%
```

### Visual Studio

1. Open the `.dmp` file in Visual Studio.
2. Open **Tools -> Options -> Debugging -> Symbols** (or click **Set symbol paths**).
3. Add your local symbol directory (your game's `.pdb` folder and any local `symstore` directory).
4. Start **Debug with Native Only** to inspect call stacks, threads, and module lists.

### WinDbg

1. Open **File -> Settings -> Debugging Settings** (or run `.sympath` in the command pane).
2. Point the symbol path to your local symbol store and game `.pdb` directories, e.g.:
   ```text
   srv*C:\symbols*C:\path\to\local_symstore;C:\path\to\game_pdbs
   ```
3. Reload symbols with `.reload` and inspect the crash with `!analyze -v` and `k`.

---

## Live Debugging & Attaching Before Startup

Set `PROTON_WAIT_ATTACH=1 %command%` in the game's Steam Launch Options to pause Pisco's `steam.exe` shim before launching the target game executable, giving you time to attach a debugger.

For Linux-side live debugging across the PE/Unix boundary (attaching GDB directly to a running `.exe` under Vodka or entering the Steam Linux Runtime container shell), see **[DEBUGGING-LINUX.md](DEBUGGING-LINUX.md)**.

---

## Logging & Graphics Tracing

- **General Pisco / Vodka log:** `PISCO_LOG=1 %command%` writes `$HOME/steam-$APPID.log` (or `$PROTON_LOG_DIR/steam-$APPID.log`).
- **Bitters Direct3D / Vulkan trace:** Add `BITTERS_TRACE=1` to your launch options or `user_settings.json` for opt-in D3D11 diagnostic tracing.
