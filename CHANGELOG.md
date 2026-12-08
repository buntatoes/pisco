# Changelog

All notable changes to Pisco will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Native H Steam Play launcher (`pisco`, `h/cmd/pisco/`), cross-repo regression gate (`pisco-regress`, `h/cmd/pisco_regress/`), and cleanup CLI (`pisco-clean`, `h/cmd/pisco_clean/`, `h/internal/*`) compiled via `hlc` in `build.zig` (`-Dwith-h`, `x86-64-v2`, `glibc 2.31`).
- Native Zig prefix, font, manifest, and PE build tooling alongside inlined Campari, Cask, and Decant subsystems.
- Companion submodule integration for Vodka, Bitters, Tonic, Coupe, Potato, and Tumbler, plus a royalty-free GStreamer media stack.
- 3-tier layered compatibility architecture (`Game -> Engine -> Core`) enforced across Pisco, Vodka, Bitters, and Tonic.
- Single-player microphone support for Phasmophobia and initial compatibility bring-up for DARK SOULS III.
- Developer-only diagnostic and log-triage tooling for faster root-cause analysis during game bring-up.

### Changed
- Rewrote `pisco`, `pisco-regress`, and `pisco-clean` to native H (`.hln`), deleting `go/` and `v/` and removing both Go and V toolchain dependencies.
- Integrated the native H rewrites of Tonic and Coupe, along with H modules in Vodka and Bitters, into the Pisco build and regression pipeline.
- Streamlined repository documentation and established a static `README.md`.
- Relicensed original Pisco code (`h/`, `zig/`, `tools/`) from `Apache-2.0` to `BSD-3-Clause` (`LICENSE.BSD-3-Clause`), retaining `BSD-3-Clause` (`LICENSE.proton`) for upstream Proton build scripts, and updated Potato and Tumbler references to `BlueOak-1.0.0` (`LICENSE.BLUE-OAK-1.0.0`).

### Fixed
- Ongoing runtime and graphics compatibility improvements for Deep Rock Galactic, Phasmophobia, and DARK SOULS III.
