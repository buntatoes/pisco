Pisco Debugging Tips For Linux / Vodka Developers
=================================================

Table Of Contents
-----------------

- [Debug Pisco Builds](#debug-pisco-builds)
- [Attaching A Debugger](#attaching-a-debugger)
- [Attaching Before The Program Starts](#attaching-before-the-program-starts)
- [Getting Shell Inside Of The Steam Runtime](#getting-shell-inside-of-the-steam-runtime)
- [Starting A Different Binary](#starting-a-different-binary)
  - [Substitution](#substitution)
  - [Pressure-Vessel Shell](#pressure-vessel-shell)


Debug Pisco Builds
------------------

Debug builds preserve unstripped symbols and should be used for live GDB
debugging sessions.

To build an unstripped Pisco installation locally, run the following on a clean
build directory (see [README.md#building-from-source](../README.md#building-from-source)):

```bash
make unstripped=1 install
```

Or inside an out-of-tree build directory:

```bash
make UNSTRIPPED_BUILD=1 install
```

For standalone Zig development and unit debugging without containers, compile
with Zig's default `Debug` optimization mode (`zig build`) so DWARF symbols are
preserved in `zig-out/bin/`.


Attaching A Debugger
--------------------

Running GDB and attaching to a running `.exe` works directly:

```
$ ps aux | grep Game
2263566 ?        tsl    0:09 Z:\home\<user>\.local\share\Steam\steamapps\common\Game\Game.exe

$ gdb
GNU gdb (GDB) 14.1
...
(gdb) attach 2263566
Attaching to process 2263566
[New LWP 2263569]
...
0x000075dce0cd788d in ?? ()
```

With Pisco / Vodka, GDB loads symbols automatically when running unstripped
debug builds.

**NOTE: using an unstripped debug Pisco build will greatly improve the backtrace quality.**

You can attach GDB directly to a running process and inspect backtraces across
PE / Unix boundaries:

```
(gdb) bt
#0  0x000075dce0cd788d in ?? ()
#1  0x000075dcdf26e842 in futexWait (timeout=0x0, val=0, addr=0x75dcdd8383e0) at ../Vodka/vodka/src/ntdll/win32_deep_thunks.zig:392
#2  0x000075dcdf26ec10 in thunkSleepConditionVariableSRW (cv=0x4850970, lock=0x4850908, timeout_ms=4294967295, flags=0) at ../Vodka/vodka/src/ntdll/win32_deep_thunks.zig:408
#3  0x000000007b061e41 in SleepConditionVariableSRW (cv=0x4850970, srw=0x4850908, timeout_ms=4294967295, flags=0) at ../Vodka/vodka/src/dlls/kernelbase.zig:258
#4  0x000000007b6146ed in SleepConditionVariableSRW (cv=0x4850970, srw=0x4850908, timeout_ms=4294967295, flags=0) at ../Vodka/vodka/src/dlls/kernel32.zig:310
#5  0x0000000140042a10 in ?? ()
```


Attaching Before The Program Starts
-----------------------------------

Launch the software with `PROTON_WAIT_ATTACH=1 %command%` set as the launch
command in the game's properties. The `steam.exe` shim will wait for a debugger
to attach and only then launch the target executable.

Make sure that you follow child processes:

```
set follow-fork-mode child
```


Getting Shell Inside Of The Steam Runtime
-----------------------------------------

Set your launch options to:

```
PROTON_LOG=1 STEAM_COMPAT_LAUNCHER_SERVICE=proton %command%
```

Then in `steam-$GAMEID.log` you should see output similar to:

```
Starting program with command-launcher service.

To run commands in the per-app container, use a command like:

$HOME/.local/share/Steam/steamapps/common/SteamLinuxRuntime_sniper/pressure-vessel/bin/steam-runtime-launch-client \
	--bus-name=:1.307 \
	--directory='' \
	-- \
	bash
```

After invoking it you end up in a shell with the runtime environment variables,
including `VODKAPREFIX`, set so you can invoke `vodka` directly, e.g.:

```
$ vodka vodkadbg
Vodka-dbg> info process
 pid      threads  executable (all id:s are in hex)
 0000028c 1        'start.exe'
 0000029c 1        \_ 'vodkadbg.exe'
=000002a4 1           \_ 'vodkadbg.exe'
 00000294 2        \_ 'conhost.exe'
 00000030 10       'services.exe'
 000000e4 6        \_ 'rpcss.exe'
 000000b0 3        \_ 'svchost.exe'
 00000094 6        \_ 'plugplay.exe'
 00000064 9        \_ 'vodkadevice.exe'
 0000003c 8        \_ 'vodkadevice.exe'
 00000020 3        'steam.exe'
 00000128 62       \_ 'Game.exe'
 000000d0 3        \_ 'explorer.exe'
 0000010c 3           \_ 'tabtip.exe'
```

**NOTE:** If you need a predictable bus name instead of the unique connection
name (the `:1.307` in the example above), use `com.steampowered.App1234567`
where `1234567` is the Steam App ID for the title you are debugging.

You can use a tool like `qdbus` to list available bus names.


Starting A Different Binary
---------------------------

If you want to start a different binary than the game's default you can use a
few methods. All of the examples below use `vodkacfg`.


### Substitution

You can use the following launch option:

```
echo "%command%" | sed 's/pisco waitforexitandrun .*/pisco waitforexitandrun vodkacfg/' | sh
```

The full substitution of `pisco waitforexitandrun .*` is necessary as the
original `%command%` is very long and may contain multiple mentions of `pisco`
or the original binary.


### Pressure-Vessel Shell

[Pressure-vessel][pv] allows spawning an xterm instead of launching Pisco. This
can be accomplished by setting `PRESSURE_VESSEL_SHELL=instead`. Set the launch
option to:

[pv]: https://gitlab.steamos.cloud/steamrt/steam-runtime-tools/-/tree/main/pressure-vessel

```
PRESSURE_VESSEL_SHELL=instead %command%
```

The original command is then contained in `$@`, e.g.:

```
$HOME/.local/share/Steam/steamapps/common/SteamLinuxRuntime_sniper/pressure-vessel/bin/steam-runtime-launcher-interface-0 container-runtime $HOME/.steam/root/compatibilitytools.d/Pisco/pisco waitforexitandrun $HOME/.local/share/Steam/steamapps/common/Game/Game.exe
```

From this point you can invoke the `pisco` launcher directly because all
required environment variables are already set. If you are copying the path
from `$@`, make sure to escape or quote parts that contain spaces.

To start `vodkacfg`:

```
"$HOME/.steam/root/compatibilitytools.d/Pisco/pisco" waitforexitandrun vodkacfg
```
