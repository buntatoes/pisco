<p align="center">
  <img src="assets/pisco-logo.png" alt="Pisco Logo" width="140" />
</p>

<h1 align="center">Pisco</h1>

<p align="center">
  <a href="https://github.com/buntatoes/vodka"><img alt="Runtime: Vodka" src="assets/badges/runtime-vodka.svg" /></a>
  <img alt="Tooling: Zig" src="assets/badges/tooling-zig.svg" />
  <img alt="Platform: Steam Play" src="assets/badges/platform-steam-play.svg" />
  <img alt="Wayland: Native" src="assets/badges/wayland-native.svg" />
</p>

> [!NOTE]
> **Developer's Note:** Generative AI—specifically Google's Gemini—was used to generate portions of the code in this project. Everything generated is heavily audited by me and verified to ensure it works as intended. It won't always be perfect, but it enables a much faster turnaround time than standard manual coding.

**Pisco** is an early-alpha Linux / Steam Play compatibility tool derived from Valve's [Proton](https://github.com/ValveSoftware/Proton) (`proton_stable` base) that pairs a static **Go** control-plane launcher and companion CLI tooling (`pisco`, `pisco-regress`, `pisco-clean`) with a from-scratch **Zig & Assembly** **Apache-2.0** runtime, graphics, speech, math, XR, and AV1 stack.

> **Supported Games:** See **[docs/SUPPORTED_GAMES.md](docs/SUPPORTED_GAMES.md)** for the compatibility list (including **9 Kings** and **Balatro** — **Playable**, plus in-progress and planned titles).

> [!IMPORTANT]
> **Early-Alpha Status (`pisco-unstable`):** Pisco and its companion repositories target **Linux `x86_64`** (running 64-bit `x86_64` and 32-bit `i386`/WoW64 Windows titles) with portable **`x86_64_v2`** release builds + runtime CPUID/`XGETBV(0)` AVX2/FMA dispatch supporting **Intel 7000-series (7th Gen Kaby Lake) and up** (including 12th–15th Gen hybrid P/E-cores) and **AMD Ryzen / FX** (including X3D L3 cache topology). Hardware verification currently targets **AMD Ryzen + AMD Radeon RX 7900 XT (Mesa RADV)**; auto-detected **NVIDIA GTX 1000 (Pascal) through RTX 5000 (Blackwell)** (proprietary 555–580+ and Mesa NVK, with native Zig `nvapi64.dll`/`nvapi.dll` and Wayland-safe `nvngx.dll` discovery) and **Intel Gen9.5 / Gen11 / Gen12 Xe / Arc / Xe2 / Xe3** (Mesa ANV) paths (`go/internal/gpu/vendors.go`) with full **ReBAR** / 256 MiB BAR diagnostics and automatic hybrid PRIME offload are experimental and awaiting broader hardware verification.

> [!WARNING]
> **Steam Play Only:** Pisco is designed exclusively as a **Steam Play compatibility tool** invoked by Steam. **Using Pisco outside of Steam (standalone launchers, third-party runners, or manual invocations) is not supported.**

> [!CAUTION]
> **Anti-Cheat & Online Multiplayer — Use at Your Own Risk:** Although Pisco and Vodka are strictly non-invasive compatibility layers, **running online multiplayer games protected by anti-cheat systems (VAC, Easy Anti-Cheat, BattlEye, etc.) through Pisco is strictly at your own risk.** Publishers and anti-cheat operators may flag, kick, or ban accounts using unofficial runtimes. Do not test experimental builds on primary accounts.

## Architecture & Stack

| Component | Role | License |
| :--- | :--- | :--- |
| **Pisco** (`go/`, `build.zig`, `zig/src/`) | Static **Go** (`CGO_ENABLED=0`) Steam Play launcher (`pisco`), regression gate (`pisco-regress`), and disk cleanup CLI (`pisco-clean`), plus native Zig prefix/manifest/font/PE tools (`default_pfx`, `steampipe_fixups`, `font_merge`, `steam.exe`, `symstore`, `make_blank_ptna`, `make_openxr`, `gen_vrclient`) and early scaffolds for **Campari**, **Cask**, & **Decant** — see [docs/INLINED_SUBSYSTEMS.md](docs/INLINED_SUBSYSTEMS.md) | `Apache-2.0` |
| **[Vodka](https://github.com/buntatoes/vodka)** (`Vodka/`) | From-scratch Zig & inline-assembly Windows compatibility runtime (`vodkaserver`, PE64/WoW64 loader, dual X11/XWayland + opt-in Wayland display backends with cursor shape & pointer confinement, async ring-buffered PipeWire/ALSA WASAPI audio, Vulkan 1.4 WSI, planned **Ouzo** & **Pumpkin**) | `Apache-2.0` |
| **[Bitters](https://github.com/buntatoes/bitters)** (`bitters/`) | From-scratch Direct3D 8–12 & DXGI to Vulkan 1.3/1.4 layer (ReBAR sub-allocator, sRGB view aliasing, `Texture3D`, compute/geometry shaders, zero-copy dynamic upload ring) with built-in DXIL/DXBC/DXSO → SPIR-V 1.6 compilers (inlined **Soju** & **Schnapps**) | `Apache-2.0` |
| **[Tonic](https://github.com/buntatoes/tonic)** (`tonic/`) | From-scratch Zig SAPI 5 (`sapi.dll`) Klatt formant TTS & finite-grammar MFCC/DTW ASR (optional host `libspeechd` bridge) | `Apache-2.0` |
| **[Coupe](https://github.com/buntatoes/coupe)** (`coupe/`) | From-scratch Zig SIMD geometry/math library (`libgraphene-1.0` C-ABI parity) | `Apache-2.0` |
| **[Potato](https://github.com/buntatoes/potato)** (`potato/`) | From-scratch Zig XR 1.1 loader (`libopenxr_loader.so`) & Windows↔Linux bridge | `Apache-2.0` |
| **[Tumbler](https://github.com/buntatoes/tumbler)** (`tumbler/`) | From-scratch Zig AV1 decoder (`libdav1d` v7 C-ABI drop-in) | `Apache-2.0` + `PATENTS.AV1` |

Key design choices:
- **Zero Python and zero C/C++ in Pisco:** Control-plane launcher and companion CLIs (`pisco`, `pisco-regress`, `pisco-clean`) are static **Go** (`CGO_ENABLED=0`) binaries with zero libc dependency; in-process runtime, graphics, audio/speech, XR, AV1, and PE build helpers are native **Zig & Assembly** targeting `glibc 2.31` for Steam Linux Runtime compatibility. Legacy upstream `vrclient_x64/` and `wineopenxr/` C/C++ wrappers have been removed in favor of **Campari** and **Potato**.
- **3-Tier Layered Compatibility Architecture (`Game -> Engine -> Core`):** Universal spec behavior lives in Tier 1 Core subsystems with zero game-specific branches; reusable engine defaults/hooks (`generic`, `unity`, `ue4`, `ue5`, `sdl_love`) and isolated per-game modules (`g<appid>_<slug>`) are mirrored across all 4 repos (`go/internal/gamefixes/`, `Vodka/vodka/src/ntdll/{engines,games}/`, `bitters/src/{engines,games}/`, `tonic/src/{engines,games}/`), resolving `CorePolicy |> Engine.overrides |> Game.overrides` plus typed hook vtables (`LaunchHooks` / `GameHooks`) and `PISCO_ENGINE` propagation — continuously enforced by `pisco-regress` (5 UNIT, 2 ARCH parity + Tier-1 zero-leak lint, 4 ABI, 4 LIVE core games). See [docs/COMPATIBILITY_ARCHITECTURE.md](docs/COMPATIBILITY_ARCHITECTURE.md).
- **Distro-agnostic Linux `x86_64` & standalone Solus Linux support:** The Go launcher is statically linked (`CGO_ENABLED=0`), and all native Zig Linux ELF binaries target portable **`glibc 2.31`** (`-Dglibc-compat=true`) and **`x86_64_v2`** (with runtime AVX2/FMA dispatch) so release builds run cleanly across **Arch / Manjaro**, **Pop!_OS / Ubuntu**, **Debian**, **Fedora**, **openSUSE**, and **dedicated standalone Solus Linux** (`go/internal/distro/distro.go` handles stateless `/usr/share/defaults/etc/os-release`, `/usr/lib64` + `/usr/lib32` multilib & Vulkan ICD discovery, `/usr/share/defaults/etc/vulkan/icd.d`, and Solus Linux Steam Integration [LSI] compatibility).
- **Royalty-free media & clean host interop:** Ships only royalty-free GStreamer plugins + open-source fonts (automatically appending host GStreamer 1.0 plugin paths unless `PISCO_NO_HOST_GST_PLUGINS=1`). Patented codec bundles, third-party proprietary NVAPI wrappers, and proprietary Steam client binaries or SDK files are excluded (Vodka includes a clean from-scratch Zig `nvapi64.dll` / `nvapi.dll` alongside Wayland-safe host `nvngx.dll` discovery). Local host Steam runtime libraries can be discovered at lowest `VODKADLLPATH` priority via `go/internal/steamrt/steamrt.go` (opt out with `PISCO_NO_HOST_STEAM_RUNTIME=1`).

## Quick Start

### Install from a GitHub Release

Download `Pisco-<version>-linux-x86_64.tar.gz` from GitHub Releases and extract it into Steam's compatibility tools directory:

```bash
mkdir -p ~/.steam/root/compatibilitytools.d
tar -xzf Pisco-0.1-linux-x86_64.tar.gz -C ~/.steam/root/compatibilitytools.d/
```

Restart Steam and select **Pisco** in **Steam Settings -> Compatibility** (or per-game **Properties -> Compatibility**).

### Display Backends (X11/XWayland Default & Opt-In Native Wayland)

Vodka's `ntdll.so` includes dual display backends: **X11 / XWayland is the default** so Steam Overlay (`LD_PRELOAD`) works reliably out of the box. To opt into Vodka's native Wayland backend in `ntdll.so` (also selected automatically when `GAMESCOPE_WAYLAND_DISPLAY` is set, with automatic fallback when `WAYLAND_DISPLAY` is unset), set per-game Steam Launch Options:

```bash
PISCO_ENABLE_WAYLAND=1 %command%
```

(`PROTON_ENABLE_WAYLAND=1` and `VODKA_FORCE_WAYLAND=1` are also supported.) To configure options globally, copy `user_settings.sample.json` to `user_settings.json` inside your installed Pisco directory (legacy `user_settings.py` is also supported).

## Building from Source

**Requirements:** **Go 1.24+** and **Zig 0.17.1+** on the host, and **Docker** or **rootless Podman** (recommended) when running full SteamRT4 SDK container builds.

```bash
git clone --recurse-submodules https://github.com/buntatoes/pisco.git pisco
cd pisco
make install
```

Restart Steam after `make install` finishes. Useful commands:
- `zig build -Doptimize=ReleaseSafe -Dglibc-compat=true && zig build test` — build and test all static Go (`pisco`, `pisco-regress`, `pisco-clean`) and native Zig binaries directly on the host (no container required). Optional flags: `-Dwith-opus=false` (skip `make_blank_ptna` when host `libopus` headers are not installed), `-Dwith-steam-exe=false` (skip cross-compiling Windows PE `steam.exe`), and `-Dwith-go=false` (skip Go control-plane builds).
- `zig-out/bin/pisco-regress` — post-deploy regression gate (runs Go/Zig unit tests across all repos, binary ABI & sync checks, and live timed smoke launches across core verified titles; pass `--all` to test every installed Windows Steam game, or `--list` to inspect discovered libraries).
- `zig-out/bin/pisco-clean` — read-only disk usage audit for Pisco/Vodka/Bitters regenerable caches, temp artifacts, and stale logs (pass `--apply` to clean; `--all-safe` includes build outputs and global caches).
- `make zig` / `make test` — build or test Pisco's Zig targets.
- `make redist` — build a redistributable package in `build/`.
- `make bitters` / `make tonic` / `make module=<name> module` — rebuild individual components.
- `make build_name=Pisco-dev install` or `make unstripped=1 install` — customize tool display name or keep debug symbols.
- Out-of-tree build (`x86_64`): `mkdir ../build && cd ../build && ../pisco/configure.sh --enable-ccache --build-name=Pisco && make` (supports `--container-engine=<docker|podman>` and `--relabel-volumes`). See `make help` for all targets.

## Runtime Configuration

Set options per-game via Launch Options (`OPTION=1 %command%`, `0` to disable) or globally in `user_settings.json`:

| Compat flag | Environment Variable | Description |
| :--- | :--- | :--- |
| `wayland` | `PISCO_ENABLE_WAYLAND` / `PROTON_ENABLE_WAYLAND` | Enable Vodka's native Wayland driver when `WAYLAND_DISPLAY` is set. |
| | `PISCO_NO_HOST_STEAM_RUNTIME` | Disable lowest-priority discovery of local host Steam Play runtime libraries. |
| | `PISCO_STEAM_RUNTIME_LIB_DIR` | Explicitly specify a local host Steam Play runtime library directory. |
| | `PISCO_NO_HOST_GST_PLUGINS` | Do not append host system GStreamer 1.0 plugin paths to `GST_PLUGIN_SYSTEM_PATH_1_0`. |
| | `TONIC_NO_HOST_SPEECH` | Disable Tonic's optional `libspeechd.so.2` probe and force built-in Klatt TTS. |
| | `PISCO_LOG` / `PROTON_LOG` | Write debug log to `$PROTON_LOG_DIR/steam-$APPID.log` (defaults to `$HOME`). |
| | `PROTON_WAIT_ATTACH` / `PROTON_CRASH_REPORT_DIR` | Pause `steam.exe` for debugger attachment, or set crash report output directory. |
| `vodkagfx` | `PROTON_USE_VODKAGFX` | Fall back to Vodka's built-in graphics path instead of Bitters. |
| | `PISCO_FPS_LIMIT` / `BITTERS_MAX_FPS` | OS-sleep frame pacer supporting 240Hz/360Hz/480Hz displays with a **500 FPS default ceiling** (`1`–`500` configurable, `0` or `unlimited` to disable; `PISCO_FPS_LIMIT` forwards to `BITTERS_MAX_FPS` unless explicitly overridden) to prevent runaway 3000+ FPS menu GPU thermal spikes while allowing up to 500 FPS. |
| `nod3d11` / `nod3d10` | `PROTON_NO_D3D11` / `PROTON_NO_D3D10` | Disable `d3d11.dll`, or disable `d3d10.dll`, `d3d10_1.dll`, and `dxgi.dll`. |
| `nofsync` / `noesync` | `PROTON_NO_FSYNC` / `PROTON_NO_ESYNC` | Disable futex (`VODKA_FSYNC`) or eventfd (`VODKA_ESYNC`) synchronization. |
| `gamedrive` | `PROTON_SET_GAME_DRIVE` | Map an `S:` drive to the game's Steam Library. |
| `noopwr` | `VODKA_DISABLE_VULKAN_OPWR` | Disable Vulkan other-process window rendering (helps frame pacing on Wayland in some titles). |
| `nomfdxgiman` | `VODKA_DO_NOT_CREATE_DXGI_DEVICE_MANAGER` | Work around video playback issues involving `IMFDXGIDeviceManager`. |
| `hidenvgpu` | `PROTON_HIDE_NVIDIA_GPU` | Report NVIDIA GPUs as AMD GPUs. |

Additional upstream Proton flags (`HOST_LC_ALL`, `PROTON_DISABLE_NVAPI`, `PROTON_FORCE_LARGE_ADDRESS_AWARE`, `PROTON_HEAP_DELAY_FREE`, `PROTON_OLD_GL_STRING`, `PROTON_USE_XALIA`, `FNA3D_FORCE_DRIVER=D3D11`, `nativevulkanloader`, `cmdlineappend:`) are also supported.

## Documentation & Issue Reporting

- **[Supported Games](docs/SUPPORTED_GAMES.md)** — verified titles and compatibility statuses
- **[Compatibility Architecture](docs/COMPATIBILITY_ARCHITECTURE.md)** — 3-Tier Core + Engine + Direct-Hook architecture & developer guide
- **[Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md)** — Campari, Cask, Decant, and companion repos
- **[Debugging (Linux)](docs/DEBUGGING-LINUX.md)** & **[Debugging (Windows)](docs/DEBUGGING-WINDOWS.md)** — GDB, prefixes, and `compile_commands/`
- **[Controllers](docs/CONTROLLERS.md)** & **[PRIME](docs/PRIME.md)** — gamepad setup and hybrid GPU notes
- **[Vodka Wiki](https://github.com/buntatoes/vodka/wiki)** — Vodka runtime architecture

To report a game issue, [open a GitHub issue](https://github.com/buntatoes/pisco/issues) with the game title & Steam AppID, reproduction steps, hardware/OS/driver details, Pisco version/commit, and optional scrubbed logs (`PISCO_LOG=1 %command%` or `BITTERS_TRACE=1`).

## Licensing & Attribution

- **Pisco Original Code (`SPDX: Apache-2.0`):** All original Pisco Go and Zig components (`go/`, `build.zig`, and `zig/src/`, including inlined **Campari**, **Cask**, and **Decant**) are `Copyright (c) 2026 buntatoes` and licensed under the **Apache License, Version 2.0** ([LICENSE.APACHE-2.0](LICENSE.APACHE-2.0)).
- **Companion Apache-2.0 Submodules (`Copyright (c) 2026 buntatoes`):**
  - **Vodka** (`Vodka/` — `build.zig`, `vodka/`, and inlined **Ouzo** / **Pumpkin**): **Apache License, Version 2.0** (`Vodka/LICENSE`).
  - **Bitters** (`bitters/` — `build.zig`, `src/`, and inlined **Soju** / **Schnapps**): **Apache License, Version 2.0** (`bitters/LICENSE`).
  - **Tonic** (`tonic/` — `build.zig`, `src/`): **Apache License, Version 2.0** (`tonic/LICENSE`).
  - **Coupe** (`coupe/` — `build.zig`, `src/`): **Apache License, Version 2.0** (`coupe/LICENSE`).
  - **Potato** (`potato/` — `build.zig`, `src/`): **Apache License, Version 2.0** (`potato/LICENSE`).
  - **Tumbler** (`tumbler/` — `build.zig`, `src/`): **Apache License, Version 2.0** (`tumbler/LICENSE`), with AV1 patent grants covered by the **Alliance for Open Media Patent License 1.0** (`tumbler/PATENTS.AV1` / `PATENTS.AV1`).
- **Names, Wordmarks & Logos (All Rights Reserved):** The **Pisco** (including `assets/pisco-logo.png`), **Vodka**, **Bitters**, **Tonic**, **Coupe**, **Potato**, and **Tumbler** names, wordmarks, and logos are `Copyright (c) 2026 buntatoes. All rights reserved.` The Apache License 2.0 does not grant trademark rights or permission to use them except as required for reasonable and customary attribution.
- **Upstream Proton Components (`SPDX: BSD-3-Clause`):** Top-level Proton files originally derived from [ValveSoftware/Proton](https://github.com/ValveSoftware/Proton) (`Copyright (c) 2018-2022, Valve Corporation`) remain under their original licenses — see [LICENSE](LICENSE), [LICENSE.proton](LICENSE.proton), and [dist.LICENSE](dist.LICENSE).
- **Kept External & Third-Party Components:** GStreamer (`gstreamer`, `gst-plugins-rs`, `gst-orc`), `libsoup`, `wine-mono`, `wine-gecko`, ICU (`Unicode-3.0`), and bundled open-source fonts (Liberation Fonts, Source Han Sans, Google Noto under SIL Open Font License / `LICENSE.OFL`, and Ume fonts) remain under their respective upstream licenses — see each submodule's `LICENSE` / `COPYING` and [dist.LICENSE](dist.LICENSE).

## Trademarks & Non-Affiliation

- Vulkan, SPIR-V, OpenXR, and the Vulkan logo are trademarks or registered trademarks of The Khronos Group Inc.
- DirectX, Direct3D, DXGI, SAPI, and Windows are trademarks or registered trademarks of Microsoft Corporation.
- Steam, Steam Play, SteamVR, and Proton are trademarks or registered trademarks of Valve Corporation.
- AV1 is a trademark of the Alliance for Open Media. `dav1d` is a project of VideoLAN. GStreamer is a project of the GStreamer community.
- AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc. NVIDIA and GeForce are trademarks of NVIDIA Corporation. Intel and Arc are trademarks of Intel Corporation. Metric-compatible font families bundled under the SIL Open Font License are independent open fonts and are not affiliated with proprietary font vendors. All other trademarks and product names are the property of their respective owners.
- Pisco is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by Valve Corporation, Microsoft Corporation, The Khronos Group Inc., the Alliance for Open Media, VideoLAN, the GStreamer project, Adobe Inc., Red Hat, Inc., Google LLC, Advanced Micro Devices, Inc., NVIDIA Corporation, or Intel Corporation.
