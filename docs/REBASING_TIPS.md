# Updating Submodules & Prefix Versions

## Updating Companion Submodules

1. Advance each repo on its target branch (`Shochu`, `bitters`, `tonic`, `coupe`, `potato`, `tumbler`).
2. Pull updated pointers in Pisco:
   ```bash
   git submodule update --remote Shochu bitters tonic coupe potato tumbler
   ```
3. Build and run regression checks:
   ```bash
   zig build -Doptimize=ReleaseSafe -Dglibc-compat=true && zig build test
   zig-out/bin/pisco-regress -skip-live
   ```

## Bumping the Prefix Version

When a Shochu, Bitters, Tonic, or `default_pfx` change alters prefix layout, registry hives, or system DLL symlinks, increment `CurrentPrefixVersion` in `go/internal/launcher/launcher.go` so user prefixes auto-refresh on next launch.
