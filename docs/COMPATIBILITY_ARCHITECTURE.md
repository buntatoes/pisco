# 3-Tier Core + Engine + Direct-Hook Compatibility Architecture

Pisco, **Vodka**, **Bitters**, and **Tonic** share a unified **3-Tier Layered Compatibility Architecture (`Game -> Engine -> Core`)** that separates universal platform behavior from engine-family quirks and isolated per-game workarounds.

Every title-specific hook or override is bound strictly to the active game at launch or DLL attach. Unhooked paths pay only a null-pointer check, and fixes developed for an in-progress title can never bleed into or regress verified **Playable** titles.

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────────┐
│ Tier 1 — Universal Core (Pure Spec Only, Concrete `CorePolicy`)         │
│   Pisco:   go/internal/launcher/launcher.go (Go launcher, prefix, env)  │
│   Vodka:   Vodka/vodka/src/ntdll/ (Win32/NT/X11/Wayland/Steam Bridge)   │
│   Bitters: bitters/src/ (DXGI/D3D8–12/SPIR-V/Vulkan)                    │
│   Tonic:   tonic/src/ (SAPI 5 / Klatt TTS / MFCC+DTW ASR)               │
│   Rule: Zero game-specific branches. Standard specification behavior.   │
└───────────────────────────────┬─────────────────────────────────────────┘
                                │ `CorePolicy |> Engine.overrides` + Hook Seams
┌───────────────────────────────▼─────────────────────────────────────────┐
│ Tier 2 — Engine Modules (`engine_*.go` / `engines/*.zig`)               │
│   `generic`, `unity`, `ue4`, `ue5`, `sdl_love` (propagated via          │
│   `PISCO_ENGINE=<slug>`); never bleeds across engines                   │
└───────────────────────────────┬─────────────────────────────────────────┘
                                │ `|> Game.overrides` + Direct Hook Composition
┌───────────────────────────────▼─────────────────────────────────────────┐
│ Tier 3 — Isolated Per-Game Modules (`g<appid>_<slug>.go` / `.zig`)      │
│   Bound exclusively to active Steam AppID / executable at startup       │
│   Mirrored across all 4 repos (`pisco`, `vodka`, `bitters`, `tonic`)    │
└─────────────────────────────────────────────────────────────────────────┘
```

### Tier 1 — Universal Core

- **Pisco (`go/internal/launcher/launcher.go`):** Static Go (`CGO_ENABLED=0`) Steam Play launcher, prefix orchestration, runtime library discovery, `PISCO_APPID` & `PISCO_ENGINE` propagation, and compatibility flag / environment setup.
- **Vodka (`Vodka/vodka/src/ntdll/`):** Standard Win32, NT, PE loader (`loader.zig`), windowing/input (`gui_thunks.zig`), X11/Wayland, audio, and local Steam client runtime bridge (`steam_bridge.zig`) implementations with zero game-specific branches.
- **Bitters (`bitters/src/`):** Standard DXGI (`dxgi/swapchain.zig`), Direct3D (`d3d11/device.zig`), shader compiler, and Vulkan 1.3/1.4 implementations with zero game-specific branches.
- **Tonic (`tonic/src/`):** Standard SAPI 5 (`sapi.dll`), Klatt formant TTS, and finite-grammar MFCC/DTW ASR implementations with concrete `CorePolicy` defaults and zero game-specific branches.

Core subsystems invoke `game_fixes` at well-defined seams. When no engine or game hook is registered for a seam, Core executes its standard path unmodified.

### Tier 2 — Engine Modules (`engines.go` / `engines/*.zig`)

Reusable engine-family defaults and hooks live in each layer's engine registry and are selected automatically from the active profile's `EngineKind` (`.generic`, `.unity`, `.ue4`, `.ue5`, `.sdl_love`, `.source`, `.custom`):

| Layer | Registry | Engine Modules |
| :--- | :--- | :--- |
| **Pisco (Go)** | `go/internal/gamefixes/engines.go` | `engine_generic.go`, `engine_unity.go`, `engine_ue4.go`, `engine_ue5.go`, `engine_sdl_love.go` |
| **Vodka (Zig)** | `Vodka/vodka/src/ntdll/engines/registry.zig` | `generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig` |
| **Bitters (Zig)** | `bitters/src/engines/registry.zig` | `generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig` |
| **Tonic (Zig)** | `tonic/src/engines/registry.zig` | `generic.zig`, `unity.zig`, `ue4.zig`, `ue5.zig`, `sdl_love.zig` |

Because an engine module is resolved only when the active game declares that `EngineKind` (or receives `PISCO_ENGINE=<slug>` from Pisco), engine-specific defaults (for example, Unreal Engine 4 pointer confinement or deferred-rendering policies) never affect titles built on another engine (such as Unity or SDL2/LOVE2D).

### Tier 3 — Isolated Per-Game Modules (`g<appid>_<slug>.go` / `games/g<appid>_<slug>.zig`)

Each tracked title has its own isolated file paired with the central dispatcher (and may promote cleanly to `games/g<appid>_<slug>/mod.zig` if a title ever grows multi-file):

| Layer | Dispatcher | Types & Registry | Registered Modules |
| :--- | :--- | :--- | :--- |
| **Pisco (Go)** | `go/internal/gamefixes/gamefixes.go` | `go/internal/gamefixes/types.go`, `AllProfiles` | `g2784470_9kings.go`, `g548430_drg.go`, `g739630_phasmophobia.go`, `g2379780_balatro.go` |
| **Vodka (Zig)** | `Vodka/vodka/src/ntdll/game_fixes.zig` | `Vodka/vodka/src/ntdll/games/types.zig`, `registry.zig` | `g2784470_9kings.zig`, `g548430_drg.zig`, `g739630_phasmophobia.zig`, `g2379780_balatro.zig` |
| **Bitters (Zig)** | `bitters/src/game_fixes.zig` | `bitters/src/games/types.zig`, `registry.zig` | `g2784470_9kings.zig`, `g548430_drg.zig`, `g739630_phasmophobia.zig`, `g2379780_balatro.zig` |
| **Tonic (Zig)** | `tonic/src/game_fixes.zig` | `tonic/src/games/types.zig`, `registry.zig` | `g2784470_9kings.zig`, `g548430_drg.zig`, `g739630_phasmophobia.zig`, `g2379780_balatro.zig` |

### Layered Policy Inheritance (`CorePolicy |> Engine.overrides |> Game.overrides`)

Every Zig runtime (`Vodka`, `Bitters`, `Tonic`) splits configuration into concrete Tier 1 defaults (`CorePolicy`) and optional per-layer overrides (`PolicyOverrides`, where every field is `?T = null`):

- Leaving a field `null` in a Tier 3 Game profile automatically inherits the value from its Tier 2 Engine module (which in turn inherits from Tier 1 `CorePolicy`).
- Setting a field in a Tier 2 Engine module applies to every title on that engine without affecting other engines.
- Setting a field in a Tier 3 Game profile overrides only that title, never bleeding into sibling titles on the same engine.
- `pisco-regress` enforces two automated `ARCH` gates on every deployment: **Cross-repo profile parity** (identical AppID + Engine across `pisco`, `vodka`, `bitters`, `tonic`) and **Tier-1 Core zero-leak static lint** (zero game names/AppIDs in production Core files).

---

## Resolution, Binding, and Hook VTables

### Binding Lifecycle

1. **Pisco (Launcher):** Resolves the profile by Steam AppID (`STEAM_COMPAT_APP_ID` or `SteamAppId`), exports `PISCO_APPID` and `PISCO_ENGINE` (without overwriting an explicit user `PISCO_ENGINE`), applies engine and per-game compat flags (`ApplyCompatFlags`), applies environment defaults (`ApplyEnvDefaults` — explicit user environment variables always win, followed by per-game defaults, then engine defaults), and runs `RunBeforeLaunchHooks`.
2. **Vodka (Process Startup):** `ntdll/main.zig` calls `game_fixes.setActiveExecutable(...)`, which reads `PISCO_APPID` (falling back to `STEAM_COMPAT_APP_ID`, then `SteamAppId`) and `PISCO_ENGINE`, then calls `games.resolve(appid, exe_basename)` — matching by AppID first and falling back to case-insensitive executable basename match (`executables`), or inheriting the `PISCO_ENGINE` Tier 2 engine profile for unregistered titles. `bindProfile` caches the resolved `CorePolicy` (`CorePolicy |> Engine.overrides |> Game.overrides`), `GameProfile`, `EngineProfile`, and composed `GameHooks` vtable, then runs `on_process_init`.
3. **Bitters (DLL Attach):** `dxgi/dllmain.zig` and `d3d11/dllmain.zig` call `core.game_fixes.initFromProcess()` on `DLL_PROCESS_ATTACH`, resolving by `PISCO_APPID` / `STEAM_COMPAT_APP_ID` / `SteamAppId` first, falling back to `GetModuleFileNameA` basename matching, and honoring `PISCO_ENGINE` for unregistered titles. `bindProfile` caches the resolved `CorePolicy`, active profile, engine, and `GameHooks` vtable, then runs `on_init`.
4. **Tonic (Speech Router):** `tonic/src/game_fixes.zig` (`setActiveProcessWithEngine`) resolves mirrored `games/` + `engines/` profiles using AppID, executable basename, and `PISCO_ENGINE` hints via `CorePolicy |> Engine.overrides |> Game.overrides`.

### Typed Hook VTables & Dispatch Order

All hook function pointers default to `null`, incurring zero behavior change and negligible overhead when unused.

#### Pisco — `LaunchHooks` (`go/internal/gamefixes/types.go`)

| Hook / Setting | Signature / Type | Composition & Seam |
| :--- | :--- | :--- |
| `CompatFlags` | `[]string` | Engine flags applied first, then per-game flags (`ApplyCompatFlags` in `launcher.go`). |
| `EnvDefaults` | `[]EnvOverride` | Per-game defaults override engine defaults; explicit user env always wins (`ApplyEnvDefaults` in `launcher.go`). |
| `BeforeLaunch` | `func(appid string)` | Engine hook runs first, then per-game hook (`RunBeforeLaunchHooks` in `launcher.go`). |

#### Vodka — `GameHooks` (`Vodka/vodka/src/ntdll/games/types.zig`)

| Hook | Signature | Composition & Core Seam |
| :--- | :--- | :--- |
| `on_process_init` | `?*const fn (exe_basename: []const u8) void` | Per-game overrides engine; runs once inside `bindProfile`. |
| `resolve_thunk` | `?*const fn (dll_name: []const u8, func_name: []const u8) ?usize` | Per-game checked first, then engine; wired into `loader.zig` PE import resolution and `GetProcAddress`. |
| `on_window_create` | `?*const fn (info: *WindowCreateInfo) void` | Engine runs first, then per-game; wired into `gui_thunks.zig` before finalizing `CreateWindowEx`. |
| `on_window_message` | `?*const fn (hwnd: usize, msg: u32, wparam: usize, lparam: isize) WindowMessageResult` | Per-game checked first (short-circuits when `handled == true`), then engine; wired into `gui_thunks.zig` before `DispatchMessage` invokes `WndProc`. |
| `on_cursor_visibility` | `?*const fn (core_visible: bool) ?bool` | Chained: engine transforms core decision, then per-game transforms result; wired into `gui_thunks.zig`. |
| `on_pointer_confine` | `?*const fn (info: *const PointerConfineInfo) ?bool` | Per-game checked first (if non-null), then engine, otherwise Core `pointer_lock_policy`; wired into `gui_thunks.zig`. |

Vodka profiles also support declarative `CorePolicy` / `PolicyOverrides` (alias `GameFixFlags`): `conservative_affinity`, `prefer_windowed_fallback`, `display_backend` (`.auto`, `.wayland`, `.x11`), `fullscreen_policy` (`.auto`, `.force_fullscreen`, `.windowed_only`), and `pointer_lock_policy` (`.smart_fps_confinement`, `.always_confine`, `.disabled`).

#### Bitters — `GameHooks` (`bitters/src/games/types.zig`)

| Hook | Signature | Composition & Core Seam |
| :--- | :--- | :--- |
| `on_init` | `?*const fn (exe_basename: []const u8) void` | Per-game overrides engine; runs once during `DLL_PROCESS_ATTACH` (`bindProfile`). |
| `on_swapchain_create` | `?*const fn (info: *SwapChainCreateHookInfo) void` | Engine runs first, then per-game; wired into `dxgi/swapchain.zig` prior to Vulkan swapchain creation/recreation. |
| `on_present` | `?*const fn (info: *PresentHookInfo) void` | Engine runs first, then per-game; wired into `dxgi/swapchain.zig` at the start of `IDXGISwapChain::Present`. |
| `on_present_frame` | `?*const fn (info: *PresentFrameHookInfo) void` | Engine runs first, then per-game; wired into `d3d11/device.zig` prior to GPU swapchain presentation. |
| `on_create_shader` | `?*const fn (stage: u8, bytecode_len: usize) void` | Engine runs first, then per-game; exposed via `game_fixes.onCreateShader`. |
| `on_draw` | `?*const fn (info: *DrawHookInfo) void` | Engine runs first, then per-game; wired into `d3d11/device.zig` before recording a D3D11 draw into Vulkan. |
| `on_clear` | `?*const fn (info: *ClearHookInfo) void` | Engine runs first, then per-game; wired into `d3d11/device.zig` on RTV/DSV clears. |
| `on_dispatch` | `?*const fn (info: *DispatchHookInfo) void` | Engine runs first, then per-game; wired into `d3d11/device.zig` before recording a D3D11 compute dispatch. |

Bitters profiles also support declarative `CorePolicy` / `PolicyOverrides` (alias `GameFixFlags`): `force_strict_sync`, `prefer_mailbox_present`, `enable_d3d11_queries`, `scale_to_surface_extent`, fast-path kill-switches `direct_dynamic_map` (zero-copy `D3D11_MAP_WRITE_DISCARD` upload-ring sub-allocation & persistent multi-buffered `BufferBacking` direct mapping), `dedup_pass_state` (`PassBoundState` viewport/scissor/VB/IB/descriptor deduplication), `frames_in_flight` (double-buffered `FrameSlot` count, `2` by default; `1` forces strict serial submission), plus `enable_geometry_shaders`, `enable_reflected_descriptors`, `enable_depth_only_null_ps`, and `enable_trace_frame_dump`.

---

## Safe Staging -> Core Promotion Workflow

When bringing up a new or in-progress title, use this three-stage promotion lifecycle so verified **Playable** titles (such as **9 Kings**, AppID `2784470`) stay completely insulated from regressions:

1. **Stage in Tier 3 (Per-Game Module):**
   - Implement experimental fixes, import overrides (`resolve_thunk`), window/message adjustments, or swapchain/present tweaks exclusively inside `games/g<appid>_<slug>.zig` (for example, `g548430_drg.zig` for Deep Rock Galactic).
   - Because hooks bind strictly to the active AppID/executable, other titles never execute the staged code path.
2. **Promote to Tier 2 (Engine Module):**
   - If the same behavior is confirmed across multiple titles using the same engine (Unity, UE4, or UE5), move the hook or default into `engines/<engine>.zig` and delete the duplicate per-game code.
3. **Promote to Tier 1 (Universal Core):**
   - Once a fix is verified to be standard Windows / NT / Win32 / DXGI / Direct3D / Vulkan / SAPI 5 behavior, implement it cleanly in Tier 1 Core (`go/internal/launcher/launcher.go`, `Vodka/vodka/src/ntdll/`, `bitters/src/`, or `tonic/src/`), verify existing Playable titles, and remove the Tier 2/3 hook.

---

## Core Anti-Regression Guardrails

To guarantee that bringing up a new API or engine path never breaks verified **Playable** games, Tier 1 Core enforces five structural invariants:

1. **Explicit Window Lifecycle, Cursor & Presentation Mode Separation (`user32/lifecycle.zig`, `user32/cursor.zig`, `user32/types.zig`, `user32/msg_queue.zig` in Vodka):**
   - `WindowLifecycle` tracks explicit phases (`empty -> created -> shown -> surface_bound -> presented -> hidden -> destroyed`) and roles (`.message_only`, `.helper_probe`, `.interactive`). Calling `ShowWindow(SW_HIDE)` immediately before `DestroyWindow` on a presented interactive primary window preserves `isInteractivePrimary()` through destruction so shutdown triggers cleanly and wakes worker threads blocked in per-thread 256-slot futex `GetMessageW` queues (`user32/msg_queue.zig`), whereas `HWND_MESSAGE` windows, tiny probe windows (`< 64x64`), and hidden non-surface helper windows never trigger premature shutdown.
   - `PresentationMode` cleanly separates `.swapchain_scaled` (DXGI / Vulkan WSI via Bitters — preserves logical `GetClientRect` dimensions and proportionally scales X11 pointer coordinates) from `.opengl_drawable` (WGL / GLX direct rendering — tracks real X11/XWayland framebuffer pixel dimensions via synchronous `WM_WINDOWPOSCHANGED` + `WM_SIZE` and 1:1 pointer coordinates).
2. **Strict Per-DLL Domain Isolation & Neutral Thunk Modules (`dll_domain.zig`, `dll_dispatch.zig`, `loader.zig` in Vodka):**
   - `loader.zig` classifies requested Windows DLLs via `dll_domain.classifyDll` (resolving Windows API Sets such as `api-ms-win-*` and `ext-ms-win-*` through `mapApiSetDll`) into an explicit `DllDomain` (`.ntdll`, `.kernel_advapi_sys`, `.user_imm_uia`, `.gdi_dwm`, `.ole_com_shell`, `.crt`, `.winsock_net`, `.audio_mm`, `.xinput_hid`, `.opengl32`, `.vulkan`, `.dxgi_d3d`, or `.unknown`), and `dll_dispatch.zig` resolves symbols and ordinals strictly within the owning domain.
   - Non-system, middleware, and game-local PE DLLs (`.unknown`, e.g. `love.dll`, `SDL2.dll`, `UnityPlayer.dll`, `GameAssembly.dll`) resolve strictly against their own PE export directories and never bind to builtin Win32/NT/CRT thunks.
   - Win32, GDI, WGL, raw-input, and CRT thunks live in neutral subsystem modules (`win32_base_thunks.zig`, `win32_user_io_thunks.zig`, `ucrt_sys_thunks.zig`, `msvcp_win32_thunks.zig`, `win32_legacy_crt_thunks.zig`, `gui_thunks.zig`, `gl_thunks.zig`, `net_input_thunks.zig`, `os_thunks.zig`, etc.) with a single canonical implementation per symbol.
3. **Generic `steamuser` Prefix & Auto-Cloud Layout (`default_pfx.zig`, `go/internal/launcher/launcher.go`, `vodkaboot.zig`):**
   - Prefix creation (`$STEAM_COMPAT_DATA_PATH/pfx` / `$VODKAPREFIX`) establishes a standard `drive_c/users/steamuser/` directory tree (`AppData/Local`, `AppData/LocalLow`, `AppData/Roaming`, `Documents`, `Saved Games`, `Desktop`, `Downloads`, `Music`, `Pictures`, `Videos`) and legacy Windows symlinks (`Application Data`, `Local Settings/Application Data`, `My Documents`) with zero host-specific user paths.
4. **Go Control Plane + Pure Zig/Assembly Runtime Stack (Zero Legacy Proton Runtime Code):**
   - Control-plane launcher and companion CLIs (`go/cmd/{pisco,pisco-regress,pisco-clean}`) are built from scratch in static Go (`CGO_ENABLED=0`), while in-process runtime, graphics, speech, XR, SIMD math, and AV1 subsystems (`Vodka`, `bitters`, `tonic`, `coupe`, `potato`, `tumbler`, and `zig/src/`) are built from scratch in Zig and assembly without legacy Wine/Proton runtime code.
5. **Behavioral Regression Contract Suites (`contracts_test.go` / `contracts_test.zig`) & Post-Deploy Gate (`pisco-regress`):**
   - `pisco-regress` enforces four automated gate groups on every deployment:
     - **5 UNIT suites**: `pisco (Go)` (`go test ./...`), `pisco (Zig)`, `vodka (Zig)`, `bitters (Zig)`, and `tonic (Zig)` (`zig build test`), including behavioral contracts:
       - **Pisco**: AppID & `PISCO_ENGINE` precedence, cross-vendor GPU/distro matrix, and frozen `GameFixProfile` / `EngineProfile` metadata (`go/internal/launcher/contracts_test.go`).
       - **Vodka**: Win32/NT call-sequence replay (`ShowWindow(SW_HIDE) -> DestroyWindow` exit wake, `SetWindowPos`/`MoveWindow` synchronous `WM_WINDOWPOSCHANGED` → `WM_MOVE`/`WM_SIZE` notifications, 5,000-iteration `CreateRectRgn` → `PtInRegion` → `DeleteObject` GDI recycle stress + brush cleanup, `.opengl_drawable` vs `.swapchain_scaled` isolation, `steamuser` AppData resolution, LuaJIT `%.14g` formatting), `PISCO_ENGINE` inheritance, plus `dll_domain.zig` / `dll_dispatch.zig` / `user32/lifecycle.zig` isolation tests (`Vodka/vodka/src/ntdll/contracts_test.zig`).
       - **Bitters**: `IDXGISwapChain`–`IDXGISwapChain3` COM lifecycle invariants, swapchain/present hook isolation, frozen `CorePolicy` / `PolicyOverrides`, `StructuredBuffer<uint>` / TGSM 4-byte stride preservation and `sample_c_lz` `RET_TYPE_DEPTH_COMPARE` reflection, headless Vulkan golden-pixel readback tests, and headless Vulkan GPU-ordered `CopyResource` / `CopySubresourceRegion` / partial `UpdateSubresource` tests preserving `ClearUnorderedAccessViewUint` GPU writes (`bitters/src/contracts_test.zig` + `src/d3d11/gpu_pipeline.zig`); additionally, `SwapChain.present` checks `IsWindow` and uses a bounded `100ms` `vkAcquireNextImageKHR` timeout so closing/unmapped surfaces never deadlock render threads.
       - **Tonic**: 3-tier `CorePolicy |> Engine.overrides |> Game.overrides` speech policy inheritance and zero cross-game bleed (`tonic/src/game_fixes.zig`).
     - **2 ARCH gates**: Cross-repo profile parity (identical AppID + Engine across `pisco`, `vodka`, `bitters`, and `tonic`) and Tier-1 Core zero-leak static lint (zero game names/AppIDs in production Core files across `vodka` and `bitters`).
     - **4 ABI checks**: `libvodka_ntdll.so` 3-way hash sync, Bitters `d3d11.dll`/`dxgi.dll` sync, `x86_64_v2` zero AVX-512 (`zmm`) disassembly check, and `GLIBC <= 2.31` ELF portability check.
     - **4 LIVE core game smoke launches**: **9 Kings** (`2784470`, Playable), **Balatro** (`2379780`, Playable), **Deep Rock Galactic** (`548430`, In Progress), and **Phasmophobia** (`739630`, In Progress).
   - Whenever a title graduates to **Playable**, add a contract test locking down its lifecycle, windowing/swapchain geometry, and resolved policy flags. All contract suites (`zig build test` / `go test ./...`) and `pisco-regress` must pass before deploying or committing any change.

---

## Developer Guide

### Adding a New Per-Game Profile

#### 1. Pisco Launcher Profile (Required)

Create `go/internal/gamefixes/g<appid>_<slug>.go`:

```go
// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package gamefixes

var profile123456Example = GameFixProfile{
	AppID:  "123456",
	Name:   "Example Title",
	Engine: EngineUE4,
	Status: StatusInProgress,
	Hooks: LaunchHooks{
		BeforeLaunch: func(appid string) {
			// Optional pre-launch setup isolated to this AppID.
		},
	},
}
```

Register it in `go/internal/gamefixes/gamefixes.go`:

```go
var AllProfiles = []GameFixProfile{
	profile2784470NineKings,
	profile548430DRG,
	profile123456Example,
}
```

#### 2. Vodka Runtime Profile (Required for 4-repo parity)

Create `Vodka/vodka/src/ntdll/games/g<appid>_<slug>.zig`:

```zig
// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "123456",
    .name = "Example Title",
    .engine = .ue4,
    .status = .in_progress,
    .executables = &.{"Example-Win64-Shipping.exe"},
    .overrides = .{},
    .hooks = .{},
};
```

Append it to `all_profiles` in `Vodka/vodka/src/ntdll/games/registry.zig`.

#### 3. Bitters Graphics Profile (Required for 4-repo parity)

Create `bitters/src/games/g<appid>_<slug>.zig`:

```zig
// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

const types = @import("types.zig");

pub const profile = types.GameProfile{
    .appid = "123456",
    .name = "Example Title",
    .engine = .ue4,
    .status = .in_progress,
    .executables = &.{"Example-Win64-Shipping.exe"},
    .overrides = .{
        .enable_d3d11_queries = true,
        .scale_to_surface_extent = true,
    },
    .hooks = .{},
};
```

Append it to `all_profiles` in `bitters/src/games/registry.zig`, and add the matching minimal profile in `tonic/src/games/g<appid>_<slug>.zig` + `tonic/src/games/registry.zig` so `pisco-regress` 4-repo parity passes.

#### 4. Test & Document

- Add or update unit/contract tests (`go/internal/launcher/contracts_test.go` in Pisco, `game_fixes.zig` / `contracts_test.zig` in Vodka, Bitters, and Tonic) and run `go test ./...`, `zig build test`, and `pisco-regress` to confirm profile resolution, 4-repo parity, Tier-1 zero-leak lint, hook isolation, and zero cross-game bleed.
- Update [docs/SUPPORTED_GAMES.md](SUPPORTED_GAMES.md) with the title's AppID, engine/API, and current status (**Playable**, **Works with Conditions**, **In Progress**, **Planned**, or **Broken**).

---

### Adding or Extending an Engine Module (Tier 2)

1. **Using an existing engine (`generic`, `unity`, `ue4`, `ue5`, `sdl_love`):**
   - Wire shared engine defaults or hook callbacks into `go/internal/gamefixes/engine_<engine>.go` (Pisco) and/or `engines/<engine>.zig` (Vodka, Bitters, Tonic).
   - Keep hooks minimal and strictly applicable to that entire engine family.
2. **Adding a new engine family:**
   - Ensure the variant exists in `EngineKind` (`go/internal/gamefixes/types.go` and `games/types.zig`) across all four repositories.
   - Create `go/internal/gamefixes/engine_<engine>.go` (Pisco) and `engines/<engine>.zig` (Vodka, Bitters, Tonic) exporting `pub const profile = types.EngineProfile{ .kind = .<engine>, .name = "...", ... };`.
   - Wire the new module into `go/internal/gamefixes/engines.go` and each Zig repo's `engines/registry.zig` `resolve` / `parseSlug` switches.
   - Run `go test ./...`, `zig build test`, and `pisco-regress` to verify engine resolution and composition beneath per-game profiles.
