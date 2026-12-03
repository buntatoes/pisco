# Updating Companion Submodules & Prefix Versions

Pisco orchestrates a standalone **Apache-2.0** Zig stack composed of companion submodules (`Vodka`, `bitters`, `tonic`, `coupe`, `potato`, `tumbler`) plus a small set of kept external dependencies (`gstreamer`, `gst-plugins-rs`, `gst-orc`, `libsoup`, `contrib/wine-gecko`, `contrib/wine-mono`).

## Updating Companion Submodules

1. Advance each companion repository on its own branch (`unstable` for `Vodka`, `bitters`, and `tonic`, promoted to `Vodka_Stable` / `stable` once verified; `main` for `coupe`, `potato`, and `tumbler`).
2. Update the submodule pointer inside Pisco:
   ```bash
   git submodule update --remote Vodka bitters tonic coupe potato tumbler
   ```
3. Build and run host unit tests across the updated tree:
   ```bash
   zig build -Doptimize=ReleaseSafe -Dglibc-compat=true && zig build test
   ```
4. Verify target compatibility (for example **9 Kings** and any active bring-up titles listed in [SUPPORTED_GAMES.md](SUPPORTED_GAMES.md)) before promoting changes.

## Bumping the Prefix Version

Whenever a Vodka, Bitters, Tonic, or `default_pfx` change alters the structure of the default Windows prefix (registry hives, core system DLL links, or prefix layout), increment `CurrentPrefixVersion` in `go/internal/launcher/launcher.go` so existing user prefixes automatically refresh on next launch.
