# Vodka native toolchain helper rules for Pisco.
# Uses Vodka's Zig-built vodka-build binary to mark PE builtins.

make-builtin = $(VODKA_ZIG_OUT)/bin/vodka-build --builtin $(1)
