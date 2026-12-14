# PRIME / Multi-GPU Offload

Assumes native DRM/PRIME graphics drivers are configured on your FreeBSD or Linux host (on Linux, see [Arch Wiki PRIME](https://wiki.archlinux.org/index.php/PRIME) or [Debian NVIDIA Optimus](https://wiki.debian.org/NVIDIA%20Optimus)).

## Automatic Offload (`h/internal/gpu_vendors.hln`)

At launch (in both Windows and Linux modes), Pisco inspects `/sys/bus/pci/devices` — falling back on FreeBSD to DRM char entries in `/compat/linux/sys/dev/char` and `/sys/dev/char` (`226:*`) — and applies user-overridable hybrid defaults:
- **Hybrid proprietary NVIDIA (`nvidia`):** `__NV_PRIME_RENDER_OFFLOAD=1`, `__VK_LAYER_NV_optimus=NVIDIA_only`, `__GLX_VENDOR_LIBRARY_NAME=nvidia`.
- **Hybrid discrete AMD (`amdgpu`) or Intel Arc (`xe`/`i915`):** `DRI_PRIME=1`.

Bitters prioritizes discrete Vulkan GPUs automatically (with `SHOCHU_HIDE_NVIDIA_GPU` / `SHOCHU_HIDE_AMD_GPU` overrides).

## Manual Steam Launch Options

| Scenario | Launch Options |
| :--- | :--- |
| AMD / Intel Mesa OpenGL or Vulkan | `DRI_PRIME=1 %command%` |
| Explicit Mesa Vulkan device | `DRI_PRIME=1 MESA_VK_DEVICE_SELECT=<vendor:device> %command%` (list via `MESA_VK_DEVICE_SELECT=list vulkaninfo`) |
| NVIDIA OpenGL offload | `__NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia %command%` |
| NVIDIA Vulkan offload | `__NV_PRIME_RENDER_OFFLOAD=1 __VK_LAYER_NV_optimus=NVIDIA_only %command%` |

## Troubleshooting

- Try disabling in-game vsync if PRIME causes stutters or freezes.
- Verify selected adapter with `PISCO_LOG=1 SHOCHUDEBUG=+d3d BITTERS_TRACE=1 %command%` and check `steam-$APPID.log` (remove logging flags afterward).
