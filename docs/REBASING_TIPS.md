# Updating Submodules & Prefix Versions

## Updating Companion Submodules

1. Advance each repo on its target branch (`Shochu`, `bitters`, `tonic`, `coupe`, `potato`, `tumbler`).
2. Pull updated pointers in Pisco:
   ```bash
   git submodule update --remote Shochu bitters tonic coupe potato tumbler
   ```
3. Build and run unit and regression checks:
   ```bash
   hlc test -I h h/tests
   zig build -Doptimize=ReleaseSafe -Dglibc-compat=true && zig build test
   zig-out/bin/pisco-regress -skip-live
   ```

## Bumping the Prefix Version

When a Shochu, Bitters, Tonic, or `default_pfx` change alters Windows prefix layout, registry hives, or system DLL symlinks, increment `current_prefix_version` in `h/internal/launcher.hln` so user prefixes auto-refresh on next launch.
