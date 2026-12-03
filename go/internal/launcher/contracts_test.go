// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Behavioral regression contract suite for Pisco's 3-tier launcher profile isolation.

package launcher

import (
	"testing"

	"github.com/buntatoes/pisco/internal/distro"
	"github.com/buntatoes/pisco/internal/gamefixes"
	"github.com/buntatoes/pisco/internal/gpu"
)

func TestContractAppIDIsolationAndFrozenMetadata(t *testing.T) {
	// 1. 9 Kings exports PISCO_ENGINE=unity, applies zero intrusive overrides, and preserves user env.
	env := map[string]string{"USER_CUSTOM_FLAG": "preserve_me"}
	gamefixes.ApplyEnvDefaults("2784470", env)
	if env["USER_CUSTOM_FLAG"] != "preserve_me" || env["PISCO_ENGINE"] != "unity" || len(env) != 2 {
		t.Fatalf("unexpected 9 Kings env: %+v", env)
	}
	envOverride := map[string]string{"PISCO_ENGINE": "generic"}
	gamefixes.ApplyEnvDefaults("548430", envOverride)
	if envOverride["PISCO_ENGINE"] != "generic" {
		t.Fatalf("explicit user PISCO_ENGINE must not be overridden: %+v", envOverride)
	}
	envDRG := map[string]string{}
	gamefixes.ApplyEnvDefaults("548430", envDRG)
	if envDRG["PISCO_ENGINE"] != "ue4" {
		t.Fatalf("expected PISCO_ENGINE=ue4 for DRG, got %+v", envDRG)
	}
	envBal := map[string]string{}
	gamefixes.ApplyEnvDefaults("2379780", envBal)
	if envBal["PISCO_ENGINE"] != "sdl_love" {
		t.Fatalf("expected PISCO_ENGINE=sdl_love for Balatro, got %+v", envBal)
	}
	compat := map[string]struct{}{}
	gamefixes.ApplyCompatFlags("2784470", compat)
	if len(compat) != 0 {
		t.Fatalf("expected zero compat flags for 9 Kings")
	}

	// 2. Frozen profile metadata checks.
	k9 := gamefixes.ResolveForAppID("2784470")
	if k9.Name != "9 Kings" || k9.Status != gamefixes.StatusPlayable || k9.Engine != gamefixes.EngineUnity || gamefixes.ResolveEngineForAppID("2784470").Name != "Unity" {
		t.Fatalf("unexpected 9 Kings profile: %+v", k9)
	}
	bal := gamefixes.ResolveForAppID("2379780")
	if bal.Name != "Balatro" || bal.Engine != gamefixes.EngineSDLLove || gamefixes.ResolveEngineForAppID("2379780").Name != "SDL2 / LOVE2D" {
		t.Fatalf("unexpected Balatro profile: %+v", bal)
	}
	drg := gamefixes.ResolveForAppID("548430")
	if drg.Name != "Deep Rock Galactic" || drg.Engine != gamefixes.EngineUE4 || gamefixes.ResolveEngineForAppID("548430").Name != "Unreal Engine 4" {
		t.Fatalf("unexpected DRG profile: %+v", drg)
	}
	phas := gamefixes.ResolveForAppID("739630")
	if phas.Name != "Phasmophobia" || phas.Engine != gamefixes.EngineUnity {
		t.Fatalf("unexpected Phasmophobia profile: %+v", phas)
	}
}

func TestContractCrossVendorAndDistroEnvMatrix(t *testing.T) {
	registeredAppIDs := []string{"2379780", "739630", "548430", "2784470"}

	single := func(g gpu.Descriptor) gpu.SystemTopology {
		cp := g
		return gpu.SystemTopology{Primary: g, DisplayGPU: &cp}
	}

	amdRADV := gpu.ClassifyPCIIDs(gpu.PCIVendorAMD, 0x744C)
	amdRADV.KernelDriver = gpu.DriverAMDGPU
	amdRADV.VRAMBarBytes = 20 * 1024 * 1024 * 1024
	amdRADV.ReBAREnabled = true

	nvProp := gpu.ClassifyPCIIDs(gpu.PCIVendorNvidia, 0x2684)
	nvProp.KernelDriver = gpu.DriverNvidia
	nvProp.VRAMBarBytes = 24 * 1024 * 1024 * 1024
	nvProp.ReBAREnabled = true

	nvNVK := gpu.ClassifyPCIIDs(gpu.PCIVendorNvidia, 0x2684)
	nvNVK.KernelDriver = gpu.DriverNouveau
	nvNVK.VRAMBarBytes = 24 * 1024 * 1024 * 1024
	nvNVK.ReBAREnabled = true

	arcReBAR := gpu.ClassifyPCIIDs(gpu.PCIVendorIntel, 0xE20B)
	arcReBAR.KernelDriver = gpu.DriverXe
	arcReBAR.VRAMBarBytes = 12 * 1024 * 1024 * 1024
	arcReBAR.ReBAREnabled = true

	intelIGPU := gpu.ClassifyPCIIDs(gpu.PCIVendorIntel, 0x7D55)
	intelIGPU.KernelDriver = gpu.DriverI915
	intelIGPU.IsBootVGA = true

	optimusDGPU := gpu.ClassifyPCIIDs(gpu.PCIVendorNvidia, 0x2860)
	optimusDGPU.KernelDriver = gpu.DriverNvidia
	optimusDGPU.Is3DController = true
	optimusDGPU.VRAMBarBytes = 8 * 1024 * 1024 * 1024
	optimusDGPU.ReBAREnabled = true

	optimusTopo, _ := gpu.AnalyzeTopology([]gpu.Descriptor{intelIGPU, optimusDGPU})
	hybridArcTopo, _ := gpu.AnalyzeTopology([]gpu.Descriptor{intelIGPU, arcReBAR})

	topos := []gpu.SystemTopology{
		single(amdRADV),
		single(nvProp),
		single(nvNVK),
		single(arcReBAR),
		single(intelIGPU),
		optimusTopo,
		hybridArcTopo,
	}

	distros := []struct {
		raw       string
		stateless bool
		want      distro.Family
	}{
		{"ID=manjaro\nID_LIKE=arch\n", false, distro.FamilyArch},
		{"ID=pop\nID_LIKE=\"ubuntu debian\"\n", false, distro.FamilyDebian},
		{"ID=fedora\n", false, distro.FamilyFedora},
		{"ID=opensuse-tumbleweed\nID_LIKE=suse\n", false, distro.FamilyOpenSUSE},
		{"ID=solus\n", true, distro.FamilySolus},
	}

	for _, ds := range distros {
		dinfo := distro.ParseOsRelease(ds.raw, ds.stateless)
		if dinfo.Family != ds.want || len(dinfo.Lib64Dirs()) == 0 || len(dinfo.VulkanICDDirs()) == 0 {
			t.Fatalf("unexpected distro parse: %+v", dinfo)
		}
		for _, appid := range registeredAppIDs {
			for _, topo := range topos {
				env := map[string]string{}
				plan := gpu.ApplyEnvDefaultsForTopology(env, topo)
				gamefixes.ApplyEnvDefaults(appid, env)
				ForwardBittersFPSLimit(env)

				if plan.WarnLegacyGPU {
					t.Fatalf("unexpected legacy GPU warning for %+v", topo.Primary)
				}
				if _, has := env["ANV_DEBUG"]; has {
					t.Fatalf("ANV_DEBUG must never be forced")
				}
				if _, has := env["MESA_VK_WSI_PRESENT_MODE"]; has {
					t.Fatalf("MESA_VK_WSI_PRESENT_MODE must never be forced")
				}
				expectGBM := topo.Primary.Vendor == gpu.VendorNvidia && topo.Primary.KernelDriver == gpu.DriverNvidia && !topo.IsHybrid
				if expectGBM && env["GBM_BACKEND"] != "nvidia-drm" {
					t.Fatalf("expected GBM_BACKEND=nvidia-drm")
				}
				if !expectGBM && env["GBM_BACKEND"] != "" {
					t.Fatalf("unexpected GBM_BACKEND=%q on non-proprietary/hybrid topology", env["GBM_BACKEND"])
				}
			}
		}
	}
}

func TestContractUserFPSAndOverridePrecedence(t *testing.T) {
	rtx := gpu.ClassifyPCIIDs(gpu.PCIVendorNvidia, 0x2684)
	rtx.KernelDriver = gpu.DriverNvidia
	rtx.VRAMBarBytes = 24 * 1024 * 1024 * 1024
	rtx.ReBAREnabled = true

	for _, appid := range []string{"2379780", "739630", "548430", "2784470"} {
		env := map[string]string{
			"PISCO_FPS_LIMIT":    "120",
			"GBM_BACKEND":        "user-custom-gbm",
			"__GL_GSYNC_ALLOWED": "0",
		}
		gpu.ApplyEnvDefaults(env, rtx)
		gamefixes.ApplyEnvDefaults(appid, env)
		ForwardBittersFPSLimit(env)

		if env["BITTERS_MAX_FPS"] != "120" || env["GBM_BACKEND"] != "user-custom-gbm" || env["__GL_GSYNC_ALLOWED"] != "0" {
			t.Fatalf("override precedence broken for %s: %+v", appid, env)
		}

		env2 := map[string]string{
			"PISCO_FPS_LIMIT": "144",
			"BITTERS_MAX_FPS": "60",
		}
		ForwardBittersFPSLimit(env2)
		if env2["BITTERS_MAX_FPS"] != "60" {
			t.Fatalf("explicit BITTERS_MAX_FPS clobbered: %+v", env2)
		}
	}
}
