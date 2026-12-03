# How Controllers Work in Pisco & Vodka

Windows games can access controllers through five main APIs: **XInput**, **DirectInput** (`dinput` / `dinput8`), **WinMM** (`winmm`), **HID** (`hid`), and **Raw Input** (`user32`).

## Current Vodka Input Architecture

Vodka implements Windows controller and joystick APIs directly in pure Zig without depending on legacy SDL2 or virtual HID kernel-driver bridges:

```text
                ----------
               | game.exe |
                ----------
               /  | |  |  \
              /   | |  |   \        Windows PE Application
    *********/****|*|**|****\***********************************
             |    | |   \    \      Vodka PE DLLs (vodka/src/dlls/)
             |    | |    |    \
    +----------+ +---+ +---------+ +-------+
    |xinput1_4 | |hid| |dinput / | | winmm |  (xinput1_4.zig,
    |xinputuap | |   | |dinput8  | |joy_cpl|   audio_input/*,
    +----------+ +---+ +---------+ +-------+   dinput8.zig, winmm.zig)
          \        \        |        /
           \        \       |       /
    +----------------------------------------+
    | Vodka ntdll.so Unix Input Thunks       |
    | (vodka/src/ntdll/net_input_thunks.zig) |
    +----------------------------------------+
                        |            Vodka / Linux Boundary
    ********************|***************************************
                        |            Linux Kernel
               +-------------------------------------+
               | /dev/input/event* (evdev+FF_RUMBLE) |
               | /dev/input/js* (legacy joydev)      |
               +-------------------------------------+
                        |
                   ==========
                  | Hardware |
                   ==========
```

### Key Implementation Details

- **XInput (`xinput1_4.dll` / `xinputuap.dll`)**: Handled via Vodka's native Unix boundary thunks in `Vodka/vodka/src/ntdll/net_input_thunks.zig`, which scan Linux **`/dev/input/event*` (`evdev`)** devices (mapping standard Linux gamepad buttons `BTN_SOUTH`..`BTN_TR2`, analog sticks `ABS_X`/`ABS_Y`/`ABS_RX`/`ABS_RY`, triggers `ABS_Z`/`ABS_RZ`, and D-pad `ABS_HAT0X`/`ABS_HAT0Y`) with **`FF_RUMBLE`** force-feedback ioctls for `XInputSetState`, plus `/dev/input/js*` joystick fallback. This unlocks **Xbox Series / One / 360**, **Sony DualSense / DualShock 4**, **Nintendo Switch Pro**, and **PC handheld** (Steam Deck, ROG Ally, Legion Go) controllers with rumble out of the box.
- **DirectInput, HID, WinMM & Auxiliary Input Modules**: Exposed via Vodka's cross-compiled PE DLLs under `Vodka/vodka/src/dlls/` (`dinput8.zig`, `winmm.zig`, `xinput1_4.zig`) and `Vodka/vodka/src/dlls/audio_input/` (`dinput.zig`, `hid.zig`, `joy_cpl.zig`, `xinputuap.zig`, `audio_input_core.zig`).
- **Steam Input**: When launching through Steam, Steam Input virtual controllers appear as standard Linux `evdev` / `js` devices under `/dev/input/`, allowing mapped gamepads to work through Vodka's XInput path without extra configuration.
- **Permissions**: Ensure your Linux user account has read/write access to `/dev/input/event*` (required for `evdev` + `FF_RUMBLE` haptics) and read access to `/dev/input/js*` / `/dev/hidraw*` via standard `input` group or Steam udev rules.

## Troubleshooting

- Verify Linux detects your controller: `ls -la /dev/input/event* /dev/input/js*`
- Run a game with `PISCO_LOG=1 %command%` if controller initialization or rumble fails, and include your controller model and Steam Input setting when reporting an issue.
