<p align="center">
  <img src="assets/pisco-logo.png" alt="Pisco Logo" width="128" />
</p>

<h1 align="center">Pisco</h1>

<p align="center">
  <strong>Clean-room FreeBSD and Linux compatibility runtime built from scratch in H and Assembly for Windows and native Linux Steam games.</strong>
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
> **FreeBSD Primary Target & Early Alpha (`Pisco_unstable`):** Pisco's primary target is **FreeBSD `x86_64`**, supporting both **Windows games** (Win64 & WoW64 via Shochu, Bitters, and Tonic) and **native Linux Steam games** (via **Pisco Linux Runtime** on the FreeBSD Linuxulator), alongside Linux `x86_64` host support for Windows titles. Tested primarily on AMD RADV/RadeonSI; NVIDIA and Intel paths are experimental. Running anti-cheat multiplayer games is strictly at your own risk.

## Compatibility Pillars

1. **Windows-to-FreeBSD / Linux (`Pisco`):** Runs 64-bit (`x86_64`) and 32-bit (`i386` / WoW64) Windows games through **[Shochu](https://github.com/buntatoes/shochu)** (Win32/NT/PE runtime, X11/Wayland WSI, WASAPI audio, and `evdev` gamepad/controller input), **[Bitters](https://github.com/buntatoes/bitters)** (DXGI & Direct3D 8–12 + HLSL/DXBC/DXIL/DXSO to Vulkan 1.3/1.4), and **[Tonic](https://github.com/buntatoes/tonic)** (SAPI 5 speech TTS/ASR). On FreeBSD, Windows launches strip Linux `LD_PRELOAD`, Linux `LD_LIBRARY_PATH`, and `LSU_*` variables to keep FreeBSD and Windows workloads isolated.
2. **Linux-to-FreeBSD (`Pisco Linux Runtime` / `pisco 0.1-linux`):** Runs native Linux Steam games (`x86_64` and `i386` ELFs and shell launchers) directly through Pisco on the FreeBSD Linuxulator (`compatibilitytool_linux.vdf`). Provides `compat.prefix_lock` concurrency protection, `LSU_*` environment reclamation, ordered `LD_LIBRARY_PATH` and session library pinning (such as `PISCO_LINUX_PIN_PANGO=1`), PulseAudio socket detection with OSS/ALSA fallback, **`libpisco_lxshim.so`** (clean-room H `LD_PRELOAD` DRM sysfs/auth and `epoll_ctl` compatibility layer, `PISCO_NO_LXSHIM=1`), and **`libpdev.so.1`** (clean-room H device enumeration library providing `libudev.so.1` and `libudev.so.0` compatibility aliases, `PISCO_NO_LXPDEV=1`), with zero `ptrace` attachment or game-binary injection.

## Stack

| Component | Language | Role | License |
| :--- | :--- | :--- | :--- |
| **Pisco** (`h/`, temporary `zig/src/`) | H (temporary Zig build/helpers) | Native H launcher (`pisco` for Windows & Linux targets), `pisco-regress`, `pisco-clean`, Linuxulator shims (`libpisco_lxshim.so`, `libpdev.so.1`), and temporary Zig PE/prefix & Campari/Cask/Decant tools | `BSD-3-Clause` |
| **[Shochu](https://github.com/buntatoes/shochu)** (`Shochu/`) | H / Asm | Windows/NT runtime (PE64/WoW64, X11/Wayland, PipeWire/ALSA, Vulkan WSI, `evdev` gamepad input) | `BSD-3-Clause` |
| **[Bitters](https://github.com/buntatoes/bitters)** (`bitters/`) | Zig / H | Direct3D 8–12 & DXGI -> Vulkan 1.3/1.4 layer with built-in shader compilers | `BSD-3-Clause` |
| **[Tonic](https://github.com/buntatoes/tonic)** (`tonic/`) | H | SAPI 5 (`sapi.dll`) Klatt formant TTS, finite-grammar MFCC/DTW ASR, host `speechd` bridge | `BSD-3-Clause` |
| **[Coupe](https://github.com/buntatoes/coupe)** (`coupe/`) | H | Geometry & 2D/3D/4D math library (`libgraphene-1.0` C-ABI drop-in) | `BSD-3-Clause` |
| **[Potato](https://github.com/buntatoes/potato)** (`potato/`) | Zig / Asm | OpenXR 1.1 loader (`libopenxr_loader.so`) & Windows<->FreeBSD/Linux XR bridge | `BSD-3-Clause` |
| **[Tumbler](https://github.com/buntatoes/tumbler)** (`tumbler/`) | Zig / Asm | AV1 decoder (`libdav1d` v7 C-ABI drop-in) | `BSD-3-Clause` + `PATENTS.AV1` |

- **3-Tier Compatibility (`Game -> Engine -> Core`):** Enforced across Pisco, Shochu, Bitters, and Tonic by `pisco-regress` ([docs/COMPATIBILITY_ARCHITECTURE.md](docs/COMPATIBILITY_ARCHITECTURE.md)).
- **Game Compatibility:** See [docs/SUPPORTED_GAMES.md](docs/SUPPORTED_GAMES.md) and [pisco.lol](https://pisco.lol) for current title status and notes.

## Quick Start

Extract a release tarball from [GitHub Releases](https://github.com/buntatoes/pisco/releases) into Steam's compatibility tools folder, restart Steam, and select **Pisco** (for Windows titles) or **Pisco Linux Runtime** / `pisco 0.1-linux` (for native Linux titles on FreeBSD):

```bash
mkdir -p ~/.steam/root/compatibilitytools.d
tar -xzf Pisco-<version>-linux-x86_64.tar.gz -C ~/.steam/root/compatibilitytools.d/
```

Common launch flags (`OPTION=1 %command%` or [user_settings.sample.json](user_settings.sample.json)): `PISCO_ENABLE_WAYLAND=1`, `PISCO_LOG=1`, `PISCO_FPS_LIMIT`, `PROTON_USE_SHOCHUGFX=1`, `TONIC_NO_HOST_SPEECH=1`, `PISCO_NO_LXSHIM=1`, `PISCO_NO_LXPDEV=1`, `PISCO_NO_LX_PULSE=1`. See [docs/LINUX_RUNTIME.md](docs/LINUX_RUNTIME.md) and the [Pisco Wiki](https://github.com/buntatoes/pisco/wiki) for all flags.

## Building & Testing

Requires **H (`hlc`)**, **Zig 0.17.1+** (temporary build/helper bridge), and **Docker/Podman** for full SteamRT4 container builds:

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

- **Docs:** [Changelog](CHANGELOG.md) · [Releases](https://github.com/buntatoes/pisco/releases) · [Supported Games](docs/SUPPORTED_GAMES.md) · [Linux Runtime (FreeBSD)](docs/LINUX_RUNTIME.md) · [Compatibility Architecture](docs/COMPATIBILITY_ARCHITECTURE.md) · [Inlined Subsystems](docs/INLINED_SUBSYSTEMS.md) · [Debugging (Unix)](docs/DEBUGGING-LINUX.md) · [Debugging (Windows)](docs/DEBUGGING-WINDOWS.md) · [Controllers](docs/CONTROLLERS.md) · [PRIME](docs/PRIME.md) · [Wiki](https://github.com/buntatoes/pisco/wiki)
- **Licenses:** Clean-room runtime with zero legacy Proton/Wine C code and zero proprietary Valve client binaries or SDK files. Original Pisco (`h/`, `h/lxshim/`, `zig/src/`), Shochu, Bitters, Tonic, Coupe, Potato, and Tumbler code is `BSD-3-Clause` (`Copyright (c) 2026 buntatoes`; [LICENSE](LICENSE), [LICENSE.BSD-3-Clause](LICENSE.BSD-3-Clause)). Upstream Proton-derived build scripts (`Makefile`, `Makefile.in`, `configure.sh`, `make/*.mk`) remain `BSD-3-Clause` ([LICENSE.proton](LICENSE.proton), [dist.LICENSE](dist.LICENSE)). External submodules retain their upstream licenses.
- **Trademarks:** Pisco, Shochu, Bitters, Tonic, Coupe, Potato, Tumbler, and Scotch names/logos are `Copyright (c) 2026 buntatoes. All rights reserved.` Linux® is the registered trademark of Linus Torvalds in the U.S. and other countries (Tux penguin originally created by Larry Ewing). FreeBSD® and the FreeBSD Logo are registered trademarks of The FreeBSD Foundation. Independent open-source project; not affiliated with or endorsed by Valve, Microsoft, Khronos, AMD, NVIDIA, Intel, The Linux Foundation, The FreeBSD Foundation, or upstream projects.
