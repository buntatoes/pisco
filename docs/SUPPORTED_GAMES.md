# Supported Games

This list tracks games tested and verified under **Pisco** (using **Vodka**, **Bitters**, and **Tonic**). Because Pisco is in early alpha, compatibility is actively expanding as core NT/Win32, Direct3D/Vulkan, and audio subsystems mature.

## Status Legend

| Status | Meaning |
| :--- | :--- |
| **Playable** | Launches cleanly and runs through gameplay with working rendering, input, audio, and stability. |
| **Works with Conditions** | Works with conditions, such as anti-cheat restrictions (e.g., offline/single-player only), launch tweaks, or specific feature limitations. |
| **In Progress** | Under active bring-up or debugging; not yet playable end-to-end. |
| **Planned** | Queued on the Pisco bring-up roadmap (coming soon); compatibility testing has not started yet. |
| **Broken** | Not maintained due to anti-cheat blockers, or not planned for work in the future. |

## Tracked Titles (Verified & In Progress)

| Game | Steam AppID | Engine / API | Status | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **9 Kings** | `2784470` | Unity (Direct3D 11) | **Playable** | Verified end-to-end gameplay, rendering, input, audio, late-game performance, and clean exit. |
| **Balatro** | `2379780` | LÖVE / Love2D (OpenGL) | **Playable** | Verified end-to-end gameplay, multi-monitor 1080p/4K OpenGL rendering via Vodka's WGL→GLX bridge, LuaJIT low-2GB allocator, OpenAL WASAPI audio, Steam Auto-Cloud save sync, and clean exit. *(Note: On mixed-DPI Wayland desktops under XWayland, the Steam Overlay renders at the compositor's scaled XWayland resolution.)* |
| **Deep Rock Galactic** | `548430` | Unreal Engine 4 (Direct3D 11) | **In Progress** | Full 3D Space Rig and UI rendering live-verified on Bitters D3D11 → Vulkan (0 unique `VK_LAYER_KHRONOS_validation` errors, structured buffer/TGSM stride preservation, `sample_c` depth-compare reflection + `D16_UNORM` dummy depth fallback, and GPU-ordered `vkCmdCopyBuffer` UAV/buffer paths) plus Vodka unified `GDI32!DeleteObject` cleanup and synchronous `SetWindowPos` geometry sync restoring Welcome Screen and ESC menu mouse clicks; recent SPIR-V `Invariant` `SV_Position`, PS interpolation qualifiers, Vulkan Sync2 RAW CB/VB/IB barriers, in-flight buffer staging, and multi-mip/DSV tracking fixes deployed to address texture flickering; full gameplay and audio verification remain in progress. |
| **Phasmophobia** | `739630` | Unity 6 (Direct3D 11) | **In Progress** | Boots to Main Menu and renders GPU frames via Bitters `IDXGISwapChain2`/`3` → Vulkan; recent Vodka concurrent WASAPI `IAudioClient` isolation, `IAudioCaptureClient`, WinMM `waveOut` caps + `CALLBACK_FUNCTION`, atomic Winsock2 `WSASendTo`/`WSARecvFrom`, `WM_CREATE` `CREATESTRUCT`, and `USER32!SetClassLongPtrW/A` fixes deployed for Vivox/singleplayer bring-up; singleplayer entry, gameplay, and SAPI 5 voice remain under active testing. |
| **Kletka** | `1699480` | Unreal Engine 5 (Direct3D 11 & 12) | **In Progress** | Under active bring-up and compatibility testing. |
| **Hunt: Showdown** | `594650` | CryEngine (Direct3D 12) | **In Progress** | Under active bring-up and compatibility testing. *(Note: Online multiplayer uses anti-cheat — see the anti-cheat caution notice below and in [README.md](../README.md).)* |
| **Lethal Company** | `1966720` | Unity (Direct3D 11) | **In Progress** | Under active bring-up and compatibility testing. |

## Planned Titles (Roadmap)

| Game | Steam AppID | Engine / API | Status | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **Silent Hill 2** | `2124490` | Unreal Engine 5 (Direct3D 12 & 11) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **Silent Hill: Townfall** | `1636440` | Unreal Engine 5 (Direct3D 12) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **Sons of the Forest** | `1326470` | Unity (Direct3D 11) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **Europa Universalis V (EU5)** | `3450310` | Clausewitz / Jomini (Direct3D 12 & Vulkan) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **Victoria 3** | `529340` | Clausewitz / Jomini (Direct3D 11 & Vulkan) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **The Outlast Trials** | `1304930` | Unreal Engine 4 (Direct3D 11 & 12) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **Stardew Valley** | `413150` | MonoGame / .NET (OpenGL) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **How to Fish** | `4001890` | Unity (Direct3D 11 & 12) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **Sekiro: Shadows Die Twice** | `814380` | FromSoftware Engine (Direct3D 11) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **Dark Souls III** | `374320` | FromSoftware Engine (Direct3D 11) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |
| **Elden Ring** | `1245620` | FromSoftware Engine (Direct3D 12) | **Planned** | Queued on the bring-up roadmap; testing has not started yet. |

## Verification Environment & Notes

- **Reference Hardware:** Live-verified on Linux `x86_64` with an **AMD Ryzen CPU** and **AMD Radeon RX 7900 XT (Mesa RADV)**.
- **Distro-Agnostic Linux `x86_64` Support:** Portable **`glibc 2.31`** + **`x86_64_v2`** release builds with distro-aware library & Vulkan ICD discovery across **Arch / Manjaro**, **Pop!_OS / Ubuntu**, **Debian**, **Fedora**, **openSUSE**, and **dedicated standalone Solus Linux** (stateless `/usr/share/defaults/etc/`, `/usr/lib64` + `/usr/lib32` multilib & Vulkan ICD paths, and Solus LSI compatibility).
- **Multi-Vendor Hardware Support:**
  - **CPUs (`x86_64`):** Portable `x86_64_v2` release builds with runtime CPUID/`XGETBV(0)` AVX2/FMA dispatch supporting **Intel 7000-series (7th Gen Kaby Lake) and up** (including 12th–15th Gen hybrid P-core / E-core `EfficiencyClass` topology), **AMD Ryzen / FX** (including X3D dual-CCD L3 cache domains), and real Linux `sched_setaffinity` thread affinity.
  - **NVIDIA GPUs (Experimental):** **GTX 1000 series (Pascal: GTX 1050/1060/1070/1070 Ti/1080/1080 Ti+)** through **RTX 5000 (Blackwell)** on proprietary 555–580+ drivers and **Mesa NVK**, with native Zig `nvapi64.dll` / `nvapi.dll`, Wayland-safe DLSS / `nvngx.dll` discovery, and automatic hybrid Optimus PRIME offload.
  - **Intel GPUs (Experimental):** **Gen9.5 (HD/UHD 610–630)**, **Gen11 (Ice Lake)**, **Gen12 Xe**, **Arc Alchemist / Battlemage**, and **Xe2 / Xe3** on Mesa ANV Vulkan 1.3+, with unified-memory readback tuning and discrete Arc PRIME offload.
  - **AMD GPUs, ReBAR, Display & Controllers:** Verified on AMD GCN/RDNA/APU (Mesa RADV, with `amdgpu` vs `radeon` diagnostics); full **ReBAR (Resizable BAR)** sub-allocation with **256 MiB classic BAR protection** and sysfs BAR diagnostics; **HDR10 (ST2084)** & **VRR/tearing**; Wayland explicit sync (`wp_linux_drm_syncobj_manager_v1`); and Linux **`evdev` + `FF_RUMBLE`** controller support (Xbox, DualSense/DS4, Switch Pro, handhelds).
- **3-Tier Core + Engine + Direct-Hook Architecture:** Universal Windows, Win32, Direct3D, shader, and SAPI 5 behavior belongs in Tier 1 Core subsystems so every title benefits. Reusable engine-family defaults/hooks live in Tier 2 engine modules (`go/internal/gamefixes/engine_*.go` in Pisco; `engines/*.zig` across Vodka, Bitters, and Tonic), while any title-specific override or experimental bring-up hook is isolated strictly in Tier 3 per-game modules (`go/internal/gamefixes/g<appid>_<slug>.go` in Pisco; `games/g<appid>_<slug>.zig` across Vodka, Bitters, and Tonic) bound exclusively to the active AppID/executable via `LaunchHooks` (Pisco) and `GameHooks` (Vodka / Bitters). Behavioral contract suites (`go/internal/launcher/contracts_test.go` in Pisco and `contracts_test.zig` across Vodka and Bitters, plus Bitters headless Vulkan pixel-readback tests) and cross-repo parity + Tier-1 zero-leak gates are enforced automatically by `pisco-regress`. See **[docs/COMPATIBILITY_ARCHITECTURE.md](COMPATIBILITY_ARCHITECTURE.md)** for full details and the developer guide.
- **Anti-Cheat Notice:** Online multiplayer games protected by anti-cheat systems are **not** supported on experimental builds. See the caution notice in [README.md](../README.md).

## Reporting Compatibility Results

To report a playable title or a game-specific issue, [open a GitHub issue](https://github.com/buntatoes/pisco/issues) with:

1. **Game title & Steam AppID** (plus any launch options or `user_settings.json` overrides).
2. **Status & reproduction steps** (expected vs. actual behavior).
3. **Hardware & OS details** (CPU, GPU/driver version, distro, kernel, and Wayland vs. X11).
4. **Pisco version or commit** and optional scrubbed logs (`PISCO_LOG=1 %command%` or `BITTERS_TRACE=1`).
