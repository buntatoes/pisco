# Changelog

All notable changes to Pisco will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Native H Steam Play launcher (`pisco`, `h/cmd/pisco/`), cross-repo regression gate (`pisco-regress`, `h/cmd/pisco_regress/`), and cleanup CLI (`pisco-clean`, `h/cmd/pisco_clean/`, `h/internal/*`) compiled via `hlc` in `build.zig` (`-Dwith-h`, `x86-64-v2`, `glibc 2.31`).
- **Pisco Linux Runtime** (`pisco 0.1-linux`, `compatibilitytool_linux.vdf.template`, `h/internal/linux_target.hln`) to run native Linux Steam games (`x86_64`/`i386` ELFs and shell scripts) on FreeBSD Linuxulator with `compat.prefix_lock`, `LSU_*` environment reclamation, runtime library pinning (`PISCO_LINUX_PIN_PANGO=1`), PulseAudio/OSS-ALSA audio routing (`PISCO_NO_LX_PULSE=1`), and Windows/Linux environment isolation.
- Clean-room H FreeBSD Linuxulator compatibility shims (`h/lxshim/`): `libpisco_lxshim.so` (`LD_PRELOAD` DRM sysfs render-node mapping, `DRM_IOCTL_GET_CLIENT` fallback, and `EPOLLEXCLUSIVE` strip, with `PISCO_NO_LXSHIM=1`) and `libpdev.so.1` device enumeration (`libudev.so.1`/`libudev.so.0` compatibility aliases, with `PISCO_NO_LXPDEV=1`) with zero `ptrace` or game-binary injection.
- Tier 2 Source Engine (`h/internal/gamefixes/engines/source.hln`) and Tier 3 Left 4 Dead 2 (`AppID 550`, `h/internal/gamefixes/games/g550_l4d2.hln`) profiles plus FreeBSD DRM char-node GPU topology detection (`h/internal/gpu_vendors.hln`).
- Temporary Zig prefix, font, manifest, and PE build tooling alongside inlined Campari, Cask, and Decant subsystems while migrating remaining helpers to H.
- Companion submodule integration for Shochu (H + Asm), Bitters (Zig + H), Tonic (H), Coupe (H), Potato (Zig + Asm), and Tumbler (Zig + Asm), plus a royalty-free GStreamer media stack.
- 3-tier layered compatibility architecture (`Game -> Engine -> Core`) enforced across Pisco, Shochu, Bitters, and Tonic.
- Single-player microphone support for Phasmophobia and initial compatibility bring-up for DARK SOULS III.
- Developer-only diagnostic and log-triage tooling for faster root-cause analysis during game bring-up.

### Changed
- Rewrote `pisco`, `pisco-regress`, and `pisco-clean` to native H (`.hln`), deleting `go/` and `v/` and removing both Go and V toolchain dependencies.
- Integrated the native H rewrites of Shochu, Tonic, and Coupe, along with H modules in Bitters, into the Pisco build and regression pipeline.
- Streamlined repository documentation and updated docs and licensing for both Windows-to-FreeBSD/Linux and Linux-to-FreeBSD compatibility.
- Relicensed original Pisco code (`h/`, `h/lxshim/`, `zig/`, `tools/`) and Potato and Tumbler references to `BSD-3-Clause` (`LICENSE.BSD-3-Clause`), retaining `BSD-3-Clause` (`LICENSE.proton`) for upstream Proton-derived build scripts.

### Fixed
- Ongoing runtime and graphics compatibility improvements for Deep Rock Galactic, Phasmophobia, DARK SOULS III, and Left 4 Dead 2 on FreeBSD.
