# Inlined & Companion Subsystems

## Inlined Zig Scaffolds (Inside Pisco)

| Subsystem | Path | Replaces | Scope |
| :--- | :--- | :--- | :--- |
| **Campari** | `zig/src/campari/`, `generators/gen_vrclient.zig` | Legacy `vrclient_x64/` + `jsoncpp` | Zig/Asm Windows<->Linux OpenVR ABI bridge to local SteamVR (no proprietary SDK bundled) |
| **Cask** | `zig/src/cask/sdk.zig`, `build.zig` | SteamRT4 container scripts, `configure.sh`, `Makefile.in` | Rootless SteamRT4 (`glibc 2.31`) build orchestrator & stack manifest |
| **Decant** | `zig/src/decant/sfnt.zig`, `font_merge.zig` | `fontforge`, `afdko`, `fontTools` / `ttx` | Pure-Zig SFNT/OpenType font compiler & compatibility `name`-table patcher |

## Standalone Companion Repositories

| Repo | Language | Replaces | Scope |
| :--- | :--- | :--- | :--- |
| **[Shochu](https://github.com/buntatoes/shochu)** | Zig / Asm | Wine | NT/Win32 runtime, PE loader, X11/Wayland, audio, `game_fixes.zig` |
| **[Bitters](https://github.com/buntatoes/bitters)** | Zig | DXVK / vkd3d-proton | D3D8–12 & DXGI -> Vulkan 1.4 + SPIR-V 1.6 shader compilers, `game_fixes.zig` |
| **[Tonic](https://github.com/buntatoes/tonic)** | D (`-betterC`) | `espeak-ng`, `onnxruntime` | Klatt formant TTS, MFCC/DTW ASR, `sapi.dll`, `game_fixes.d` |
| **[Coupe](https://github.com/buntatoes/coupe)** | V | `graphene` | 2D/3D/4D math & geometry library (`libgraphene-1.0` C-ABI drop-in) |
| **[Potato](https://github.com/buntatoes/potato)** | Zig | `OpenXR-SDK`, `wineopenxr` | OpenXR 1.1 loader (`libopenxr_loader.so`) & Windows<->Linux XR bridge |
| **[Tumbler](https://github.com/buntatoes/tumbler)** | Zig | `dav1d` | AV1 decoder (`libdav1d` v7 C-ABI drop-in, `BSD-3-Clause` + `PATENTS.AV1`) |

## Control Plane & Kept Externals

- **Control Plane:** `go/cmd/pisco` (launcher), `go/cmd/pisco-regress` (regression gate), `v/cmd/pisco-clean` (cache/log cleanup), `go/internal/steamrt` (optional lowest-priority local Steam runtime discovery; disable with `PISCO_NO_HOST_STEAM_RUNTIME=1`).
- **Kept External Dependencies:** `gstreamer`, `gst-plugins-rs`, `gst-orc`, `libsoup` (royalty-free media), plus unmodified `contrib/wine-gecko` and `contrib/wine-mono` under their upstream licenses (`dist.LICENSE`).
