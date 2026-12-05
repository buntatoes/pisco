<p align="center">
  <img src="assets/pisco-logo.png" alt="Pisco Logo" width="128" />
</p>

<h1 align="center">Pisco</h1>

<p align="center">
  <strong>Early-alpha Linux / Steam Play compatibility tool pairing a static Go launcher with a from-scratch Apache-2.0 polyglot runtime stack.</strong>
</p>

<p align="center">
  <a href="https://github.com/buntatoes/vodka"><img alt="Runtime: Vodka" src="assets/badges/runtime-vodka.svg" /></a>
  <img alt="Tooling: Zig" src="assets/badges/tooling-zig.svg" />
  <img alt="Platform: Steam Play" src="assets/badges/platform-steam-play.svg" />
  <img alt="Wayland: Native" src="assets/badges/wayland-native.svg" />
</p>

> [!NOTE]
> **Developer's Note:** I am currently in college for Computer Science and learning programming, with an understanding of the core concepts behind low-level languages and other programming languages. I personally designed this project and bounced ideas off of AI (Google Gemini / Antigravity), which assisted in its development.

> [!WARNING]
> **Steam Play Only & Early Alpha (`Pisco_unstable`):** Targets Linux `x86_64` (`x86_64_v2` / `glibc 2.31`, Win64 & WoW64). Tested primarily on AMD RADV; NVIDIA and Intel paths are experimental. Running anti-cheat multiplayer games is strictly at your own risk.

## Stack

| Component | Language | Role | License |
| :--- | :--- | :--- | :--- |
| **Pisco** (`go/`, `v/`, `zig/src/`) | Go / V / Zig | Launcher (`pisco`), regression gate (`pisco-regress`), V cleanup CLI (`pisco-clean`), PE/prefix & Campari/Cask/Decant tools | `Apache-2.0` |
| **[Vodka](https://github.com/buntatoes/vodka)** (`Vodka/`) | Zig / Asm | Windows/NT runtime (PE64/WoW64, X11/Wayland, PipeWire/ALSA, Vulkan WSI) | `Apache-2.0` |
| **[Bitters](https://github.com/buntatoes/bitters)** (`bitters/`) | Zig | Direct3D 8–12 & DXGI -> Vulkan 1.3/1.4 layer with built-in shader compilers | `Apache-2.0` |
| **[Tonic](https://github.com/buntatoes/tonic)** (`tonic/`) | D (`-betterC`) | SAPI 5 (`sapi.dll`) Klatt formant TTS, finite-grammar MFCC/DTW ASR, host `speechd` bridge | `Apache-2.0` |
| **[Coupe](https://github.com/buntatoes/coupe)** (`coupe/`) | V | Geometry & 2D/3D/4D math library (`libgraphene-1.0` C-ABI drop-in) | `Apache-2.0` |
| **[Potato](https://github.com/buntatoes/potato)** (`potato/`) | Zig | OpenXR 1.1 loader (`libopenxr_loader.so`) & Windows<->Linux XR bridge | `Apache-2.0` |
| **[Tumbler](https://github.com/buntatoes/tumbler)** (`tumbler/`) | Zig | AV1 decoder (`libdav1d` v7 C-ABI drop-in) | `Apache-2.0` + `PATENTS.AV1` |

- **3-Tier Compatibility (`Game -> Engine -> Core`):** Enforced across Pisco, Vodka, Bitters, and Tonic by `pisco-regress` ([docs/COMPATIBILITY_ARCHITECTURE.md](docs/COMPATIBILITY_ARCHITECTURE.md)).
- **Supported Games:** Playable: **9 Kings**, **Balatro** · In progress: **Deep Rock Galactic**, **Phasmophobia**, **DARK SOULS III** — see [docs/SUPPORTED_GAMES.md](docs/SUPPORTED_GAMES.md) and [buntatoes.dev](https://buntatoes.dev).

## Quick Start

Extract a release tarball from [GitHub Releases](https://github.com/buntatoes/pisco/releases) into Steam's compatibility tools folder, restart Steam, and select **Pisco**:

```bash
mkdir -p ~/.steam/root/compatibilitytools.d
tar -xzf Pisco-0.1-linux-x86_64.tar.gz -C ~/.steam/root/compatibilitytools.d/
```

Common launch flags (`OPTION=1 %command%` or [user_settings.sample.json](user_settings.sample.json)): `PISCO_ENABLE_WAYLAND=1`, `PISCO_LOG=1`, `PISCO_FPS_LIMIT`, `PROTON_USE_VODKAGFX=1`, `TONIC_NO_HOST_SPEECH=1`. See the [Pisco Wiki](https://github.com/buntatoes/pisco/wiki) for all flags.

## Building & Testing

Requires **Go 1.24+**, **Zig 0.17.1+**, **LDC2** (Tonic), **V 0.5+** (Coupe), and **Docker/Podman** for full SteamRT4 container builds:

```bash
git clone --recurse-submodules https://github.com/buntatoes/pisco.git pisco
cd pisco && make install
```

Host build & regression checks (no container required):

```bash
zig build -Doptimize=ReleaseSafe -Dglibc-compat=true && zig build test
zig-out/bin/pisco-regress -skip-live
```

## Docs & Licensing

- **Docs:** [Supported Games](docs/SUPPORTED_GAMES.md) · [Compatibility Architecture](docs/COMPATIBILITY_ARCHITECTURE.md) · [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) · [Debugging (Linux)](docs/DEBUGGING-LINUX.md) · [Debugging (Windows)](docs/DEBUGGING-WINDOWS.md) · [Controllers](docs/CONTROLLERS.md) · [PRIME](docs/PRIME.md) · [Wiki](https://github.com/buntatoes/pisco/wiki)
- **Licenses:** Original Pisco and companion submodule code is `Apache-2.0` (`Copyright (c) 2026 buntatoes`; [LICENSE.APACHE-2.0](LICENSE.APACHE-2.0)). Upstream Proton-derived files remain `BSD-3-Clause` ([LICENSE.proton](LICENSE.proton), [dist.LICENSE](dist.LICENSE)). External submodules retain their upstream licenses.
- **Trademarks:** Pisco, Vodka, Bitters, Tonic, Coupe, Potato, Tumbler, and Scotch names/logos are `Copyright (c) 2026 buntatoes. All rights reserved.` Independent open-source project; not affiliated with Valve, Microsoft, Khronos, AMD, NVIDIA, Intel, or upstream projects.
