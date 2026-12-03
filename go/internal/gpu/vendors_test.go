// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package gpu

import (
	"os"
	"path/filepath"
	"testing"
)

func TestParseSysfsAndPCIResource(t *testing.T) {
	if id, ok := ParseSysfsHexID("0x10de\n"); !ok || id != 0x10DE {
		t.Fatalf("expected 0x10DE, got %x %v", id, ok)
	}
	if !IsDisplayControllerClass("0x030000\n") || !Is3DControllerClass("0x030200\n") || IsDisplayControllerClass("0x020000\n") {
		t.Fatalf("unexpected class parsing")
	}

	rebar16G := "0x00000000fc000000 0x00000000fcffffff 0x0000000000040200\n" +
		"0x0000000400000000 0x00000007ffffffff 0x000000000014220c\n"
	if got := ParsePCIResourceVRAMBarBytes(rebar16G); got != 16*1024*1024*1024 {
		t.Fatalf("expected 16 GiB BAR, got %d", got)
	}
	if ParseKernelDriverFromSymlinkTarget("../../../../bus/pci/drivers/nvidia") != DriverNvidia {
		t.Fatalf("expected nvidia driver")
	}
}

func TestHybridTopologyAndVendorEnvDefaults(t *testing.T) {
	tmp := t.TempDir()
	igpuDir := filepath.Join(tmp, "0000:00:02.0")
	dgpuDir := filepath.Join(tmp, "0000:03:00.0")
	_ = os.MkdirAll(igpuDir, 0o755)
	_ = os.MkdirAll(dgpuDir, 0o755)

	_ = os.WriteFile(filepath.Join(igpuDir, "class"), []byte("0x030000\n"), 0o644)
	_ = os.WriteFile(filepath.Join(igpuDir, "vendor"), []byte("0x8086\n"), 0o644)
	_ = os.WriteFile(filepath.Join(igpuDir, "device"), []byte("0x7d55\n"), 0o644)
	_ = os.WriteFile(filepath.Join(igpuDir, "boot_vga"), []byte("1\n"), 0o644)
	_ = os.Symlink("../../../../bus/pci/drivers/i915", filepath.Join(igpuDir, "driver"))

	_ = os.WriteFile(filepath.Join(dgpuDir, "class"), []byte("0x030200\n"), 0o644)
	_ = os.WriteFile(filepath.Join(dgpuDir, "vendor"), []byte("0x10de\n"), 0o644)
	_ = os.WriteFile(filepath.Join(dgpuDir, "device"), []byte("0x2860\n"), 0o644)
	_ = os.WriteFile(filepath.Join(dgpuDir, "boot_vga"), []byte("0\n"), 0o644)
	_ = os.Symlink("../../../../bus/pci/drivers/nvidia", filepath.Join(dgpuDir, "driver"))
	_ = os.WriteFile(filepath.Join(dgpuDir, "resource"), []byte(
		"0x00000000fc000000 0x00000000fcffffff 0x0000000000040200\n"+
			"0x0000006000000000 0x00000061ffffffff 0x000000000014220c\n",
	), 0o644)

	topo, ok := DetectSystemTopologyInDir(tmp)
	if !ok || !topo.IsHybrid || topo.HybridMode != HybridNvidiaPRIME || topo.Primary.Vendor != VendorNvidia || !topo.Primary.ReBAREnabled {
		t.Fatalf("unexpected optimus topology: %+v ok=%v", topo, ok)
	}
	plan := BuildEnvDefaultsForTopology(topo)
	if _, hasGBM := plan.Get("GBM_BACKEND"); hasGBM {
		t.Fatalf("hybrid optimus must not set GBM_BACKEND")
	}
	if v, _ := plan.Get("__NV_PRIME_RENDER_OFFLOAD"); v != "1" {
		t.Fatalf("expected __NV_PRIME_RENDER_OFFLOAD=1")
	}
}

func TestUserOverridesNeverClobbered(t *testing.T) {
	env := map[string]string{
		"GBM_BACKEND":                "custom-gbm",
		"PISCO_WAYLAND_EXPLICIT_SYNC": "0",
	}
	rtx, _ := ClassifySysfsGPU("0x10de\n", "0x2860\n")
	rtx.KernelDriver = DriverNvidia
	rtx.VRAMBarBytes = 8 * 1024 * 1024 * 1024
	rtx.ReBAREnabled = true
	ApplyEnvDefaults(env, rtx)

	if env["GBM_BACKEND"] != "custom-gbm" || env["PISCO_WAYLAND_EXPLICIT_SYNC"] != "0" {
		t.Fatalf("user overrides clobbered: %+v", env)
	}
	if env["PISCO_GPU_VENDOR"] != "nvidia" || env["__GL_GSYNC_ALLOWED"] != "1" {
		t.Fatalf("missing expected defaults: %+v", env)
	}
}
