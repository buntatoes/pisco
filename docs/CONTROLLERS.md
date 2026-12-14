# Controllers in Pisco & Shochu

Pisco handles controller input across both Windows and native Linux games on FreeBSD and Linux hosts without SDL2 virtual HID bridges or external `fakeudev` packages.

## Windows Mode (Shochu)

Shochu implements Windows controller APIs (`XInput`, `DirectInput`, `WinMM`, `HID`, and `Raw Input`) directly in **H** (`h-lang`):

- **PE DLLs (`Shochu/shochu/src/dlls/`):** `xinput1_4.hln`, `dinput8.hln`, `winmm.hln`, and `audio_input/` (`dinput.hln`, `hid.hln`, `joy_cpl.hln`, `xinputuap.hln`).
- **Unix Input Thunks (`Shochu/shochu/src/ntdll/net_input_thunks.hln`):** Reads `/dev/input/event*` (`evdev` + `FF_RUMBLE` haptics) with `/dev/input/js*` fallback. Supports Xbox, DualSense/DS4, Switch Pro, Steam Deck / PC handhelds, and Steam Input virtual controllers.

## Native Linux Mode on FreeBSD (`libpdev.so.1`)

For native Linux games launched through **Pisco Linux Runtime** (`pisco 0.1-linux`), Pisco provides **`libpdev.so.1`** (with `libudev.so.1` and `libudev.so.0` compatibility aliases via `LD_LIBRARY_PATH`):

- Enumerates real `/dev/input/event*` devices directly through `evdev` ioctls (`EVIOCGID`, `EVIOCGNAME`, `EVIOCGBIT`) and exposes standard `libudev` device properties (`ID_INPUT_KEYBOARD`, `ID_INPUT_MOUSE`, `ID_INPUT_TOUCHPAD`, `ID_INPUT_JOYSTICK`, vendor/product IDs, and capability masks) without systemd or external `fakeudev` trees.
- Can be disabled per launch with `PISCO_NO_LXPDEV=1`.

## Permissions & Troubleshooting

- Ensure your user has read/write access to `/dev/input/event*` (for `evdev` + rumble on both FreeBSD and Linux) and read access to `/dev/input/js*` / `/dev/hidraw*`.
- Check device visibility: `ls -la /dev/input/event*` (and `/dev/input/js*` if present).
- Capture logs with `PISCO_LOG=1 %command%` when reporting controller issues.
