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

**Pisco** is an early-alpha Linux / Steam Play compatibility tool derived from Valve's [Proton](https://github.com/ValveSoftware/Proton) (`proton_stable` base), pairing a static **Go** launcher and CLI suite with a from-scratch **Zig & Assembly** **Apache-2.0** runtime stack.

> [!IMPORTANT]
> **Early-Alpha Status & Community Contributions (`Pisco_unstable`):** Pisco targets **Linux `x86_64`** (running 64-bit `x86_64` and 32-bit `i386`/WoW64 Windows titles) with portable **`x86_64_v2` / `glibc 2.31`** builds and runtime AVX2/FMA dispatch. Hardware verification currently targets **AMD Ryzen + Radeon RX 7900 XT (Mesa RADV)**; **NVIDIA** (GTX 1000–RTX 5000, proprietary & Mesa NVK) and **Intel** (Gen9.5–Arc/Xe3, Mesa ANV) paths are experimental.
>
> **I don't have the money to test every game or buy games I don't already own**, so any community contributions—compatibility testing, hardware/game reports, logs, fixes, and pull requests—are very welcome!

> [!WARNING]
> **Steam Play Only:** Pisco is designed exclusively as a **Steam Play compatibility tool** invoked by Steam. Standalone or third-party launcher usage outside Steam is not supported.

> [!CAUTION]
> **Anti-Cheat & Online Multiplayer — Use at Your Own Risk:** Running anti-cheat-protected online games (VAC, Easy Anti-Cheat, BattlEye, etc.) through Pisco is strictly at your own risk. Publishers or anti-cheat operators may flag, kick, or ban accounts using unofficial runtimes—do not test experimental builds on primary accounts.

## Supported Games

- **Playable:** **9 Kings**, **Balatro**
- **In Progress:** **Deep Rock Galactic**, **Phasmophobia**, **Kletka**, **Hunt: Showdown**, **Lethal Company**

See **[docs/SUPPORTED_GAMES.md](docs/SUPPORTED_GAMES.md)** or the searchable tracker at **[buntatoes.dev](https://buntatoes.dev)** for full statuses and planned roadmap titles.

## The Pisco Stack

| Component | Role | License |
| :--- | :--- | :--- |
| **Pisco** (`go/`, `zig/src/`) | Static Go launcher (`pisco`), regression gate (`pisco-regress`), cleanup CLI (`pisco-clean`), Zig PE/prefix tools, and **Campari** / **Cask** / **Decant** scaffolds ([docs/INLINED_SUBSYSTEMS.md](docs/INLINED_SUBSYSTEMS.md)) | `Apache-2.0` |
| **[Vodka](https://github.com/buntatoes/vodka)** (`Vodka/`) | Zig & Assembly Windows/NT runtime (PE64/WoW64, X11/XWayland + opt-in Wayland, PipeWire/ALSA audio, Vulkan 1.4 WSI) | `Apache-2.0` |
| **[Bitters](https://github.com/buntatoes/bitters)** (`bitters/`) | Direct3D 8–12 & DXGI → Vulkan 1.3/1.4 layer with built-in DXIL/DXBC/DXSO → SPIR-V 1.6 compilers | `Apache-2.0` |
| **[Tonic](https://github.com/buntatoes/tonic)** (`tonic/`) | Zig SAPI 5 (`sapi.dll`) Klatt formant TTS & finite-grammar MFCC/DTW ASR | `Apache-2.0` |
| **[Coupe](https://github.com/buntatoes/coupe)** (`coupe/`) | Zig SIMD geometry/math library (`libgraphene-1.0` C-ABI parity) | `Apache-2.0` |
| **[Potato](https://github.com/buntatoes/potato)** (`potato/`) | Zig OpenXR 1.1 loader (`libopenxr_loader.so`) & Windows↔Linux XR bridge | `Apache-2.0` |
| **[Tumbler](https://github.com/buntatoes/tumbler)** (`tumbler/`) | Zig AV1 decoder (`libdav1d` v7 C-ABI drop-in) | `Apache-2.0` + `PATENTS.AV1` |
| **Scotch** *(deferred)* | Dormant architecture spec for a future Zig/AArch64 x86→ARM64 binary translator (inactive on `x86_64`) | `Apache-2.0` |

## Architecture, Hardware & Distros

- **Zero Python or C/C++ in Pisco Core:** Static Go (`CGO_ENABLED=0`) control-plane binaries paired with a native Zig & Assembly runtime.
- **3-Tier Layered Compatibility (`Game -> Engine -> Core`):** Pure spec behavior in Tier 1 Core, shared engine defaults/hooks in Tier 2 (`unity`, `ue4`, `ue5`, `sdl_love`, `generic`), and isolated per-game modules in Tier 3 mirrored across Pisco, Vodka, Bitters, and Tonic—enforced by `pisco-regress`. See **[docs/COMPATIBILITY_ARCHITECTURE.md](docs/COMPATIBILITY_ARCHITECTURE.md)**.
- **Multi-Distro & Hardware:** Supports **Arch/Manjaro**, **Ubuntu/Pop!_OS**, **Debian**, **Fedora**, **openSUSE**, and standalone **Solus Linux** (stateless paths, multilib/ICD discovery, LSI). Covers Intel 7th Gen+ and AMD Ryzen/FX CPUs, ReBAR diagnostics, hybrid PRIME offload ([docs/PRIME.md](docs/PRIME.md)), and `evdev` controllers ([docs/CONTROLLERS.md](docs/CONTROLLERS.md)).
- **Clean Media & Host Interop:** Ships only royalty-free GStreamer plugins and open-source fonts (no patented codecs or proprietary Steam client/SDK files), with optional lowest-priority discovery of local host GStreamer plugins and host Steam runtime libraries.

## Quick Start

Download `Pisco-<version>-linux-x86_64.tar.gz` from [GitHub Releases](https://github.com/buntatoes/pisco/releases) and extract into Steam's compatibility tools directory:

```bash
mkdir -p ~/.steam/root/compatibilitytools.d
tar -xzf Pisco-0.1-linux-x86_64.tar.gz -C ~/.steam/root/compatibilitytools.d/
```

Restart Steam and select **Pisco** in **Steam Settings → Compatibility** (or per-game **Properties → Compatibility**).

**Runtime Options:** X11/XWayland is the default (for reliable Steam Overlay support). Pass options per-game in Steam Launch Options (`OPTION=1 %command%`) or copy [user_settings.sample.json](user_settings.sample.json) to `user_settings.json` in your Pisco directory:
- `PISCO_ENABLE_WAYLAND=1` — opt into Vodka's native Wayland backend (auto-enabled under Gamescope).
- `PISCO_LOG=1` — write debug logs to `$PROTON_LOG_DIR/steam-$APPID.log` (defaults to `$HOME`).
- `PISCO_FPS_LIMIT` / `BITTERS_MAX_FPS` — frame pacer (`1`–`500`, default `500`; `0` or `unlimited` to disable).
- `PROTON_USE_VODKAGFX=1` — fall back to Vodka's built-in graphics path instead of Bitters.

See the **[Pisco Wiki](https://github.com/buntatoes/pisco/wiki)** for the full list of compatibility flags (`PISCO_NO_HOST_*`, `TONIC_NO_HOST_SPEECH`, `PROTON_NO_FSYNC`/`ESYNC`, `PROTON_HIDE_NVIDIA_GPU`, etc.).

## Building from Source

**Requirements:** **Go 1.24+**, **Zig 0.17.1+**, and **Docker** or **rootless Podman** (recommended) for SteamRT4 container builds.

```bash
git clone --recurse-submodules https://github.com/buntatoes/pisco.git pisco
cd pisco && make install
```

Restart Steam after `make install`. Key commands:
- `zig build -Doptimize=ReleaseSafe -Dglibc-compat=true && zig build test` — host build & test (no container needed).
- `zig-out/bin/pisco-regress` — cross-repo unit/contract tests, parity/ABI checks, and core smoke launches (`--all`, `--list`).
- `zig-out/bin/pisco-clean` — audit/clean regenerable caches and stale logs (`--apply`, `--all-safe`).
- `make redist` / `make help` — release tarballs, single-module rebuilds (`make bitters`, `make tonic`), and out-of-tree `configure.sh` builds.

## Documentation & Contributing

- **Docs:** [Supported Games](docs/SUPPORTED_GAMES.md) · [buntatoes.dev](https://buntatoes.dev) · [Compatibility Architecture](docs/COMPATIBILITY_ARCHITECTURE.md) · [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) · [Debugging (Linux)](docs/DEBUGGING-LINUX.md) · [Debugging (Windows)](docs/DEBUGGING-WINDOWS.md) · [Controllers](docs/CONTROLLERS.md) · [PRIME](docs/PRIME.md)
- **Wikis:** [Pisco Wiki](https://github.com/buntatoes/pisco/wiki) · [Vodka Wiki](https://github.com/buntatoes/vodka/wiki) · [Tonic Wiki](https://github.com/buntatoes/tonic/wiki)
- **Contributing:** PRs, NVIDIA/Intel hardware tests, and game compatibility reports are welcome! Read [docs/COMPATIBILITY_ARCHITECTURE.md](docs/COMPATIBILITY_ARCHITECTURE.md) before submitting code, or [open an issue](https://github.com/buntatoes/pisco/issues) with the game title & Steam AppID, steps to reproduce, hardware/OS/driver info, Pisco version/commit, and optional scrubbed logs (`PISCO_LOG=1 %command%` or `BITTERS_TRACE=1`).

## Licensing & Attribution

- **Pisco Original Code (`Apache-2.0`):** `go/`, `build.zig`, and `zig/src/` (including **Campari**, **Cask**, **Decant**) — `Copyright (c) 2026 buntatoes` ([LICENSE.APACHE-2.0](LICENSE.APACHE-2.0)).
- **Companion Submodules (`Apache-2.0`):** **Vodka** (`Vodka/LICENSE`), **Bitters** (`bitters/LICENSE`), **Tonic** (`tonic/LICENSE`), **Coupe** (`coupe/LICENSE`), **Potato** (`potato/LICENSE`), and **Tumbler** (`tumbler/LICENSE`, plus Alliance for Open Media Patent License 1.0 in `tumbler/PATENTS.AV1`) — `Copyright (c) 2026 buntatoes`.
- **Names, Wordmarks & Logos (All Rights Reserved):** The **Pisco** (`assets/pisco-logo.png`), **Vodka**, **Bitters**, **Tonic**, **Coupe**, **Potato**, **Tumbler**, and **Scotch** names, wordmarks, and logos are `Copyright (c) 2026 buntatoes. All rights reserved.` Apache-2.0 grants no trademark rights beyond customary attribution.
- **Upstream Proton (`BSD-3-Clause`):** Files derived from [ValveSoftware/Proton](https://github.com/ValveSoftware/Proton) (`Copyright (c) 2018-2022, Valve Corporation`) remain under their original licenses ([LICENSE](LICENSE), [LICENSE.proton](LICENSE.proton), [dist.LICENSE](dist.LICENSE)).
- **External Components:** GStreamer (`gstreamer`, `gst-plugins-rs`, `gst-orc`), `libsoup`, `wine-mono`, `wine-gecko`, ICU (`Unicode-3.0`), and bundled open-source fonts (Liberation, Source Han Sans, Google Noto under SIL OFL, Ume) remain under their upstream licenses (see each submodule's `LICENSE`/`COPYING` and [dist.LICENSE](dist.LICENSE)).

## Trademarks & Non-Affiliation

Vulkan, SPIR-V, OpenXR, and the Vulkan logo are trademarks of The Khronos Group Inc. DirectX, Direct3D, DXGI, SAPI, and Windows are trademarks of Microsoft Corporation. Steam, Steam Play, SteamVR, and Proton are trademarks of Valve Corporation. AV1 is a trademark of the Alliance for Open Media; `dav1d` is a VideoLAN project; GStreamer is a GStreamer community project. AMD, Radeon, and Ryzen are trademarks of Advanced Micro Devices, Inc.; NVIDIA and GeForce are trademarks of NVIDIA Corporation; Intel and Arc are trademarks of Intel Corporation. Bundled SIL Open Font License fonts are independent open fonts unaffiliated with proprietary font vendors. All other trademarks belong to their respective owners.

Pisco is an independent open-source project by `buntatoes` and is not affiliated with, endorsed by, or sponsored by Valve Corporation, Microsoft Corporation, The Khronos Group Inc., the Alliance for Open Media, VideoLAN, the GStreamer project, Adobe Inc., Red Hat, Inc., Google LLC, Advanced Micro Devices, Inc., NVIDIA Corporation, or Intel Corporation.
