# Cask (Temporary Inlined Zig Scaffold)

**Cask** is Pisco's inlined, **Zig-native rootless container/sysroot SDK and reproducible build orchestrator** (temporary Zig bridge while migrating build tooling to H), planned to replace `configure.sh`, `Makefile.in`, and `make/*.mk`.

- **Responsibility:** Manages rootless container / OCI build sysroots targeting the SteamRT4 (`glibc 2.31`) ABI for FreeBSD Linuxulator and Linux `x86_64`, orchestrates `x86_64` / `i386` (Win64 + WoW64) builds, and builds kept external media dependencies cleanly from `build.zig`.
- **Full stack map:** See [`docs/INLINED_SUBSYSTEMS.md`](../../../docs/INLINED_SUBSYSTEMS.md).
