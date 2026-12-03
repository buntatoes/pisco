# Decant (Inlined in Pisco)

**Decant** is Pisco's inlined, **pure-Zig OpenType / TrueType / CFF / TTC / SFD font compiler and table patcher**, expanding [`zig/src/font_merge.zig`](../font_merge.zig) to eliminate `fontforge`, `afdko`, and Python `fontTools`/`ttx`.

- **Responsibility:** Compiles open-source SIL OFL font sources (`fonts/`) into Windows-metric `.ttf`/`.ttc` bundles and applies compatibility `name`-table patches directly in Zig during `zig build`.
- **Full stack map:** See [`docs/INLINED_SUBSYSTEMS.md`](../../../docs/INLINED_SUBSYSTEMS.md).
