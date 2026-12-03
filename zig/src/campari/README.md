# Campari (Inlined in Pisco)

**Campari** is Pisco's inlined, from-scratch **Zig + inline assembly** Windows-to-Linux **OpenVR client ABI bridge** (`vrclient.dll`, `vrclient_x64.dll`, and native Unix companion), replacing legacy `vrclient_x64/` and its vendored `jsoncpp` dependency.

- **Pairs with:** Local Linux SteamVR runtime and Pisco's existing pure-Zig generator [`zig/src/generators/gen_vrclient.zig`](../generators/gen_vrclient.zig).
- **Responsibility:** Translates Windows `thiscall`/Win64 OpenVR C++ vtable calls to the user's local Linux SteamVR `vrclient.so`, parses VR manifests via Zig `std.json`, and bridges Bitters Vulkan textures cleanly.
- **Full stack map:** See [`docs/INLINED_SUBSYSTEMS.md`](../../../docs/INLINED_SUBSYSTEMS.md).
