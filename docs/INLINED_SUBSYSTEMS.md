# Inlined & Companion Subsystems

## Control Plane & FreeBSD Linuxulator Shims (H)

| Subsystem | Path | Role | Scope |
| :--- | :--- | :--- | :--- |
| **Launcher & Tools** | `h/cmd/`, `h/internal/` | Control plane | `pisco` (Windows & Linux launch dispatcher), `pisco-regress` (regression gate), `pisco-clean` (cleanup CLI), `steamrt.hln` (`PISCO_NO_HOST_STEAM_RUNTIME=1`), `linux_target.hln` |
| **`libpisco_lxshim.so`** | `h/lxshim/main.hln` | Linuxulator syscall/sysfs layer | Clean-room H `LD_PRELOAD` DRM sysfs render-node mapping, `DRM_IOCTL_GET_CLIENT` fallback, and `EPOLLEXCLUSIVE` strip (`PISCO_NO_LXSHIM=1`, zero `ptrace`) |
| **`libpdev.so.1`** | `h/lxshim/` | Device enumeration library | Clean-room H `evdev` and `/dev/dri/*` enumerator providing `libudev.so.1`/`libudev.so.0` compatibility aliases via `LD_LIBRARY_PATH` (`PISCO_NO_LXPDEV=1`) |

## Temporary Inlined Zig Scaffolds (Inside Pisco)

While Pisco migrates all remaining build and helper tooling to standalone H, three inlined Zig scaffolds and build/prefix utilities remain under `zig/src/`:

| Subsystem | Path | Replaces | Scope |
| :--- | :--- | :--- | :--- |
| **Campari** | `zig/src/campari/`, `generators/gen_vrclient.zig` | Legacy `vrclient_x64/` + `jsoncpp` | Temporary Zig/Asm Windows<->FreeBSD/Linux OpenVR ABI bridge to local SteamVR (no proprietary SDK bundled) |
| **Cask** | `zig/src/cask/sdk.zig`, `build.zig` | SteamRT4 container scripts, `configure.sh`, `Makefile.in` | Temporary Zig rootless SteamRT4 (`glibc 2.31`) build orchestrator & stack manifest |
| **Decant** | `zig/src/decant/sfnt.zig`, `font_merge.zig` | `fontforge`, `afdko`, `fontTools` / `ttx` | Temporary Zig SFNT/OpenType font compiler & compatibility `name`-table patcher |

## Standalone Companion Repositories

| Repo | Language | Replaces | Scope |
| :--- | :--- | :--- | :--- |
| **[Shochu](https://github.com/buntatoes/shochu)** | H / Asm | Wine | NT/Win32 runtime, PE64/WoW64 loader, X11/Wayland, PipeWire/ALSA audio, `evdev` gamepad input, `game_fixes.hln` |
| **[Bitters](https://github.com/buntatoes/bitters)** | Zig / H | DXVK / vkd3d-proton | D3D8–12 & DXGI -> Vulkan 1.3/1.4 + SPIR-V 1.6 shader compilers, `game_fixes.zig` (migrating to H) |
| **[Tonic](https://github.com/buntatoes/tonic)** | H | `espeak-ng`, `onnxruntime` | Klatt formant TTS, MFCC/DTW ASR, `sapi.dll`, `game_fixes.hln` |
| **[Coupe](https://github.com/buntatoes/coupe)** | H | `graphene` | 2D/3D/4D math & geometry library (`libgraphene-1.0` C-ABI drop-in) |
| **[Potato](https://github.com/buntatoes/potato)** | Zig / Asm | `OpenXR-SDK`, `wineopenxr` | OpenXR 1.1 loader (`libopenxr_loader.so`) & Windows<->FreeBSD/Linux XR bridge |
| **[Tumbler](https://github.com/buntatoes/tumbler)** | Zig / Asm | `dav1d` | AV1 decoder (`libdav1d` v7 C-ABI drop-in, `BSD-3-Clause` + `PATENTS.AV1`) |

## Kept External Dependencies

- **Royalty-Free Media:** `gstreamer`, `gst-plugins-rs`, `gst-orc`, and `libsoup`.
- **Fonts & Prebuilt Components:** Open-source fonts (`fonts/`) and temporary prebuilt ICU (`icu/`) / `shochu-gecko` / `shochu-mono` components under their upstream licenses (`dist.LICENSE`). Zero proprietary Valve client binaries or SDK files are bundled.
