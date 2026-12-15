# Supported Games

Compatibility status for Windows and native Linux games tested under **Pisco** on FreeBSD (`Shochu` + `Bitters` + `Tonic` for Windows titles, and **Pisco Linux Runtime** / `pisco 0.1-linux` for native Linux titles). See [pisco.lol](https://pisco.lol) for the live tracker.

**Legend:** **Playable** (end-to-end rendering, input, audio, clean exit) · **Works with Conditions** (tweaks or single-player only) · **In Progress** (active bring-up) · **Planned** (queued) · **Broken** (blocked/unmaintained) · **Not Supported** (blocked by anti-cheat or hostile platform policy).

## Tracked Titles

| Game | AppID | Engine / API | Status | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **Balatro** | `2379780` | LOVE2D (OpenGL) | **Playable** | Verified WGL->GLX rendering, LuaJIT low-2GB allocator, WASAPI audio, Steam Cloud, clean exit. |
| **Left 4 Dead 2** | `550` | Source (Linux 32-bit / OpenGL) | **Playable** | Native Linux build on FreeBSD Linuxulator via Pisco Linux Runtime (`libpisco_lxshim.so`, `libpdev.so.1`, `source` Pango pins, single-threaded Gallium/Mesa). |
| **9 Kings** | `2784470` | Unity (D3D11) | **In Progress** | Conversion from Linux to FreeBSD in progress. |
| **Phasmophobia** | `739630` | Unity 6 (D3D11) | **In Progress** | Boots to Main Menu via Bitters; WASAPI capture, WinMM, Winsock2, and SAPI 5 voice bring-up in progress. |
| **DARK SOULS III** | `374320` | FromSoftware (D3D11) | **In Progress** | Early bring-up profile registered across all 4 repos. |
| **Kletka** | `1699480` | UE5 (D3D11/12) | **In Progress** | Active bring-up. |
| **Hunt: Showdown** | `594650` | CryEngine (D3D12) | **In Progress** | Active bring-up (online anti-cheat unsupported). |
| **Lethal Company** | `1966720` | Unity (D3D11) | **In Progress** | Active bring-up. |
| **PEAK** | `3527290` | Unity (D3D11) | **In Progress** | Active bring-up. |
| **The Binding of Isaac: Rebirth** | `250900` | Custom (OpenGL) | **In Progress** | Active bring-up. |
| **Castle Crashers** | `204360` | Custom (32-bit D3D9) | **In Progress** | Active bring-up. |
| **Deep Rock Galactic** | `548430` | UE4 (D3D11) | **Broken** | Broken for now; requires significant work to get running reliably. |
| **ARC Raiders** | `1808500` | UE5 (D3D12) | **Not Supported** | Will not be supported due to Denuvo Anti-Cheat. |
| **Destiny 2** | `1085660` | Tiger (D3D11) | **Not Supported** | Will not be supported due to Bungie's anti-cheat policy hostile to Linux and FreeBSD gaming. |

## Planned Roadmap

`Silent Hill 2` (`2124490`), `Silent Hill: Townfall` (`1636440`), `Sons of the Forest` (`1326470`), `Europa Universalis V` (`3450310`), `Victoria 3` (`529340`), `The Outlast Trials` (`1304930`), `Stardew Valley` (`413150`), `How to Fish` (`4001890`), `Sekiro` (`814380`), `Elden Ring` (`1245620`).

## Test Environment & Reporting

- **Reference System:** Primary target is **FreeBSD `x86_64`** (supporting both Windows games and native Linux Steam games via the FreeBSD Linuxulator), with Linux `x86_64` host support for Windows titles. Tested primarily on AMD Ryzen + Radeon RX 7900 XT (Mesa RADV/RadeonSI); NVIDIA (GTX 1000–RTX 5000, proprietary & NVK) and Intel (Gen9.5–Arc/Xe3, Mesa ANV) are experimental.
- **Anti-Cheat:** Online anti-cheat games are unsupported on experimental builds.
- **Report a Game:** [Open an issue](https://github.com/buntatoes/pisco/issues) with game title, AppID, compatibility mode (Windows or Linux), hardware/OS/driver, Pisco version, reproduction steps, and scrubbed logs (`PISCO_LOG=1 %command%` or `BITTERS_TRACE=1`).
