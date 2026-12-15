window.PISCO_DATA = {
  meta: {
    domain: "pisco.lol",
    repoUrl: "https://github.com/buntatoes/pisco",
    supportedGamesUrl: "https://github.com/buntatoes/pisco/blob/Pisco_Stable/docs/SUPPORTED_GAMES.md",
    issuesUrl: "https://github.com/buntatoes/pisco/issues/new",
    platformNote: "FreeBSD x86_64 primary target for Windows games (Shochu/Bitters/Tonic) and native Linux games (Pisco Linux Runtime); AMD RADV/RadeonSI primary verification; NVIDIA and Intel paths experimental; online anti-cheat unsupported."
  },

  games: [
    {
      title: "Balatro",
      appid: "2379780",
      engine: "LOVE2D (OpenGL)",
      engineSlug: "sdl_love",
      api: "OpenGL",
      status: "Playable",
      executables: ["Balatro.exe"],
      profileSlug: "g2379780_balatro",
      tier3Parity: true,
      regressGate: "Core WGL/GLX gate (createWglContext OK, SwapBuffers >= 640x480)",
      notes: "Verified WGL->GLX rendering, LuaJIT low-2GB allocator, WASAPI audio, Steam Cloud, clean exit."
    },
    {
      title: "Left 4 Dead 2",
      appid: "550",
      engine: "Source (Linux 32-bit / OpenGL)",
      engineSlug: "source",
      api: "OpenGL",
      status: "Playable",
      executables: ["hl2.sh", "hl2_linux"],
      profileSlug: "g550_l4d2",
      tier3Parity: true,
      regressGate: "Linuxulator Source gate (PISCO_LINUX_PIN_PANGO=1, libpisco_lxshim.so, libpdev.so.1)",
      notes: "Native Linux build on FreeBSD Linuxulator via Pisco Linux Runtime (libpisco_lxshim.so, libpdev.so.1, source Pango pins, single-threaded Gallium/Mesa)."
    },
    {
      title: "9 Kings",
      appid: "2784470",
      engine: "Unity (D3D11)",
      engineSlug: "unity",
      api: "D3D11",
      status: "In Progress",
      executables: ["9Kings.exe"],
      profileSlug: "g2784470_9kings",
      tier3Parity: true,
      regressGate: "Core live pixel + audio gate (probe_pixels, min_mean_luma=30, min_non_black_pct=50, min_color_buckets=20)",
      notes: "Conversion from Linux to FreeBSD in progress."
    },
    {
      title: "Phasmophobia",
      appid: "739630",
      engine: "Unity 6 (D3D11)",
      engineSlug: "unity",
      api: "D3D11",
      status: "In Progress",
      executables: ["Phasmophobia.exe"],
      profileSlug: "g739630_phasmophobia",
      tier3Parity: true,
      regressGate: "Bring-up gate (Loaded Level: Main Menu + pixel readback)",
      notes: "Boots to Main Menu via Bitters; WASAPI capture, WinMM, Winsock2, and SAPI 5 voice bring-up in progress."
    },
    {
      title: "DARK SOULS III",
      appid: "374320",
      engine: "FromSoftware (D3D11)",
      engineSlug: "generic",
      api: "D3D11",
      status: "In Progress",
      executables: ["DarkSoulsIII.exe"],
      profileSlug: "g374320_ds3",
      tier3Parity: true,
      regressGate: "Catalog bring-up target (bitters-present-gpu #1)",
      notes: "Early bring-up profile registered across Pisco, Shochu, Bitters, and Tonic."
    },
    {
      title: "Kletka",
      appid: "1699480",
      engine: "UE5 (D3D11/12)",
      engineSlug: "ue5",
      api: "D3D12",
      status: "In Progress",
      executables: [],
      profileSlug: "",
      tier3Parity: false,
      regressGate: "Tracked bring-up",
      notes: "Active bring-up."
    },
    {
      title: "Hunt: Showdown",
      appid: "594650",
      engine: "CryEngine (D3D12)",
      engineSlug: "generic",
      api: "D3D12",
      status: "In Progress",
      executables: [],
      profileSlug: "",
      tier3Parity: false,
      regressGate: "Tracked bring-up",
      notes: "Active bring-up (online anti-cheat unsupported)."
    },
    {
      title: "Lethal Company",
      appid: "1966720",
      engine: "Unity (D3D11)",
      engineSlug: "unity",
      api: "D3D11",
      status: "In Progress",
      executables: [],
      profileSlug: "",
      tier3Parity: false,
      regressGate: "Tracked bring-up",
      notes: "Active bring-up."
    },
    {
      title: "PEAK",
      appid: "3527290",
      engine: "Unity (D3D11)",
      engineSlug: "unity",
      api: "D3D11",
      status: "In Progress",
      executables: [],
      profileSlug: "",
      tier3Parity: false,
      regressGate: "Tracked bring-up",
      notes: "Active bring-up."
    },
    {
      title: "The Binding of Isaac: Rebirth",
      appid: "250900",
      engine: "Custom (OpenGL)",
      engineSlug: "generic",
      api: "OpenGL",
      status: "In Progress",
      executables: [],
      profileSlug: "",
      tier3Parity: false,
      regressGate: "Tracked bring-up",
      notes: "Active bring-up."
    },
    {
      title: "Castle Crashers",
      appid: "204360",
      engine: "Custom (32-bit D3D9)",
      engineSlug: "generic",
      api: "D3D9",
      status: "In Progress",
      executables: [],
      profileSlug: "",
      tier3Parity: false,
      regressGate: "Tracked bring-up",
      notes: "Active bring-up."
    },
    {
      title: "Deep Rock Galactic",
      appid: "548430",
      engine: "UE4 (D3D11)",
      engineSlug: "ue4",
      api: "D3D11",
      status: "Broken",
      executables: ["FSD.exe", "FSD-Win64-Shipping.exe"],
      profileSlug: "g548430_drg",
      tier3Parity: true,
      regressGate: "Bring-up pixel gate (bitters-present-gpu #120, min_color_buckets=50)",
      notes: "Broken for now; requires significant work to get running reliably."
    },
    {
      title: "ARC Raiders",
      appid: "1808500",
      engine: "UE5 (D3D12)",
      engineSlug: "ue5",
      api: "D3D12",
      status: "Not Supported",
      executables: ["PioneerGame.exe"],
      profileSlug: "",
      tier3Parity: false,
      regressGate: "Unsupported (Denuvo Anti-Cheat)",
      notes: "Will not be supported due to Denuvo Anti-Cheat."
    },
    {
      title: "Destiny 2",
      appid: "1085660",
      engine: "Tiger (D3D11)",
      engineSlug: "generic",
      api: "D3D11",
      status: "Not Supported",
      executables: ["destiny2.exe"],
      profileSlug: "",
      tier3Parity: false,
      regressGate: "Unsupported (anti-cheat policy)",
      notes: "Will not be supported due to Bungie's anti-cheat policy hostile to Linux and FreeBSD gaming."
    }
  ],

  roadmap: [
    { title: "Silent Hill 2", appid: "2124490", engine: "UE5 / D3D12" },
    { title: "Silent Hill: Townfall", appid: "1636440", engine: "UE5" },
    { title: "Sons of the Forest", appid: "1326470", engine: "Unity / D3D11" },
    { title: "Europa Universalis V", appid: "3450310", engine: "Clausewitz / D3D12" },
    { title: "Victoria 3", appid: "529340", engine: "Clausewitz" },
    { title: "The Outlast Trials", appid: "1304930", engine: "UE4 / D3D12" },
    { title: "Stardew Valley", appid: "413150", engine: "MonoGame / XNA" },
    { title: "How to Fish", appid: "4001890", engine: "Indie" },
    { title: "Sekiro", appid: "814380", engine: "FromSoftware / D3D11" },
    { title: "Elden Ring", appid: "1245620", engine: "FromSoftware / D3D12" }
  ],

  regressCatalog: [
    { title: "Cuphead", appid: "268910", engine: "Unity (D3D9/11)" },
    { title: "Among Us", appid: "945360", engine: "Unity IL2CPP" },
    { title: "Castle Crashers", appid: "204360", engine: "32-bit D3D9" },
    { title: "NieR:Automata", appid: "524220", engine: "Platinum D3D11" },
    { title: "NieR Replicant ver.1.22474487139", appid: "1113560", engine: "D3D11" },
    { title: "Abiotic Factor", appid: "427410", engine: "UE5 (D3D12)" },
    { title: "Deadlock", appid: "1422450", engine: "Source 2 (Vulkan)" },
    { title: "Warframe", appid: "230410", engine: "Evolution Engine (D3D12)" },
    { title: "Left 4 Dead 2", appid: "550", engine: "Source 32-bit (D3D9)" }
  ],

  stack: [
    {
      name: "pisco",
      tier: "Control Plane",
      lang: "H / Zig",
      role: "Steam Play launcher (Windows & Linux modes), prefix manager, Linuxulator shims (libpisco_lxshim.so, libpdev.so.1), pisco-clean, and pisco-regress.",
      url: "https://github.com/buntatoes/pisco"
    },
    {
      name: "shochu",
      tier: "NT / Win32 Runtime",
      lang: "H / Asm",
      role: "Standalone PE64 & WoW64 loader, shochuserver daemon, X11/Wayland WSI, WASAPI audio, WinSock2, and evdev gamepad input.",
      url: "https://github.com/buntatoes/shochu"
    },
    {
      name: "bitters",
      tier: "Graphics & Shaders",
      lang: "Zig / H",
      role: "DXBC -> SPIR-V 1.6 compiler and Direct3D 8-12 / DXGI -> Vulkan 1.4 PE DLLs.",
      url: "https://github.com/buntatoes/bitters"
    },
    {
      name: "tonic",
      tier: "Speech Runtime",
      lang: "H",
      role: "SAPI 5 (sapi.dll) speech runtime built from scratch in H: Klatt TTS, MFCC/DTW ASR, and host speechd bridge.",
      url: "https://github.com/buntatoes/tonic"
    },
    {
      name: "coupe",
      tier: "Geometry Math",
      lang: "H",
      role: "C-ABI drop-in replacement for libgraphene-1.0 (2D/3D/4D vectors, matrices, SIMD).",
      url: "https://github.com/buntatoes/coupe"
    },
    {
      name: "potato",
      tier: "XR Bridge",
      lang: "Zig / Asm",
      role: "OpenXR 1.1 loader (libopenxr_loader.so) and Windows-to-FreeBSD/Linux XR runtime bridge.",
      url: "https://github.com/buntatoes/potato"
    },
    {
      name: "tumbler",
      tier: "AV1 Decoder",
      lang: "Zig / Asm",
      role: "C-ABI drop-in libdav1d v7 video decoder used by media/GStreamer pipelines.",
      url: "https://github.com/buntatoes/tumbler"
    }
  ],

  launchFlags: [
    {
      key: "PISCO_LOG",
      value: "1",
      label: "PISCO_LOG=1",
      desc: "Enable Pisco launcher and runtime diagnostic logging.",
      defaultOn: true
    },
    {
      key: "BITTERS_TRACE",
      value: "1",
      label: "BITTERS_TRACE=1",
      desc: "Trace DXGI/D3D swapchain creation, draws, and Vulkan presentation frames.",
      defaultOn: false
    },
    {
      key: "PISCO_ENABLE_WAYLAND",
      value: "1",
      label: "PISCO_ENABLE_WAYLAND=1",
      desc: "Opt into Shochu's native Wayland WSI backend instead of X11/XWayland.",
      defaultOn: false
    },
    {
      key: "PROTON_USE_SHOCHUGFX",
      value: "1",
      label: "PROTON_USE_SHOCHUGFX=1",
      desc: "Route graphics through Shochu's integrated Bitters/Vulkan path.",
      defaultOn: false
    },
    {
      key: "PROTON_USE_WOW64",
      value: "1",
      label: "PROTON_USE_WOW64=1",
      desc: "Force WoW64 mode for 32-bit PE32 binaries on x86_64.",
      defaultOn: false
    },
    {
      key: "PISCO_FPS_LIMIT",
      value: "60",
      label: "PISCO_FPS_LIMIT=60",
      desc: "Cap Bitters presentation frame rate (forwarded as BITTERS_MAX_FPS).",
      defaultOn: false,
      editable: true
    },
    {
      key: "TONIC_NO_HOST_SPEECH",
      value: "1",
      label: "TONIC_NO_HOST_SPEECH=1",
      desc: "Disable host speech-dispatcher bridge and use built-in Tonic synthesis only.",
      defaultOn: false
    },
    {
      key: "PISCO_NO_HOST_GST_PLUGINS",
      value: "1",
      label: "PISCO_NO_HOST_GST_PLUGINS=1",
      desc: "Isolate GStreamer plugin loading from host system directories.",
      defaultOn: false
    },
    {
      key: "SHOCHU_MONO_TRACE",
      value: "E:System.NotImplementedException",
      label: "SHOCHU_MONO_TRACE",
      desc: "Trace managed NotImplementedException throws in Unity/Mono titles.",
      defaultOn: false
    },
    {
      key: "PISCO_NO_LXSHIM",
      value: "1",
      label: "PISCO_NO_LXSHIM=1",
      desc: "Disable libpisco_lxshim.so syscall/sysfs preload in Pisco Linux Runtime mode.",
      defaultOn: false
    },
    {
      key: "PISCO_NO_LXPDEV",
      value: "1",
      label: "PISCO_NO_LXPDEV=1",
      desc: "Disable libpdev.so.1 (libudev.so.1/libudev.so.0) device enumeration in Linux mode.",
      defaultOn: false
    },
    {
      key: "PISCO_NO_LX_PULSE",
      value: "1",
      label: "PISCO_NO_LX_PULSE=1",
      desc: "Bypass PulseAudio socket detection and force OSS/ALSA fallback in Linux mode.",
      defaultOn: false
    }
  ],

  sampleLogs: {
    balatro: `[pisco] appid=2379780 engine=sdl_love arch=x86_64
[shochu-pe] loaded Balatro.exe (entry=0x140001500)
[shochu-gl] createWglContext OK (vendor=AMD RADV, gl=4.6)
[wasapi] PipeWire/ALSA clock-locked 48000 Hz (empty=0 epipe=0 ovf=0)
[shochu-gl] SwapBuffers #1 (1920x1080)
[shochu-gl] SwapBuffers #120 (1920x1080)
[pisco] process exited cleanly status=0`,

    phasmophobia: `[pisco] appid=739630 engine=unity arch=x86_64
[shochu-pe] loaded Phasmophobia.exe (Unity 6 IL2CPP)
[bitters-d3d11] vkCreateSwapchain 1920x1080 (RADV)
[bitters-present-gpu #1]: luma=38 nonblack=92% buckets=74
[tonic] sapi.dll initialized (Klatt TTS + MFCC/DTW ASR)
fixme: winsock2: WSAIoctl option 0x98000010 stub
[Unity] Loaded Level: Main Menu
[bitters-present-gpu #145]: luma=42 nonblack=96% buckets=99`,

    crash: `[pisco] appid=374320 engine=generic arch=x86_64
[shochu-pe] loaded DarkSoulsIII.exe
[bitters-d3d11] SPIR-V 1.6 lowering shader_0x44a1
fixme: dinput8: IDirectInputDevice8_SetCooperativeLevel stub
err: vulkan: RenderTexture.Create failed: format unsupported for random writes
shochu-seh: unhandled exception code=0xc0000005 addr=0x7ff612048810`
  }
};
