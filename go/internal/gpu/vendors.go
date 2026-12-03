// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// PCI sysfs GPU detection, kernel driver & ReBAR aperture inspection, hybrid
// multi-GPU PRIME topology detection, and per-vendor Wayland / Vulkan
// environment defaults for Pisco.

package gpu

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

const (
	// Digging raw PCI vendor hex out of /sys/bus/pci/devices because asking three GPU vendors to agree on one sane topology API is like asking three feral geese to co-author a tax return.
	DefaultPCISysfsDir = "/sys/bus/pci/devices"

	PCIVendorAMD    uint32 = 0x1002
	PCIVendorNvidia uint32 = 0x10DE
	PCIVendorIntel  uint32 = 0x8086

	NvidiaGP100MinDeviceID   uint32 = 0x15F0
	NvidiaGP100MaxDeviceID   uint32 = 0x15FF
	NvidiaPascalMinDeviceID  uint32 = 0x1B00
	NvidiaRTX2000MinDeviceID uint32 = 0x1E00
	NvidiaRTX3000MinDeviceID uint32 = 0x2200
	AMDRDNA2MinDeviceID      uint32 = 0x73A0

	PCIClassDisplayBase    uint32 = 0x03
	PCISubclass3DController uint32 = 0x02

	ReBARMinBytes uint64 = 512 * 1024 * 1024

	ioResourceMem      uint64 = 0x0000_0200
	ioResourcePrefetch uint64 = 0x0000_2000
)

type Vendor uint8

const (
	VendorOther Vendor = iota
	VendorAMD
	VendorNvidia
	VendorIntel
)

func VendorFromID(id uint32) Vendor {
	switch id {
	case PCIVendorAMD:
		return VendorAMD
	case PCIVendorNvidia:
		return VendorNvidia
	case PCIVendorIntel:
		return VendorIntel
	default:
		return VendorOther
	}
}

func (v Vendor) Name() string {
	switch v {
	case VendorAMD:
		return "amd"
	case VendorNvidia:
		return "nvidia"
	case VendorIntel:
		return "intel"
	default:
		return "other"
	}
}

type SupportTier uint8

const (
	TierVerified SupportTier = iota
	TierExperimental
	TierUnsupportedLegacy
)

func (t SupportTier) Name() string {
	switch t {
	case TierVerified:
		return "verified"
	case TierExperimental:
		return "experimental"
	default:
		return "unsupported_legacy"
	}
}

type KernelDriver uint8

const (
	DriverUnknown KernelDriver = iota
	DriverNvidia
	DriverNouveau
	DriverNova
	DriverAMDGPU
	DriverRadeon
	DriverXe
	DriverI915
	DriverVirtioPCI
	DriverOther
)

func (d KernelDriver) Name() string {
	switch d {
	case DriverNvidia:
		return "nvidia"
	case DriverNouveau:
		return "nouveau"
	case DriverNova:
		return "nova"
	case DriverAMDGPU:
		return "amdgpu"
	case DriverRadeon:
		return "radeon"
	case DriverXe:
		return "xe"
	case DriverI915:
		return "i915"
	case DriverVirtioPCI:
		return "virtio-pci"
	case DriverOther:
		return "other"
	default:
		return "unknown"
	}
}

type HybridMode uint8

const (
	HybridNone HybridMode = iota
	HybridNvidiaPRIME
	HybridIntelArcPRIME
	HybridOther
)

func (h HybridMode) Name() string {
	switch h {
	case HybridNvidiaPRIME:
		return "nvidia_prime"
	case HybridIntelArcPRIME:
		return "intel_arc_prime"
	case HybridOther:
		return "other_hybrid"
	default:
		return "none"
	}
}

type Descriptor struct {
	VendorID        uint32
	DeviceID        uint32
	Vendor          Vendor
	Tier            SupportTier
	PascalFloorMet  bool
	RTX2000FloorMet bool
	IsDiscreteHint  bool
	KernelDriver    KernelDriver
	VRAMBarBytes    uint64
	ReBAREnabled    bool
	IsBootVGA       bool
	Is3DController  bool
}

type SystemTopology struct {
	Primary    Descriptor
	DisplayGPU *Descriptor
	IsHybrid   bool
	HybridMode HybridMode
}

type EnvEntry struct {
	Key   string
	Value string
}

type VendorEnvPlan struct {
	GPU                         Descriptor
	EnableWaylandExplicitSync   bool
	DisableLegacyX11Assumptions bool
	EnableWaylandFractional     bool
	WarnLegacyGPU               bool
	WarnReBARDisabled           bool
	WarnAMDLegacyRadeonDriver   bool
	WarnIntelMissingXeDriver    bool
	IsHybridPRIME               bool
	HybridMode                  HybridMode
	Entries                     []EnvEntry
}

func (p *VendorEnvPlan) Get(key string) (string, bool) {
	for _, e := range p.Entries {
		if e.Key == key {
			return e.Value, true
		}
	}
	return "", false
}

func (p *VendorEnvPlan) appendEntry(key, value string) {
	p.Entries = append(p.Entries, EnvEntry{Key: key, Value: value})
}

func ParseSysfsHexID(raw string) (uint32, bool) {
	v, ok := ParseSysfsHexU64(raw)
	if !ok || v > 0xFFFF_FFFF {
		return 0, false
	}
	return uint32(v), true
}

func ParseSysfsHexU64(raw string) (uint64, bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return 0, false
	}
	if strings.HasPrefix(trimmed, "0x") || strings.HasPrefix(trimmed, "0X") {
		trimmed = trimmed[2:]
	}
	if trimmed == "" {
		return 0, false
	}
	v, err := strconv.ParseUint(trimmed, 16, 64)
	if err != nil {
		return 0, false
	}
	return v, true
}

func IsDisplayControllerClass(rawClass string) bool {
	code, ok := ParseSysfsHexID(rawClass)
	if !ok {
		return false
	}
	return ((code >> 16) & 0xFF) == PCIClassDisplayBase
}

func Is3DControllerClass(rawClass string) bool {
	code, ok := ParseSysfsHexID(rawClass)
	if !ok {
		return false
	}
	return ((code>>16)&0xFF) == PCIClassDisplayBase && ((code>>8)&0xFF) == PCISubclass3DController
}

func ParsePCIResourceVRAMBarBytes(rawResource string) uint64 {
	var maxPrefetch, maxAny uint64
	lines := strings.Split(rawResource, "\n")
	for i, line := range lines {
		if i >= 6 {
			break
		}
		fields := strings.Fields(line)
		if len(fields) < 3 {
			continue
		}
		start, ok1 := ParseSysfsHexU64(fields[0])
		end, ok2 := ParseSysfsHexU64(fields[1])
		flags, ok3 := ParseSysfsHexU64(fields[2])
		if !ok1 || !ok2 || !ok3 {
			continue
		}
		if (start == 0 && end == 0) || end < start || (flags&ioResourceMem) == 0 {
			continue
		}
		size := (end - start) + 1
		if size > maxAny {
			maxAny = size
		}
		if (flags&ioResourcePrefetch) != 0 && size > maxPrefetch {
			maxPrefetch = size
		}
	}
	if maxPrefetch > 0 {
		return maxPrefetch
	}
	return maxAny
}

func ParseKernelDriverFromSymlinkTarget(target string) KernelDriver {
	trimmed := strings.TrimRight(strings.TrimSpace(target), "/")
	if trimmed == "" {
		return DriverUnknown
	}
	switch filepath.Base(trimmed) {
	case "nvidia":
		return DriverNvidia
	case "nouveau":
		return DriverNouveau
	case "nova":
		return DriverNova
	case "amdgpu":
		return DriverAMDGPU
	case "radeon":
		return DriverRadeon
	case "xe":
		return DriverXe
	case "i915":
		return DriverI915
	case "virtio-pci":
		return DriverVirtioPCI
	default:
		return DriverOther
	}
}

func IsNvidiaPascalOrNewer(deviceID uint32) bool {
	return (deviceID >= NvidiaGP100MinDeviceID && deviceID <= NvidiaGP100MaxDeviceID) ||
		deviceID >= NvidiaPascalMinDeviceID
}

func IsIntelArcOrXe(deviceID uint32) bool {
	switch deviceID & 0xFF00 {
	case 0x3E00, 0x5900, 0x8A00, 0x9B00,
		0x4600, 0x4900, 0x4C00, 0x5600, 0x6400, 0x7D00, 0x9A00, 0xA700, 0xB000, 0xE200:
		return true
	default:
		return false
	}
}

func IsIntelDiscreteArc(deviceID uint32) bool {
	switch deviceID & 0xFF00 {
	case 0x4900, 0x5600, 0xE200:
		return true
	default:
		return false
	}
}

func IsIntelXePreferred(deviceID uint32) bool {
	switch deviceID & 0xFF00 {
	case 0x6400, 0xB000, 0xE200:
		return true
	default:
		return false
	}
}

func IsReBARRecommendedGPU(g Descriptor) bool {
	switch g.Vendor {
	case VendorIntel:
		return IsIntelDiscreteArc(g.DeviceID)
	case VendorNvidia:
		return g.DeviceID >= NvidiaRTX3000MinDeviceID
	case VendorAMD:
		return g.DeviceID >= AMDRDNA2MinDeviceID
	default:
		return false
	}
}

func ClassifySysfsGPU(vendorStr, deviceStr string) (Descriptor, bool) {
	vid, ok1 := ParseSysfsHexID(vendorStr)
	did, ok2 := ParseSysfsHexID(deviceStr)
	if !ok1 || !ok2 {
		return Descriptor{}, false
	}
	return ClassifyPCIIDs(vid, did), true
}

func ClassifyPCIIDs(vendorID, deviceID uint32) Descriptor {
	v := VendorFromID(vendorID)
	switch v {
	case VendorAMD:
		return Descriptor{
			VendorID:       vendorID,
			DeviceID:       deviceID,
			Vendor:         VendorAMD,
			Tier:           TierVerified,
			IsDiscreteHint: deviceID >= 0x6000,
		}
	case VendorNvidia:
		meetsPascal := IsNvidiaPascalOrNewer(deviceID)
		tier := TierUnsupportedLegacy
		if meetsPascal {
			tier = TierExperimental
		}
		return Descriptor{
			VendorID:        vendorID,
			DeviceID:        deviceID,
			Vendor:          VendorNvidia,
			Tier:            tier,
			PascalFloorMet:  meetsPascal,
			RTX2000FloorMet: deviceID >= NvidiaRTX2000MinDeviceID,
			IsDiscreteHint:  true,
		}
	case VendorIntel:
		tier := TierUnsupportedLegacy
		if IsIntelArcOrXe(deviceID) {
			tier = TierExperimental
		}
		return Descriptor{
			VendorID:       vendorID,
			DeviceID:       deviceID,
			Vendor:         VendorIntel,
			Tier:           tier,
			IsDiscreteHint: IsIntelDiscreteArc(deviceID),
		}
	default:
		return Descriptor{
			VendorID: vendorID,
			DeviceID: deviceID,
			Vendor:   VendorOther,
			Tier:     TierExperimental,
		}
	}
}

func gpuPriorityScore(g Descriptor) uint32 {
	var discreteBonus uint32
	if g.IsDiscreteHint && g.Tier != TierUnsupportedLegacy {
		discreteBonus = 500
	} else if g.IsDiscreteHint {
		discreteBonus = 40
	}
	var tierScore uint32
	switch g.Tier {
	case TierVerified:
		tierScore = 300
	case TierExperimental:
		tierScore = 200
	default:
		tierScore = 50
	}
	var knownBonus uint32
	if g.Vendor != VendorOther {
		knownBonus = 10
	}
	return discreteBonus + tierScore + knownBonus
}

func SelectPrimaryGPU(gpus []Descriptor) (Descriptor, bool) {
	if len(gpus) == 0 {
		return Descriptor{}, false
	}
	best := gpus[0]
	bestScore := gpuPriorityScore(best)
	for _, cand := range gpus[1:] {
		if sc := gpuPriorityScore(cand); sc > bestScore {
			best = cand
			bestScore = sc
		}
	}
	return best, true
}

func AnalyzeTopology(gpus []Descriptor) (SystemTopology, bool) {
	primary, ok := SelectPrimaryGPU(gpus)
	if !ok {
		return SystemTopology{}, false
	}
	var bootVGA *Descriptor
	var igpu *Descriptor
	for i := range gpus {
		g := gpus[i]
		if g.IsBootVGA && bootVGA == nil {
			cp := g
			bootVGA = &cp
		}
		if !g.IsDiscreteHint && igpu == nil {
			cp := g
			igpu = &cp
		}
	}

	displayGPU := primary
	if bootVGA != nil {
		displayGPU = *bootVGA
	} else if igpu != nil && primary.IsDiscreteHint {
		displayGPU = *igpu
	}

	displaySame := displayGPU.VendorID == primary.VendorID &&
		displayGPU.DeviceID == primary.DeviceID &&
		displayGPU.IsDiscreteHint == primary.IsDiscreteHint

	isHybrid := len(gpus) >= 2 &&
		primary.IsDiscreteHint &&
		primary.Tier != TierUnsupportedLegacy &&
		igpu != nil &&
		(!displaySame || primary.Is3DController)

	hybridMode := HybridNone
	if isHybrid {
		if primary.Vendor == VendorNvidia && primary.KernelDriver == DriverNvidia {
			hybridMode = HybridNvidiaPRIME
		} else if primary.Vendor == VendorIntel && IsIntelDiscreteArc(primary.DeviceID) {
			hybridMode = HybridIntelArcPRIME
		} else {
			hybridMode = HybridOther
		}
	}
	dispCopy := displayGPU
	return SystemTopology{
		Primary:    primary,
		DisplayGPU: &dispCopy,
		IsHybrid:   isHybrid,
		HybridMode: hybridMode,
	}, true
}

func BuildEnvDefaultsForTopology(topo SystemTopology) VendorEnvPlan {
	g := topo.Primary
	plan := VendorEnvPlan{
		GPU:           g,
		IsHybridPRIME: topo.IsHybrid,
		HybridMode:    topo.HybridMode,
	}
	plan.appendEntry("PISCO_GPU_VENDOR", g.Vendor.Name())
	plan.appendEntry("PISCO_GPU_TIER", g.Tier.Name())
	if g.ReBAREnabled {
		plan.appendEntry("PISCO_GPU_REBAR", "1")
	} else {
		plan.appendEntry("PISCO_GPU_REBAR", "0")
	}
	if g.KernelDriver != DriverUnknown {
		plan.appendEntry("PISCO_GPU_DRIVER", g.KernelDriver.Name())
	}
	if g.VRAMBarBytes > 0 && !g.ReBAREnabled && IsReBARRecommendedGPU(g) {
		plan.WarnReBARDisabled = true
	}

	switch g.Vendor {
	case VendorAMD:
		plan.EnableWaylandFractional = true
		plan.DisableLegacyX11Assumptions = true
		plan.appendEntry("PISCO_WAYLAND_FRACTIONAL_SCALING", "1")
		if g.KernelDriver == DriverRadeon {
			plan.WarnAMDLegacyRadeonDriver = true
		}
		if topo.IsHybrid {
			plan.appendEntry("DRI_PRIME", "1")
		}
	case VendorNvidia:
		if g.PascalFloorMet {
			plan.EnableWaylandExplicitSync = true
			plan.DisableLegacyX11Assumptions = true
			plan.EnableWaylandFractional = true

			// Do NOT blast GBM_BACKEND=nvidia-drm onto a Mesa NVK or hybrid Optimus laptop unless you enjoy watching a perfectly innocent Intel iGPU spontaneously combust into a cloud of confused Wayland owls.
			proprietaryOwnsDisplay := g.KernelDriver == DriverNvidia && !topo.IsHybrid
			if proprietaryOwnsDisplay {
				plan.appendEntry("__GL_GSYNC_ALLOWED", "1")
				plan.appendEntry("GBM_BACKEND", "nvidia-drm")
			} else if topo.IsHybrid && g.KernelDriver == DriverNvidia {
				plan.appendEntry("__NV_PRIME_RENDER_OFFLOAD", "1")
				plan.appendEntry("__VK_LAYER_NV_optimus", "NVIDIA_only")
				plan.appendEntry("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
			} else if topo.IsHybrid && (g.KernelDriver == DriverNouveau || g.KernelDriver == DriverNova) {
				plan.appendEntry("DRI_PRIME", "1")
			}
			plan.appendEntry("PISCO_WAYLAND_EXPLICIT_SYNC", "1")
			plan.appendEntry("PISCO_DISABLE_LEGACY_X11", "1")
			plan.appendEntry("PISCO_WAYLAND_FRACTIONAL_SCALING", "1")
		} else {
			plan.WarnLegacyGPU = true
			plan.appendEntry("PISCO_LEGACY_GPU_WARNING", "1")
		}
	case VendorIntel:
		if g.Tier == TierExperimental {
			plan.DisableLegacyX11Assumptions = true
			plan.EnableWaylandFractional = true
			if IsIntelXePreferred(g.DeviceID) && g.KernelDriver != DriverXe && g.KernelDriver != DriverUnknown {
				plan.WarnIntelMissingXeDriver = true
			}
			if topo.HybridMode == HybridIntelArcPRIME {
				plan.appendEntry("DRI_PRIME", "1")
			}
			plan.appendEntry("PISCO_WAYLAND_FRACTIONAL_SCALING", "1")
		} else {
			plan.WarnLegacyGPU = true
			plan.appendEntry("PISCO_LEGACY_GPU_WARNING", "1")
		}
	default:
		plan.EnableWaylandFractional = true
		plan.appendEntry("PISCO_WAYLAND_FRACTIONAL_SCALING", "1")
	}
	return plan
}

func BuildEnvDefaults(g Descriptor) VendorEnvPlan {
	cp := g
	return BuildEnvDefaultsForTopology(SystemTopology{
		Primary:    g,
		DisplayGPU: &cp,
		IsHybrid:   false,
		HybridMode: HybridNone,
	})
}

func DetectAllGPUsInDir(sysfsDir string) []Descriptor {
	entries, err := os.ReadDir(sysfsDir)
	if err != nil {
		return nil
	}
	var out []Descriptor
	for _, ent := range entries {
		devDir := filepath.Join(sysfsDir, ent.Name())
		classRaw, err := os.ReadFile(filepath.Join(devDir, "class"))
		if err != nil || !IsDisplayControllerClass(string(classRaw)) {
			continue
		}
		vendorRaw, err := os.ReadFile(filepath.Join(devDir, "vendor"))
		if err != nil {
			continue
		}
		deviceRaw, err := os.ReadFile(filepath.Join(devDir, "device"))
		if err != nil {
			continue
		}
		g, ok := ClassifySysfsGPU(string(vendorRaw), string(deviceRaw))
		if !ok {
			continue
		}
		g.Is3DController = Is3DControllerClass(string(classRaw))
		if target, err := os.Readlink(filepath.Join(devDir, "driver")); err == nil {
			g.KernelDriver = ParseKernelDriverFromSymlinkTarget(target)
		}
		if resRaw, err := os.ReadFile(filepath.Join(devDir, "resource")); err == nil {
			bar := ParsePCIResourceVRAMBarBytes(string(resRaw))
			g.VRAMBarBytes = bar
			g.ReBAREnabled = bar >= ReBARMinBytes
		}
		if bvRaw, err := os.ReadFile(filepath.Join(devDir, "boot_vga")); err == nil {
			g.IsBootVGA = strings.TrimSpace(string(bvRaw)) == "1"
		}
		out = append(out, g)
	}
	return out
}

func DetectSystemTopologyInDir(sysfsDir string) (SystemTopology, bool) {
	return AnalyzeTopology(DetectAllGPUsInDir(sysfsDir))
}

func DetectSystemTopology() (SystemTopology, bool) {
	return DetectSystemTopologyInDir(DefaultPCISysfsDir)
}

func DetectPrimaryGPUInDir(sysfsDir string) (Descriptor, bool) {
	topo, ok := DetectSystemTopologyInDir(sysfsDir)
	if !ok {
		return Descriptor{}, false
	}
	return topo.Primary, true
}

func ApplyEnvDefaultsForTopology(env map[string]string, topo SystemTopology) VendorEnvPlan {
	plan := BuildEnvDefaultsForTopology(topo)
	for _, entry := range plan.Entries {
		if _, exists := env[entry.Key]; !exists {
			env[entry.Key] = entry.Value
		}
	}
	return plan
}

func ApplyEnvDefaults(env map[string]string, g Descriptor) VendorEnvPlan {
	plan := BuildEnvDefaults(g)
	for _, entry := range plan.Entries {
		if _, exists := env[entry.Key]; !exists {
			env[entry.Key] = entry.Value
		}
	}
	return plan
}
