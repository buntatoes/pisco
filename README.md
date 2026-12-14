<p align="center">
  <img src="assets/pisco-logo.png" alt="Pisco Logo" width="128" />
</p>

<h1 align="center">Pisco</h1>

<p align="center">
  <strong>Steam Play compatibility tool built in H for running Windows and native Linux games on FreeBSD.</strong>
</p>

<p align="center">
  <a href="https://github.com/buntatoes/shochu"><img alt="Runtime: Shochu" src="assets/badges/runtime-shochu.svg" /></a>
  <img alt="Tooling: Zig" src="assets/badges/tooling-zig.svg" />
  <img alt="Platform: Steam Play" src="assets/badges/platform-steam-play.svg" />
  <img alt="Wayland: Native" src="assets/badges/wayland-native.svg" />
  <img alt="OS: FreeBSD" src="assets/badges/os-freebsd.svg" />
  <img alt="OS: Linux" src="assets/badges/os-linux.svg" />
</p>

> [!NOTE]
> **Developer's Note:** Pisco is a solo project in active development, so expect frequent changes and rough edges. AI was used throughout this project. 

> [!WARNING]
> **Early Alpha:** Targets **FreeBSD `x86_64`** for Windows games (64-bit and 32-bit) and native Linux Steam games via the Linuxulator. Tested primarily on AMD GPUs; NVIDIA and Intel support is experimental. Running anti-cheat multiplayer games is at your own risk.

## Overview

Pisco pairs a Steam Play launcher and Linuxulator runtime with companion libraries built from scratch (no legacy Wine or Proton C code):

- **Pisco:** Steam Play launcher, regression runner, cleanup tool, and FreeBSD Linuxulator runtime.
- **[Shochu](https://github.com/buntatoes/shochu):** Windows compatibility runtime.
- **[Bitters](https://github.com/buntatoes/bitters):** Direct3D 8–12 and DXGI translation layer targeting Vulkan.
- **[Tonic](https://github.com/buntatoes/tonic):** Windows SAPI 5 speech synthesis and recognition runtime.
- **[Coupe](https://github.com/buntatoes/coupe):** Geometry and vector math library.
- **[Potato](https://github.com/buntatoes/potato) & [Tumbler](https://github.com/buntatoes/tumbler):** OpenXR bridge and AV1 decoder libraries.

## Getting Started

1. Download a release from [GitHub Releases](https://github.com/buntatoes/pisco/releases) and extract it into Steam's `compatibilitytools.d` folder.
2. Restart Steam and select **Pisco** (for Windows games) or **Pisco Linux Runtime** (for native Linux games on FreeBSD).

To build the control plane and tools from source (requires `hlc` and Zig):

```sh
git clone --recurse-submodules https://github.com/buntatoes/pisco.git
cd pisco
zig build -Doptimize=ReleaseSafe
```

## Documentation

- [pisco.lol](https://pisco.lol) — Project site and compatibility tracker
- [Pisco Wiki](https://github.com/buntatoes/pisco/wiki) — Setup, build instructions, Wayland, and runtime flags
- [Supported Games](docs/SUPPORTED_GAMES.md) — Current game compatibility status
- [Compatibility Architecture](docs/COMPATIBILITY_ARCHITECTURE.md) — 3-tier `Game -> Engine -> Core` design
- [Changelog](CHANGELOG.md) — Release and development history

## Licensing

- **Code:** Original Pisco, Shochu, Bitters, Tonic, Coupe, Potato, and Tumbler code is licensed under [BSD-3-Clause](LICENSE.BSD-3-Clause) (`Copyright (c) 2026 buntatoes`; Tumbler includes `PATENTS.AV1`; upstream Proton-derived build scripts retain [LICENSE.proton](LICENSE.proton) and [dist.LICENSE](dist.LICENSE)). See [LICENSE](LICENSE) for full notices.
- **Trademarks:** Pisco, Shochu, Bitters, Tonic, Coupe, Potato, Tumbler, and Scotch names and logos are `Copyright (c) 2026 buntatoes. All rights reserved.` FreeBSD® is a registered trademark of The FreeBSD Foundation. Linux® is the registered trademark of Linus Torvalds in the U.S. and other countries. Steam, Proton, Windows, Vulkan, OpenXR, DirectX, AV1, and other third-party names belong to their respective owners. Pisco is an independent project with no affiliation or endorsement.
