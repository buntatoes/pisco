---
How to make Pisco work with PRIME
---

# Setup

## Context

PRIME is a technology that allows one GPU to perform graphics rendering and
another GPU to display the result on the screen.

This document assumes that PRIME / GPU offloading is configured and working
for native software and will touch only on things specific to Pisco.

If you need help with configuring PRIME in the first place you may find the
following resources useful:

 * https://wiki.archlinux.org/index.php/PRIME
 * https://wiki.debian.org/NVIDIA%20Optimus


## Automatic Hybrid GPU Offload (`go/internal/gpu/vendors.go`)

At launch, Pisco inspects `/sys/bus/pci/devices` (including PCI BAR aperture sizes for ReBAR and each GPU's bound `/sys/bus/pci/devices/<dev>/driver` kernel driver) and automatically applies safe, user-overridable PRIME offload defaults when it detects a hybrid laptop or multi-GPU system (an Intel/AMD iGPU paired with a discrete GPU):

- **Hybrid Proprietary NVIDIA (`nvidia` kernel driver):** Automatically sets `__NV_PRIME_RENDER_OFFLOAD=1`, `__VK_LAYER_NV_optimus=NVIDIA_only`, and `__GLX_VENDOR_LIBRARY_NAME=nvidia` unless explicitly overridden by the user. `GBM_BACKEND=nvidia-drm` and `__GL_GSYNC_ALLOWED=1` are only applied when the primary display GPU uses the proprietary `nvidia` driver (never on Mesa `NVK`/`nouveau` or on the iGPU display path).
- **Hybrid Discrete Intel Arc (`xe` / `i915`) or Discrete AMD (`amdgpu`):** Automatically sets `DRI_PRIME=1` unless explicitly overridden by the user.

If you want to override Pisco's automatic selection, any explicit environment variable in Steam Launch Options or `user_settings.json` takes precedence.

## DirectX 8, 9, 10, 11 and 12 (Bitters on Vulkan)

Pisco translates Direct3D 8–12 and DXGI to Vulkan 1.3/1.4 via **Bitters**, and
**most games should default to the discrete GPU out of the box** because discrete
GPUs are prioritized during adapter enumeration (with full Vulkan physical-device
scoring and `VODKA_HIDE_NVIDIA_GPU` / `VODKA_HIDE_AMD_GPU` filtering).

If you have multiple discrete GPUs or the wrong GPU is selected as the
default one and the game doesn't have the means of selecting an adapter, you
can restrict which Vulkan physical device is enumerated using Mesa's
`MESA_VK_DEVICE_SELECT` layer or NVIDIA's Optimus layer (see the Vulkan section below).


## OpenGL

OpenGL workloads can use standard PRIME offloading environment variables.

The two most common PRIME scenarios are covered, but the content should be
enough to troubleshoot and make any other configuration work.

### AMD -> Integrated Intel (Mesa -> Mesa)

In Steam, set your game's Properties -> GENERAL -> LAUNCH OPTIONS to:

    DRI_PRIME=1 %command%

### Nvidia -> Integrated Intel (Nvidia's Proprietary Driver -> Mesa)

In Steam set your game's Properties -> GENERAL -> LAUNCH OPTIONS to:

    __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia %command%


## Vulkan

In case Vulkan games don't allow you to select a GPU or you experience
problems with graphics APIs implemented on top of Vulkan you can limit or
alter the GPU selection.

### AMD -> Integrated Intel (Mesa -> Mesa)

In Steam, set your game's Properties -> GENERAL -> LAUNCH OPTIONS to:

    DRI_PRIME=1 %command%

This will cause the devices to change order, i.e. the first GPU will swap
places with another one.

You can also limit the selection using Mesa's DEVICE_SELECT Vulkan layer. To
list the GPUs:

    $ MESA_VK_DEVICE_SELECT=list vulkaninfo
    selectable devices:
      GPU 0: 1002:67df "AMD RADV POLARIS10 (ACO)" discrete GPU 0000:01:00.0
      GPU 1: 8086:412 "Intel(R) HD Graphics 4600 (HSW GT2)" integrated GPU 0000:00:02.0

Then set the launch options using one of the vendor and product ids, e.g.:

    DRI_PRIME=1 MESA_VK_DEVICE_SELECT=1002:67df %command%


### Nvidia -> Integrated Intel (Nvidia's Proprietary Driver -> Mesa)

In Steam set your game's Properties -> GENERAL -> LAUNCH OPTIONS to:

    __NV_PRIME_RENDER_OFFLOAD=1 __VK_LAYER_NV_optimus=NVIDIA_only %command%

This will load the Optimus Vulkan layer and use it to limit the GPU selection
to NVIDIA only. Using `non_NVIDIA_only` will do the opposite.


# Troubleshooting

## Performance

Having vsync enabled in-game is known to cause problems in PRIME
configurations. If you experience poor framerates / freezes try disabling
vsync.

## Device selection

To make sure that all libraries have selected the correct GPU you can check
the logs.

In the game's properties set the following 'LAUNCH OPTIONS':

    PISCO_LOG=1 VODKADEBUG=+d3d BITTERS_TRACE=1 %command%

After running the game, you should find a file named `steam-$APPID.log` in your
Home directory.

Inspect the startup diagnostic header (`go/internal/gpu/vendors.go`) and Bitters adapter enumeration lines in the log to verify which Vulkan physical device (`VendorId` / `DeviceId` / device name) was selected.

Refer to the main README and each project's own documentation for more details
on logging. Extra logging can impact game performance. Make sure that you
clear your 'LAUNCH OPTIONS' after troubleshooting.
