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
> **Developer's Note:** This project is in heavy development, things may break constantly, also keep in mind this is a solo dev'd project until more contribution occurs. AI was used throughout this project for coding/development.

> [!WARNING]
> **Early Alpha:** Targets **FreeBSD `x86_64`** for both Windows titles (64-bit and 32-bit/WoW64) and native Linux Steam games via the FreeBSD Linuxulator, alongside Linux `x86_64` host support for Windows titles. Tested primarily on AMD GPUs; NVIDIA and Intel paths are experimental. Running anti-cheat multiplayer games is at your own risk.

## Overview

Pisco pairs a native H launcher and Linuxulator runtime layer with companion runtimes and graphics libraries built from scratch (zero legacy Wine or Proton C code):

- **Pisco:** Steam Play launcher, regression runner, cleanup tool, and FreeBSD Linuxulator shims (`libpdev` and `lxshim`) for native Linux games.
- **[Shochu](https://github.com/buntatoes/shochu):** Windows/NT compatibility runtime built from scratch in H and Assembly.
- **[Bitters](https://github.com/buntatoes/bitters):** Direct3D 8–12 and DXGI translation layer built from scratch targeting Vulkan.
- **[Tonic](https://github.com/buntatoes/tonic):** Windows SAPI 5 speech synthesis and recognition runtime built from scratch in H.
- **[Coupe](https://github.com/buntatoes/coupe):** Geometry and vector math library built from scratch in H.
- **[Potato](https://github.com/buntatoes/potato) & [Tumbler](https://github.com/buntatoes/tumbler):** OpenXR bridge and AV1 decoder libraries built from scratch.

## Getting Started

Download a release from [GitHub Releases](https://github.com/buntatoes/pisco/releases), extract it into Steam's compatibility tools folder (`compatibilitytools.d`), restart Steam, and select **Pisco** (Windows titles) or **Pisco Linux Runtime** (native Linux titles on FreeBSD).

See [pisco.lol](https://pisco.lol), the [Pisco Wiki](https://github.com/buntatoes/pisco/wiki), [Supported Games](docs/SUPPORTED_GAMES.md), and the [Changelog](CHANGELOG.md) for setup guides, build instructions, launch flags, and game status.

## Licensing

- **Code:** Original Pisco, Shochu, Bitters, Tonic, Coupe, Potato, and Tumbler code is licensed under [BSD-3-Clause](LICENSE.BSD-3-Clause) (`Copyright (c) 2026 buntatoes`; Tumbler includes `PATENTS.AV1`; legacy build scripts retain [LICENSE.proton](LICENSE.proton) and [dist.LICENSE](dist.LICENSE)). See [LICENSE](LICENSE) for full notices.
- **Trademarks:** Pisco, Shochu, Bitters, Tonic, Coupe, Potato, Tumbler, and Scotch names and logos are `Copyright (c) 2026 buntatoes. All rights reserved.` FreeBSD® is a registered trademark of The FreeBSD Foundation. Linux® is the registered trademark of Linus Torvalds in the U.S. and other countries (Tux penguin originally created by Larry Ewing). Steam, Proton, Windows, Vulkan, OpenXR, DirectX, AV1, and other third-party names belong to their respective owners. Pisco is an independent project with no affiliation or endorsement.
