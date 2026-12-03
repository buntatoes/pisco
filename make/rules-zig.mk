# parameters:
#   $(1): lowercase package name
#   $(2): uppercase package name
#   $(3): build target arch
#   $(4): build target os
#
define create-rules-zig
$(call create-rules-common,$(1),$(2),$(3),$(4))
ifneq ($(findstring $(3)-$(4),$(ARCHS)),)

$$($(2)_SRC)/build.zig: | $$(OBJ)/.$(1)-post-source
$$(OBJ)/.$(1)-$(3)-configure: $$($(2)_SRC)/build.zig
	@echo ":: configuring $(1)-$(3)..." >&2
	touch $$@

$$(OBJ)/.$(1)-$(3)-build:
	@echo ":: building $(1)-$(3)..." >&2
	cd "$$($(2)_SRC)" && \
	zig build \
	    -Doptimize=ReleaseSafe \
	    -Dglibc-compat=true \
	    -Dtarget="$$($(3)-$(4)_ZIG_TARGET)" \
	    --cache-dir "$$($(2)_$(3)_OBJ)/zig-cache" \
	    --prefix "$$($(2)_$(3)_DST)" \
	    --prefix-lib-dir "lib/$$($(3)-$(4)_LIBDIR)" \
	    $$($(3)-$(4)_ZIG_ARGS) \
	    $$($(2)_ZIG_ARGS) \
	    $$($(2)_$(3)_ZIG_ARGS)
	mkdir -p "$$($(2)_$(3)_LIBDIR)/$$($(3)-$(4)_LIBDIR)/pkgconfig"
	if [ -d "$$($(2)_$(3)_LIBDIR)/pkgconfig" ]; then \
	    mv -f "$$($(2)_$(3)_LIBDIR)/pkgconfig/"*.pc "$$($(2)_$(3)_LIBDIR)/$$($(3)-$(4)_LIBDIR)/pkgconfig/" 2>/dev/null || true; \
	    rmdir "$$($(2)_$(3)_LIBDIR)/pkgconfig" 2>/dev/null || true; \
	fi
	for pc in "$$($(2)_$(3)_LIBDIR)/$$($(3)-$(4)_LIBDIR)/pkgconfig/"*.pc; do \
	    [ -f "$$$$pc" ] || continue; \
	    sed -i \
	        -e 's|^prefix=$$$${pcfiledir}/\.\./\.\.$$$$|prefix=$$$${pcfiledir}/../../..|' \
	        -e 's|^libdir=$$$${exec_prefix}/lib$$$$|libdir=$$$${exec_prefix}/lib/$$($(3)-$(4)_LIBDIR)|' \
	        "$$$$pc"; \
	done
	touch $$@
endif
endef

rules-zig = $(call create-rules-zig,$(1),$(call toupper,$(1)),$(2),$(3))

i386-unix_ZIG_TARGET := x86-linux-gnu
x86_64-unix_ZIG_TARGET := x86_64-linux-gnu
aarch64-unix_ZIG_TARGET := aarch64-linux-gnu
