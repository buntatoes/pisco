# Cask (Inlined in Pisco)

**Cask** is Pisco's inlined, **Zig-native rootless container/sysroot SDK and reproducible build orchestrator**, planned to replace `configure.sh`, `Makefile.in`, and `make/*.mk`.

- **Responsibility:** Manages rootless Linux-namespace / OCI build sysroots targeting the SteamRT4 (`glibc 2.31`) ABI on Linux `x86_64`, orchestrates `x86_64` / `i386` (Win64 + WoW64) Zig builds, and builds kept external media dependencies cleanly from `build.zig`.
- **Full stack map:** See [`docs/INLINED_SUBSYSTEMS.md`](../../../docs/INLINED_SUBSYSTEMS.md).
