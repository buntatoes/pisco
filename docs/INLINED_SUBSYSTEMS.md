# Pisco — Inlined Subsystems

To eliminate repository sprawl while removing legacy upstream Proton / C / Python / Docker dependencies, the following **from-scratch Zig subsystems** are inlined directly inside **Pisco** rather than maintained as separate repositories.

---

## 1. Campari (`zig/src/campari/` + `zig/src/generators/gen_vrclient.zig`) — *Early Scaffold / Planned Replacement*
- **Status:** Early scaffold (`zig/src/campari/bridge.zig`); legacy `vrclient_x64/` has been removed from Pisco while Campari matures.
- **Replaces:** Legacy Proton `vrclient_x64/` C/C++ OpenVR client wrapper + vendored `jsoncpp` (removed)
- **Pairs With:** Local Linux SteamVR runtime
- **Scope:** A from-scratch **Zig + inline assembly** Windows-to-Linux OpenVR client ABI bridge (`vrclient.dll`, `vrclient_x64.dll`, and native Unix companion). Designed to translate Windows `thiscall` / Win64 C++ vtable calls into Linux SysV ABI calls against the user's locally installed Linux SteamVR `vrclient.so`, replace vendored `jsoncpp` with Zig's standard `std.json`, and bridge Bitters Vulkan/D3D textures directly into OpenVR submission without any C++ wrapper bloat.
- **Legal / Scope Boundary:** Interfaces strictly through public OpenVR ABI boundaries and local runtime libraries; never bundles or redistributes proprietary SteamVR binaries or SDK files.

## 2. Cask (`zig/src/cask/` + `build.zig`) — *Early Scaffold / Planned Replacement*
- **Status:** Early scaffold (`zig/src/cask/sdk.zig`); `configure.sh` / `Makefile.in` currently remain active for full container builds.
- **Planned to Replace:** SteamRT4 SDK container scripts, `configure.sh`, `Makefile.in`, and `make/*.mk`
- **Scope:** Pisco's planned **Zig-native rootless container/sysroot SDK and reproducible build orchestrator**. Designed to manage isolated Linux-namespace / OCI build environments targeting the SteamRT4 (`glibc 2.31`) runtime ABI on Linux `x86_64`, drive `x86_64` / `i386` (Win64 + WoW64) Zig cross-compilation, and build the kept external media components (`gstreamer`, `gst-plugins-rs`, `gst-orc`, `libsoup`) inside a reproducible sysroot — phasing out legacy GNU Make and container scripts into `zig build`.

## 3. Decant (`zig/src/decant/` + `zig/src/font_merge.zig`) — *Early Scaffold / Planned Replacement*
- **Status:** Early scaffold (`zig/src/decant/sfnt.zig`) expanding on `zig/src/font_merge.zig`; full font compilation replacement is in progress.
- **Planned to Replace:** `fonts/scripts/generatefont.pe`, `fontforge`, `afdko` (`makeotfexe`, `tx`, `sfntedit`, `otf2ttf`, `otf2otc`), and Python `fontTools` / `ttx`
- **Scope:** Pisco's planned **pure-Zig OpenType / TrueType / CFF / TTC / SFD font compiler and table patcher**, building on the existing `zig/src/font_merge.zig`. Designed to compile open-source OFL font assets (Liberation, Source Han Sans, Noto, Ume) into Windows-metric `.ttf`/`.ttc` packages and apply compatibility `name`-table patches directly at build time with zero Python, FontForge, or AFDKO dependencies.
- **Licensing Note:** Font glyph data remains under its respective SIL OFL 1.1 / permissive open font licenses; Windows font-family aliases are used strictly for runtime compatibility matching.

---

## Companion Standalone Repositories (External to Pisco)
| Repo | Replaces | Scope |
| :--- | :--- | :--- |
| **[Vodka](https://github.com/buntatoes/vodka)** | Wine | Core NT/Win32 runtime, PE loader, Wayland, audio, `game_fixes.zig`, and inlined `ouzo` / `pumpkin` |
| **[Bitters](https://github.com/buntatoes/bitters)** | Legacy Direct3D / DXGI layers | D3D8–D3D12 / DXGI → Vulkan 1.4 + DXIL/DXBC/DXSO → SPIR-V 1.6 shader compiler, `game_fixes.zig`, and inlined `soju` / `schnapps` |
| **[Tonic](https://github.com/buntatoes/tonic)** | Speech / SAPI (`espeak-ng`, `onnxruntime`) | From-scratch Klatt formant TTS, finite-grammar MFCC/DTW ASR, `sapi.dll`, and `game_fixes.zig` |
| **[Coupe](https://github.com/buntatoes/coupe)** | `graphene` | From-scratch Zig SIMD 2D/3D/4D math library with 100% `gst-plugins-base` `libgraphene-1.0` C-ABI parity |
| **[Potato](https://github.com/buntatoes/potato)** | `OpenXR-SDK` + `wineopenxr` | From-scratch Zig XR 1.1 loader (`libopenxr_loader.so`) + Windows↔Linux XR bridge (`vodkaopenxr`) |
| **[Tumbler](https://github.com/buntatoes/tumbler)** | `dav1d` | From-scratch Zig AV1 decoder (`libdav1d` v7 C-ABI drop-in, `Apache-2.0` + `PATENTS.AV1`) |

## Runtime Isolation & Host Interoperability
- **3-Tier Core + Engine + Direct-Hook Isolation (`go/internal/gamefixes/`, `engines/*.zig`, `games/g<appid>_<slug>.zig`, `game_fixes.zig`)**: Universal launcher, prefix, runtime, graphics, and speech behavior lives in Tier 1 Core subsystems so every game benefits. Engine-family defaults/hooks live in Tier 2 (`go/internal/gamefixes/engine_*.go` in Pisco; `engines/*.zig` across Vodka, Bitters, and Tonic), and title-specific overrides or `LaunchHooks` are strictly isolated in Tier 3 per-game files (`go/internal/gamefixes/g<appid>_<slug>.go`, mirrored by `games/g<appid>_<slug>.zig` in Vodka, Bitters, and Tonic) so fixing one title never causes regressions in others — see [COMPATIBILITY_ARCHITECTURE.md](COMPATIBILITY_ARCHITECTURE.md).
- **Local Host Steam Runtime Detection (`go/internal/steamrt/steamrt.go`)**: Pisco never bundles or redistributes proprietary Steam client binaries or SDK files. When Steam is already installed locally on the user's machine, `steamrt` optionally discovers the local Steam client directory and appends any local Steam Play runtime library directory at the lowest search priority in `VODKADLLPATH` (so Vodka, Bitters, and Tonic always take precedence). Set `PISCO_NO_HOST_STEAM_RUNTIME=1` to disable discovery, or `PISCO_STEAM_RUNTIME_LIB_DIR` to point to a specific local runtime directory.
- **Static Go Companion Tooling (`go/cmd/pisco-regress`, `go/cmd/pisco-clean`)**: `pisco-regress` enforces unit/contract tests, binary ABI/sync verification, and live timed smoke launches across core and auto-discovered Steam libraries; `pisco-clean` audits and safely cleans regenerable caches, temp artifacts, and oversized diagnostic logs.

## Explicitly Kept External Components (Not Replaced)
- **`gstreamer`**, **`gst-plugins-rs`**, **`gst-orc`**, **`libsoup`** — Royalty-free media pipeline (paired with **Coupe** and **Tumbler**)
- **`contrib/wine-gecko`** & **`contrib/wine-mono`** — Kept as separate unmodified runtime packages (MPL-2.0 / LGPL-2.1 / MIT; compatible with Pisco's Apache-2.0 codebase when distributed separately with upstream licenses preserved in `dist.LICENSE`)
