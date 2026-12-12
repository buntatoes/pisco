<p align="center">
  <img src="assets/pisco-logo.png" alt="Pisco Logo" width="128" />
</p>

<h1 align="center">Pisco</h1>

<p align="center">
  <strong>Early-alpha Linux / FreeBSD Steam Play compatibility tool built from scratch in H, Zig, and Assembly.</strong>
</p>

<p align="center">
  <a href="https://github.com/buntatoes/vodka"><img alt="Runtime: Vodka" src="assets/badges/runtime-vodka.svg" /></a>
  <img alt="Tooling: Zig" src="assets/badges/tooling-zig.svg" />
  <img alt="Platform: Steam Play" src="assets/badges/platform-steam-play.svg" />
  <img alt="Wayland: Native" src="assets/badges/wayland-native.svg" />
  <img alt="OS: Linux" src="assets/badges/os-linux.svg" />
  <img alt="OS: FreeBSD" src="assets/badges/os-freebsd.svg" />
</p>

> [!NOTE]
> **Developer's Note:** This project is in heavy development, things may break constantly, also keep in mind this is a solo dev'd project until more contribution occurs. Also note; i personally designed this project and bounced ideas off of AI, which assisted in its development.

> [!WARNING]
> **Steam Play Only & Early Alpha (`Pisco_unstable`):** Targets Linux `x86_64` (`x86_64_v2` / `glibc 2.31`, Win64 & WoW64). Tested primarily on AMD RADV; NVIDIA and Intel paths are experimental. Running anti-cheat multiplayer games is strictly at your own risk.

## Stack

| Component | Language | Role | License |
| :--- | :--- | :--- | :--- |
| **Pisco** (`h/`, `zig/src/`) | H / Zig | Native H launcher (`pisco`), regression gate (`pisco-regress`), cleanup CLI (`pisco-clean`), and Zig PE/prefix & Campari/Cask/Decant tools | `BSD-3-Clause` |
| **[Vodka](https://github.com/buntatoes/vodka)** (`Vodka/`) | Zig / Asm / H | Windows/NT runtime (PE64/WoW64, X11/Wayland, PipeWire/ALSA, Vulkan WSI) | `BSD-3-Clause` |
| **[Bitters](https://github.com/buntatoes/bitters)** (`bitters/`) | Zig / H | Direct3D 8–12 & DXGI -> Vulkan 1.3/1.4 layer with built-in shader compilers | `BSD-3-Clause` |
| **[Tonic](https://github.com/buntatoes/tonic)** (`tonic/`) | H | SAPI 5 (`sapi.dll`) Klatt formant TTS, finite-grammar MFCC/DTW ASR, host `speechd` bridge | `BSD-3-Clause` |
| **[Coupe](https://github.com/buntatoes/coupe)** (`coupe/`) | H | Geometry & 2D/3D/4D math library (`libgraphene-1.0` C-ABI drop-in) | `BSD-3-Clause` |
| **[Potato](https://github.com/buntatoes/potato)** (`potato/`) | Zig | OpenXR 1.1 loader (`libopenxr_loader.so`) & Windows<->Linux XR bridge | `BSD-3-Clause` |
| **[Tumbler](https://github.com/buntatoes/tumbler)** (`tumbler/`) | Zig / Asm | AV1 decoder (`libdav1d` v7 C-ABI drop-in) | `BSD-3-Clause` + `PATENTS.AV1` |

- **3-Tier Compatibility (`Game -> Engine -> Core`):** Enforced across Pisco, Vodka, Bitters, and Tonic by `pisco-regress` ([docs/COMPATIBILITY_ARCHITECTURE.md](docs/COMPATIBILITY_ARCHITECTURE.md)).
- **Game Compatibility:** See [docs/SUPPORTED_GAMES.md](docs/SUPPORTED_GAMES.md) and [buntatoes.dev](https://buntatoes.dev) for current title status and notes.

## Quick Start

Extract a release tarball from [GitHub Releases](https://github.com/buntatoes/pisco/releases) into Steam's compatibility tools folder, restart Steam, and select **Pisco**:

```bash
mkdir -p ~/.steam/root/compatibilitytools.d
tar -xzf Pisco-<version>-linux-x86_64.tar.gz -C ~/.steam/root/compatibilitytools.d/
```

Common launch flags (`OPTION=1 %command%` or [user_settings.sample.json](user_settings.sample.json)): `PISCO_ENABLE_WAYLAND=1`, `PISCO_LOG=1`, `PISCO_FPS_LIMIT`, `PROTON_USE_VODKAGFX=1`, `TONIC_NO_HOST_SPEECH=1`. See the [Pisco Wiki](https://github.com/buntatoes/pisco/wiki) for all flags.

## Building & Testing

Requires **H (`hlc`)**, **Zig 0.17.1+**, and **Docker/Podman** for full SteamRT4 container builds:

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

- **Docs:** [Changelog](CHANGELOG.md) · [Releases](https://github.com/buntatoes/pisco/releases) · [Supported Games](docs/SUPPORTED_GAMES.md) · [Compatibility Architecture](docs/COMPATIBILITY_ARCHITECTURE.md) · [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) · [Debugging (Linux)](docs/DEBUGGING-LINUX.md) · [Debugging (Windows)](docs/DEBUGGING-WINDOWS.md) · [Controllers](docs/CONTROLLERS.md) · [PRIME](docs/PRIME.md) · [Wiki](https://github.com/buntatoes/pisco/wiki)
- **Licenses:** Original Pisco, Vodka, Bitters, Tonic, Coupe, Potato, and Tumbler code is `BSD-3-Clause` (`Copyright (c) 2026 buntatoes`; [LICENSE.BSD-3-Clause](LICENSE.BSD-3-Clause)). Upstream Proton-derived build scripts remain `BSD-3-Clause` ([LICENSE.proton](LICENSE.proton), [dist.LICENSE](dist.LICENSE)). External submodules retain their upstream licenses.
- **Trademarks:** Pisco, Vodka, Bitters, Tonic, Coupe, Potato, Tumbler, and Scotch names/logos are `Copyright (c) 2026 buntatoes. All rights reserved.` Linux® is the registered trademark of Linus Torvalds in the U.S. and other countries (Tux penguin originally created by Larry Ewing). FreeBSD® and the FreeBSD Logo are registered trademarks of The FreeBSD Foundation. Independent open-source project; not affiliated with or endorsed by Valve, Microsoft, Khronos, AMD, NVIDIA, Intel, The Linux Foundation, The FreeBSD Foundation, or upstream projects.
