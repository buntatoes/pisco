# Campari (Temporary Inlined Zig Scaffold)

**Campari** is Pisco's inlined **Zig + inline assembly** Windows-to-FreeBSD/Linux **OpenVR client ABI bridge** (`vrclient.dll`, `vrclient_x64.dll`, and native Unix companion), replacing legacy `vrclient_x64/` and its vendored `jsoncpp` dependency (temporary Zig module while migrating to H).

- **Pairs with:** Local SteamVR runtime and Pisco's Zig generator [`zig/src/generators/gen_vrclient.zig`](../generators/gen_vrclient.zig).
- **Responsibility:** Translates Windows `thiscall`/Win64 OpenVR C++ vtable calls to the user's local SteamVR `vrclient.so`, parses VR manifests via Zig `std.json`, and bridges Bitters Vulkan textures cleanly. Zero proprietary third-party SDK files are bundled.
- **Full stack map:** See [`docs/INLINED_SUBSYSTEMS.md`](../../../docs/INLINED_SUBSYSTEMS.md).
