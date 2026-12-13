# Controllers in Pisco & Shochu

Shochu implements Windows controller APIs (`XInput`, `DirectInput`, `WinMM`, `HID`, and `Raw Input`) directly in Zig without SDL2 or virtual HID kernel bridges.

## Architecture

- **PE DLLs (`Shochu/shochu/src/dlls/`):** `xinput1_4.zig`, `dinput8.zig`, `winmm.zig`, and `audio_input/` (`dinput.zig`, `hid.zig`, `joy_cpl.zig`, `xinputuap.zig`).
- **Unix Input Thunks (`Shochu/shochu/src/ntdll/net_input_thunks.zig`):** Reads Linux `/dev/input/event*` (`evdev` + `FF_RUMBLE` haptics) with `/dev/input/js*` fallback. Supports Xbox, DualSense/DS4, Switch Pro, Steam Deck / PC handhelds, and Steam Input virtual controllers.

## Permissions & Troubleshooting

- Ensure your user has read/write access to `/dev/input/event*` (for `evdev` + rumble) and read access to `/dev/input/js*` / `/dev/hidraw*` (via `input` group or Steam udev rules).
- Check device visibility: `ls -la /dev/input/event* /dev/input/js*`
- Capture logs with `PISCO_LOG=1 %command%` when reporting controller issues.
