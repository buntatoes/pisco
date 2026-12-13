#See help target below for documentation

ifeq ($(build_name),)
    _build_name := Pisco
else
    _build_name := $(build_name)
endif

ifeq ($(_build_name),)
    $(error ERROR: Unable to auto-detect build name. Check out a branch or specify with "build_name=...")
endif

# remove special chars
override _build_name := $(shell echo $(_build_name) | tr -dc '[:alnum:] ._-')

BUILD_ROOT := build

# make doesn't handle spaces well... replace them with underscores in paths
BUILD_DIR := $(BUILD_ROOT)/build-$(shell echo $(_build_name) | sed -e 's/ /_/g')
STEAM_DIR := $(HOME)/.steam/root

ifeq ($(build_name),)
    DEPLOY_DIR := $(shell git describe --tags --always --exclude proton-sdk*)
else
    DEPLOY_DIR := $(_build_name)
endif

ifneq ($(module),)
    ifneq ($(findstring .drv,$(module)),)
        MODULE_PEFILE := $(module)
        MODULE_SOFILE := $(subst .drv,.so,$(module))
    else ifneq ($(findstring .sys,$(module)),)
        MODULE_PEFILE := $(module)
        MODULE_SOFILE := $(subst .sys,.so,$(module))
    else
        MODULE_PEFILE := $(module).dll
        MODULE_SOFILE := $(module).so
    endif
endif

ifneq ($(unstripped),)
    UNSTRIPPED := UNSTRIPPED_BUILD=1
    DEPLOY_DIR := $(DEPLOY_DIR)_unstripped
endif

CONFIGURE_CMD := ../../configure.sh \
	--build-name="$(_build_name)"

ifneq ($(protonsdk_version),)
CONFIGURE_CMD += --proton-sdk-image=registry.gitlab.steamos.cloud/proton/steamrt4/sdk/x86_64:$(protonsdk_version)
else
protonsdk_version := $(shell grep -m1 '^[[:space:]]*STEAMRT_IMAGE ' Makefile.in | xargs echo | cut -d: -f2)
endif

enable_ccache := 1
ifneq ($(enable_ccache),0)
    CONFIGURE_CMD += --enable-ccache
endif

TOPLEVELGOALS := all any clean configure deploy downloads help install module proton protonsdk redist zig test
CONTAINERGOALS := $(filter-out $(TOPLEVELGOALS),$(MAKECMDGOALS))
CONTAINERGOALS := $(filter-out $(BUILD_ROOT)/%,$(CONTAINERGOALS))

all: help
.PHONY: $(TOPLEVELGOALS)

help:
	@echo "Pisco Makefile instructions"
	@echo ""
	@echo "\"Quick start\" Makefile targets:"
	@echo "  install - Install Pisco into current user's Steam installation"
	@echo "  redist - Build a package suitable for manual installation or distribution"
	@echo "           to other users in $(BUILD_ROOT)/ named after the nearest git tag"
	@echo "  deploy - Build Steam deployment files into a directory in $(BUILD_ROOT)/ named"
	@echo "           after the nearest git tag"
	@echo "  clean - Delete the Pisco build directory"
	@echo "  zig - Build native Zig Pisco launcher and helper binaries"
	@echo "  test - Run Pisco Zig unit tests"
	@echo ""
	@echo "Configuration variables:"
	@echo "  build_name - The name of the build, will be displayed in Steam. Defaults to"
	@echo "               Pisco. A new build dir will be created for each build_name,"
	@echo "               so if you override this, remember to always set it!"
	@echo "               Current build name: $(_build_name)"
	@echo "  unstripped - Set to non-empty to avoid stripping installed library files."
	@echo "  enable_ccache - Enabled by default, set to 0 prior to configuring to disable ccache."
	@echo ""
	@echo "Development targets:"
	@echo "  configure - Configure Pisco build directory"
	@echo "  proton - Build Pisco dist tree"
	@echo ""
	@echo "  The following targets are development targets only useful after building Pisco."
	@echo "  module - Rebuild a single Shochu module and copy into $(BUILD_ROOT)/<module>/."
	@echo "           Specify module variable: make module=kernel32 module"
	@echo "  bitters - Rebuild Bitters and copy it into $(BUILD_ROOT)/."
	@echo "  tonic - Rebuild Tonic and copy it into $(BUILD_ROOT)/."
	@echo ""
	@echo "Examples:"
	@echo "  make install - Build Pisco and install into this user's Steam installation"
	@echo "      using the configured build_name (default: Pisco)."
	@echo ""
	@echo "  make redist - Build a Pisco redistribution package in a tagged directory"
	@echo "      in $(BUILD_ROOT)/."
	@echo ""
	@echo "  make build_name=mytest install - Build Pisco with the tool name \"mytest\" and"
	@echo "      install into this user's Steam installation."
	@echo ""
	@echo "  make build_name=mytest module=dsound module - Build only the dsound module"
	@echo "      in the \"mytest\" build directory and place it into $(BUILD_ROOT)/dsound/."

clean:
	rm -rf $(BUILD_DIR)

zig:
	zig build -Doptimize=ReleaseSafe -Dglibc-compat=true

test:
	zig build test

protonsdk:
	$(MAKE) $(MFLAGS) $(MAKEOVERRIDES) -C docker $(UNSTRIPPED) PROTONSDK_VERSION=$(protonsdk_version) proton

configure: | $(BUILD_DIR)
	if [ ! -e $(BUILD_DIR)/Makefile ]; then \
		(cd $(BUILD_DIR) && $(CONFIGURE_CMD)); \
	fi

ifeq ($(protonsdk_version),local)
configure: protonsdk
endif

proton: configure
	$(MAKE) $(MFLAGS) $(MAKEOVERRIDES) -C $(BUILD_DIR)/ $(UNSTRIPPED) dist && \
	echo "Pisco built locally. Use 'install', 'deploy' or 'redist' targets."

install: configure
	rm -rf $(STEAM_DIR)/compatibilitytools.d/$(_build_name)/files/ #remove pisco's internal files, but preserve user_settings etc from top-level
	$(MAKE) $(MFLAGS) $(MAKEOVERRIDES) -C $(BUILD_DIR)/ $(UNSTRIPPED) install
	echo "Pisco installed to your local Steam installation"

redist: | $(BUILD_ROOT)/$(DEPLOY_DIR)
redist: configure
	rm -rf $(BUILD_ROOT)/$(DEPLOY_DIR)/* && \
	$(MAKE) $(MFLAGS) $(MAKEOVERRIDES) -C $(BUILD_DIR)/ $(UNSTRIPPED) redist && \
	cp -Rf $(BUILD_DIR)/redist/* $(BUILD_ROOT)/$(DEPLOY_DIR) && \
	echo "Pisco build available at $(BUILD_ROOT)/$(DEPLOY_DIR)"

deploy: | $(BUILD_ROOT)/$(DEPLOY_DIR)-deploy
deploy: configure
	rm -rf $(BUILD_ROOT)/$(DEPLOY_DIR)-deploy/* && \
	$(MAKE) $(MFLAGS) $(MAKEOVERRIDES) -C $(BUILD_DIR)/ $(UNSTRIPPED) deploy && \
	cp -Rf $(BUILD_DIR)/deploy/* $(BUILD_ROOT)/$(DEPLOY_DIR)-deploy && \
	echo "Pisco deployed to $(BUILD_ROOT)/$(DEPLOY_DIR)-deploy"

module: | $(BUILD_ROOT)/$(module)/lib/shochu/i386-windows
module: | $(BUILD_ROOT)/$(module)/lib/shochu/i386-unix
module: | $(BUILD_ROOT)/$(module)/lib/shochu/x86_64-windows
module: | $(BUILD_ROOT)/$(module)/lib/shochu/x86_64-unix
module: configure
	$(MAKE) $(MFLAGS) $(MAKEOVERRIDES) -C $(BUILD_DIR)/ $(UNSTRIPPED) module=$(module) module && \
	cp -f $(BUILD_DIR)/obj-shochu-i386/dlls/$(module)/i386-windows/$(MODULE_PEFILE) $(BUILD_ROOT)/$(module)/lib/shochu/i386-windows/ && \
	cp -f $(BUILD_DIR)/obj-shochu-x86_64/dlls/$(module)/x86_64-windows/$(MODULE_PEFILE) $(BUILD_ROOT)/$(module)/lib/shochu/x86_64-windows/ && \
	if [ -e $(BUILD_DIR)/obj-shochu-i386/dlls/$(module)/$(MODULE_PEFILE).so ]; then \
		cp -f $(BUILD_DIR)/obj-shochu-i386/dlls/$(module)/$(MODULE_PEFILE).so $(BUILD_ROOT)/$(module)/lib/shochu/i386-unix/ && \
		cp -f $(BUILD_DIR)/obj-shochu-x86_64/dlls/$(module)/$(MODULE_PEFILE).so $(BUILD_ROOT)/$(module)/lib/shochu/x86_64-unix/; \
	fi
	if [ -e $(BUILD_DIR)/obj-shochu-i386/dlls/$(module)/$(MODULE_SOFILE) ]; then \
		cp -f $(BUILD_DIR)/obj-shochu-i386/dlls/$(module)/$(MODULE_SOFILE) $(BUILD_ROOT)/$(module)/lib/shochu/i386-unix/ && \
		cp -f $(BUILD_DIR)/obj-shochu-x86_64/dlls/$(module)/$(MODULE_SOFILE) $(BUILD_ROOT)/$(module)/lib/shochu/x86_64-unix/; \
	fi

any $(CONTAINERGOALS): configure
	$(MAKE) $(MFLAGS) $(MAKEOVERRIDES) -C $(BUILD_DIR)/ $(UNSTRIPPED) $(CONTAINERGOALS)

bitters: | $(BUILD_ROOT)/bitters/lib/shochu/bitters
bitters: any
	cp -rf $(BUILD_DIR)/dist/files/lib/shochu/bitters/* $(BUILD_ROOT)/bitters/lib/shochu/bitters/

tonic: | $(BUILD_ROOT)/tonic/lib/shochu/tonic
tonic: any
	cp -rf $(BUILD_DIR)/dist/files/lib/shochu/tonic/* $(BUILD_ROOT)/tonic/lib/shochu/tonic/

battleye: | $(BUILD_ROOT)/battleye/v1/lib/shochu/i386-windows
battleye: | $(BUILD_ROOT)/battleye/v1/lib/shochu/i386-unix
battleye: | $(BUILD_ROOT)/battleye/v1/lib/shochu/x86_64-windows
battleye: | $(BUILD_ROOT)/battleye/v1/lib/shochu/x86_64-unix
battleye: any
	cp -f $(BUILD_DIR)/dist-battleye/v1/lib/shochu/i386-windows/beclient.dll $(BUILD_ROOT)/battleye/v1/lib/shochu/i386-windows/ && \
	cp -f $(BUILD_DIR)/dist-battleye/v1/lib/shochu/i386-unix/beclient.dll.so $(BUILD_ROOT)/battleye/v1/lib/shochu/i386-unix/ && \
	cp -f $(BUILD_DIR)/dist-battleye/v1/lib/shochu/x86_64-windows/beclient_x64.dll $(BUILD_ROOT)/battleye/v1/lib/shochu/x86_64-windows/ && \
	cp -f $(BUILD_DIR)/dist-battleye/v1/lib/shochu/x86_64-unix/beclient_x64.dll.so $(BUILD_ROOT)/battleye/v1/lib/shochu/x86_64-unix/

$(BUILD_ROOT)/%:
	mkdir -p $@
