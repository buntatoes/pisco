# 3-Tier Compatibility Architecture (`Game -> Engine -> Core`)

Pisco, **Shochu**, **Bitters**, and **Tonic** separate universal spec behavior from engine defaults and isolated per-game workarounds so fixes for one title never regress verified Playable games.

## Layers

1. **Tier 1 — Core (Pure Spec Only):** Concrete `CorePolicy` defaults and standard Win32/NT/DXGI/D3D/Vulkan/SAPI 5 behavior (plus Linuxulator target/shim handling in Pisco) with zero game names or AppIDs.
2. **Tier 2 — Engine Modules:** Shared engine policies (`generic`, `unity`, `ue4`, `ue5`, `sdl_love`, `source`) selected via profile `EngineKind` or `PISCO_ENGINE=<slug>`.
3. **Tier 3 — Per-Game Modules:** Isolated `g<appid>_<slug>` files bound strictly to the active Steam AppID or executable basename.

Policy resolution inherits top-down: `CorePolicy |> Engine.overrides |> Game.overrides`. Unset fields inherit from the layer below.

| Layer | Dispatcher | Engine Modules (Tier 2) | Per-Game Modules (Tier 3) |
| :--- | :--- | :--- | :--- |
| **Pisco (H)** | `h/internal/gamefixes/gamefixes.hln` | `h/internal/gamefixes/engines/*.hln` | `h/internal/gamefixes/games/g<appid>_<slug>.hln` |
| **Shochu (H)** | `Shochu/shochu/src/ntdll/game_fixes.hln` | `Shochu/shochu/src/ntdll/engines/*.hln` | `Shochu/shochu/src/ntdll/games/g<appid>_<slug>.hln` |
| **Bitters (Zig / H)** | `bitters/src/game_fixes.zig` | `bitters/src/engines/*.zig` | `bitters/src/games/g<appid>_<slug>.zig` |
| **Tonic (H)** | `tonic/src/tonic/game_fixes.hln` | `tonic/src/tonic/engines/*.hln` | `tonic/src/tonic/games/g<appid>_<slug>.hln` |

## Binding & Hook Seams

- **Pisco (`h/internal/launcher.hln`, `h/internal/linux_target.hln`):** Inspects whether the target is Windows PE or Linux ELF/script. For Windows targets, launches Shochu/Bitters/Tonic and sanitizes FreeBSD Linuxulator environment variables. For Linux targets (`Pisco Linux Runtime`), applies `compat.prefix_lock`, runtime library pinning, audio routing, `libpisco_lxshim.so`, and `libpdev.so.1`. Both paths resolve AppID, export `PISCO_APPID` and `PISCO_ENGINE`, apply `CompatFlags`, `EnvDefaults` (user env always wins), and `before_launch` hooks.
- **Shochu (`ntdll/main.hln`):** Binds at startup (`on_process_init`, `resolve_thunk`, `on_window_create`, `on_window_message`, `on_cursor_visibility`, `on_pointer_confine`) plus display/fullscreen/pointer-lock policies.
- **Bitters (`dxgi`/`d3d11`):** Binds on `DLL_PROCESS_ATTACH` (`on_init`, `on_swapchain_create`, `on_present`, `on_present_frame`, `on_create_shader`, `on_draw`, `on_clear`, `on_dispatch`) plus sync/fast-path kill-switches (`direct_dynamic_map`, `dedup_pass_state`, `frames_in_flight`).
- **Tonic (`CorePolicy`):** Resolves speech policies (`forceSyncSpeak`, `relaxedAsrThreshold`) across `engines/*.hln` and `games/*.hln`.

## Staging & Promotion Workflow

1. **Stage in Tier 3:** Put title-specific fixes and hooks in `g<appid>_<slug>` so no other game runs them.
2. **Promote to Tier 2:** Move fixes proven across multiple titles on the same engine into `engines/<engine>`.
3. **Promote to Tier 1:** Move proven universal spec behavior into Core and remove the Tier 2/3 override.

## Core Invariants & `pisco-regress` Gates

- **Window & Presentation Separation:** Shochu tracks explicit `WindowLifecycle` phases and isolates `.swapchain_scaled` (DXGI/Vulkan) from `.opengl_drawable` (WGL/GLX).
- **Per-DLL Domain Isolation:** Shochu's `loader.hln` and `dll_domain.hln` route Windows system/API-set imports strictly within their owning DLL domain; game-local DLLs never bind to builtin thunks.
- **Generic `steamuser` Prefix:** Windows prefixes create a portable `drive_c/users/steamuser/` layout with zero host user paths. Linux targets use `compat.prefix_lock` without creating `drive_c/`.
- **Clean-Room H & Temporary Zig Bridge:** Pisco (`h/`), Shochu (`Shochu/`), Tonic (`tonic/`), and Coupe (`coupe/`) runtime code is in H (`.hln`, plus inline Assembly in Shochu). Bitters (`bitters/`) uses Zig and H while migrating to H; Potato (`potato/`), Tumbler (`tumbler/`), and Pisco's `zig/src/` helpers and `build.zig` remain temporarily in Zig until migrated to H.
- **Automated Gate (`pisco-regress`):** Runs unit/contract suites (`pisco` H and Zig, `shochu`, `bitters` + headless Vulkan golden-pixel, `tonic`, `coupe`), 4-repo AppID/Engine parity, Tier-1 zero-leak lint, ABI checks (`GLIBC <= 2.31`, zero AVX-512 `zmm`, DLL sync), and live game smoke checks.

## Adding a Game or Engine

1. Add matching `g<appid>_<slug>` files and register them across **Pisco** (`.hln`), **Shochu** (`.hln`), **Bitters** (`.zig`), and **Tonic** (`.hln`) with identical AppID and engine.
2. For a new engine family, add the `EngineKind` variant and `<slug>` module across all four repos.
3. Add contract tests, update [SUPPORTED_GAMES.md](SUPPORTED_GAMES.md), and verify `hlc test -I h h/tests`, `zig build test`, and `pisco-regress`.
