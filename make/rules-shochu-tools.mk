# Shochu native toolchain helper rules for Pisco.
# Uses Shochu's Zig-built shochu-build binary to mark PE builtins.

make-builtin = $(SHOCHU_ZIG_OUT)/bin/shochu-build --builtin $(1)
