// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Distro-agnostic Linux host layout detection for Pisco across Arch/Manjaro,
// Debian/Ubuntu/Pop!_OS, Fedora, openSUSE, and standalone stateless Solus Linux.

package distro

import (
	"os"
	"strings"

	"github.com/buntatoes/pisco/internal/fsutil"
)

// DefaultOsReleasePaths lists standard os-release locations, including Solus's stateless default.
// Checking three different os-release paths because Linux distros treat filesystem standards like drunk pirates reading a soggy napkin upside down.
var DefaultOsReleasePaths = []string{
	"/etc/os-release",
	"/usr/lib/os-release",
	"/usr/share/defaults/etc/os-release",
}

// Family represents a host Linux distribution family layout.
type Family uint8

const (
	FamilyOther Family = iota
	FamilyArch
	FamilyDebian
	FamilyFedora
	FamilyOpenSUSE
	FamilySolus
)

// Name returns the lowercase identifier for the distribution family.
func (f Family) Name() string {
	switch f {
	case FamilyArch:
		return "arch"
	case FamilyDebian:
		return "debian"
	case FamilyFedora:
		return "fedora"
	case FamilyOpenSUSE:
		return "opensuse"
	case FamilySolus:
		return "solus"
	default:
		return "other"
	}
}

var (
	ArchLib64Dirs      = []string{"/usr/lib", "/usr/lib64"}
	ArchLib32Dirs      = []string{"/usr/lib32"}
	ArchVulkanICDDirs  = []string{"/usr/share/vulkan/icd.d", "/etc/vulkan/icd.d"}
	ArchNvidiaWineDirs = []string{"/usr/lib/nvidia/wine", "/usr/lib/nvidia"}

	DebianLib64Dirs     = []string{"/usr/lib/x86_64-linux-gnu", "/usr/lib64", "/usr/lib"}
	DebianLib32Dirs     = []string{"/usr/lib/i386-linux-gnu", "/usr/lib32"}
	DebianVulkanICDDirs = []string{"/etc/vulkan/icd.d", "/usr/share/vulkan/icd.d"}
	DebianNvidiaWineDirs = []string{
		"/usr/lib/x86_64-linux-gnu/nvidia/wine",
		"/usr/lib/x86_64-linux-gnu/nvidia",
		"/usr/lib/x86_64-linux-gnu/nvidia/current",
	}

	// Every Linux distro agreed on a standard filesystem layout and then immediately shat on it out of pure spite.
	FedoraLib64Dirs      = []string{"/usr/lib64", "/usr/lib"}
	FedoraLib32Dirs      = []string{"/usr/lib", "/usr/lib32"}
	FedoraVulkanICDDirs  = []string{"/usr/share/vulkan/icd.d", "/etc/vulkan/icd.d"}
	FedoraNvidiaWineDirs = []string{"/usr/lib64/nvidia/wine", "/usr/lib64/nvidia", "/usr/lib/nvidia/wine"}

	OpenSUSELib64Dirs      = []string{"/usr/lib64", "/usr/lib"}
	OpenSUSELib32Dirs      = []string{"/usr/lib", "/usr/lib32"}
	OpenSUSEVulkanICDDirs  = []string{"/usr/share/vulkan/icd.d", "/etc/vulkan/icd.d"}
	OpenSUSENvidiaWineDirs = []string{"/usr/lib64/nvidia/wine", "/usr/lib64/nvidia", "/usr/lib/nvidia/wine"}

	SolusLib64Dirs = []string{"/usr/lib64", "/usr/lib"}
	SolusLib32Dirs = []string{"/usr/lib32"}
	SolusVulkanICDDirs = []string{
		"/usr/share/defaults/etc/vulkan/icd.d",
		"/usr/lib64/vulkan/icd.d",
		"/usr/lib32/vulkan/icd.d",
		"/usr/share/vulkan/icd.d",
		"/etc/vulkan/icd.d",
	}
	SolusNvidiaWineDirs = []string{
		"/usr/lib64/nvidia/wine",
		"/usr/lib64/nvidia",
		"/usr/lib/nvidia/wine",
	}

	AllVulkanICDDirs = []string{
		"/usr/share/vulkan/icd.d",
		"/etc/vulkan/icd.d",
		"/usr/share/defaults/etc/vulkan/icd.d",
		"/usr/lib64/vulkan/icd.d",
		"/usr/lib32/vulkan/icd.d",
	}
	AllNvidiaICDPaths = []string{
		"/usr/share/vulkan/icd.d/nvidia_icd.json",
		"/etc/vulkan/icd.d/nvidia_icd.json",
		"/usr/share/defaults/etc/vulkan/icd.d/nvidia_icd.json",
		"/usr/lib64/vulkan/icd.d/nvidia_icd.json",
		"/usr/lib32/vulkan/icd.d/nvidia_icd.json",
	}
	AllNvidiaWineDirs = []string{
		"/usr/lib/nvidia/wine",
		"/usr/lib/nvidia",
		"/usr/lib/x86_64-linux-gnu/nvidia/wine",
		"/usr/lib/x86_64-linux-gnu/nvidia",
		"/usr/lib/x86_64-linux-gnu/nvidia/current",
		"/usr/lib64/nvidia/wine",
		"/usr/lib64/nvidia",
	}
	AllLib64Dirs = []string{
		"/usr/lib64",
		"/usr/lib/x86_64-linux-gnu",
		"/usr/lib",
	}
	AllLib32Dirs = []string{
		"/usr/lib32",
		"/usr/lib/i386-linux-gnu",
	}
	SolusLSIMarkers = []string{
		"/usr/bin/lsi-steam",
		"/usr/lib64/liblsi-redirect.so",
		"/usr/lib32/liblsi-redirect.so",
	}
)

// Info describes the detected host Linux distribution.
type Info struct {
	Family      Family
	IDVal       string
	PrettyVal   string
	IsStateless bool
}

// ID returns the os-release ID or "linux" if unknown.
func (d Info) ID() string {
	if d.IDVal != "" {
		return d.IDVal
	}
	return "linux"
}

// PrettyName returns the display name of the distribution.
func (d Info) PrettyName() string {
	if d.PrettyVal != "" {
		return d.PrettyVal
	}
	return d.ID()
}

// Lib64Dirs returns preferred 64-bit system library directories for the host distro.
func (d Info) Lib64Dirs() []string {
	switch d.Family {
	case FamilyArch:
		return ArchLib64Dirs
	case FamilyDebian:
		return DebianLib64Dirs
	case FamilyFedora:
		return FedoraLib64Dirs
	case FamilyOpenSUSE:
		return OpenSUSELib64Dirs
	case FamilySolus:
		return SolusLib64Dirs
	default:
		return AllLib64Dirs
	}
}

// Lib32Dirs returns preferred 32-bit system library directories for the host distro.
func (d Info) Lib32Dirs() []string {
	switch d.Family {
	case FamilyArch:
		return ArchLib32Dirs
	case FamilyDebian:
		return DebianLib32Dirs
	case FamilyFedora:
		return FedoraLib32Dirs
	case FamilyOpenSUSE:
		return OpenSUSELib32Dirs
	case FamilySolus:
		return SolusLib32Dirs
	default:
		return AllLib32Dirs
	}
}

// VulkanICDDirs returns preferred Vulkan ICD directories for the host distro.
func (d Info) VulkanICDDirs() []string {
	switch d.Family {
	case FamilyArch:
		return ArchVulkanICDDirs
	case FamilyDebian:
		return DebianVulkanICDDirs
	case FamilyFedora:
		return FedoraVulkanICDDirs
	case FamilyOpenSUSE:
		return OpenSUSEVulkanICDDirs
	case FamilySolus:
		return SolusVulkanICDDirs
	default:
		return AllVulkanICDDirs
	}
}

// NvidiaWineDirs returns preferred NVIDIA Wine/NGX DLL directories for the host distro.
func (d Info) NvidiaWineDirs() []string {
	switch d.Family {
	case FamilyArch:
		return ArchNvidiaWineDirs
	case FamilyDebian:
		return DebianNvidiaWineDirs
	case FamilyFedora:
		return FedoraNvidiaWineDirs
	case FamilyOpenSUSE:
		return OpenSUSENvidiaWineDirs
	case FamilySolus:
		return SolusNvidiaWineDirs
	default:
		return AllNvidiaWineDirs
	}
}

// LayoutSummary returns a concise diagnostic description of the distro library/ICD layout.
func (d Info) LayoutSummary() string {
	switch d.Family {
	case FamilyArch:
		return "lib64=/usr/lib lib32=/usr/lib32 icd=/usr/share/vulkan/icd.d"
	case FamilyDebian:
		return "lib64=/usr/lib/x86_64-linux-gnu lib32=/usr/lib/i386-linux-gnu icd=/etc/vulkan/icd.d:/usr/share/vulkan/icd.d"
	case FamilyFedora:
		return "lib64=/usr/lib64 lib32=/usr/lib icd=/usr/share/vulkan/icd.d"
	case FamilyOpenSUSE:
		return "lib64=/usr/lib64 lib32=/usr/lib icd=/usr/share/vulkan/icd.d"
	case FamilySolus:
		return "stateless lib64=/usr/lib64 lib32=/usr/lib32 icd=/usr/share/defaults/etc/vulkan/icd.d:/usr/lib64/vulkan/icd.d:/usr/lib32/vulkan/icd.d"
	default:
		return "lib64=/usr/lib64:/usr/lib/x86_64-linux-gnu:/usr/lib lib32=/usr/lib32:/usr/lib/i386-linux-gnu"
	}
}

func unquoteOsReleaseValue(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if len(trimmed) >= 2 {
		if (trimmed[0] == '"' && trimmed[len(trimmed)-1] == '"') ||
			(trimmed[0] == '\'' && trimmed[len(trimmed)-1] == '\'') {
			return trimmed[1 : len(trimmed)-1]
		}
	}
	return trimmed
}

func idLikeContains(idLike, token string) bool {
	fields := strings.FieldsFunc(idLike, func(r rune) bool {
		return r == ' ' || r == '\t' || r == ','
	})
	for _, f := range fields {
		if strings.EqualFold(f, token) {
			return true
		}
	}
	return false
}

func classifyFamily(idVal, idLike string) Family {
	if strings.EqualFold(idVal, "solus") {
		return FamilySolus
	}
	if strings.EqualFold(idVal, "arch") ||
		strings.EqualFold(idVal, "manjaro") ||
		strings.EqualFold(idVal, "endeavouros") ||
		strings.EqualFold(idVal, "cachyos") ||
		strings.EqualFold(idVal, "garuda") ||
		strings.EqualFold(idVal, "steamos") ||
		idLikeContains(idLike, "arch") ||
		idLikeContains(idLike, "archlinux") {
		return FamilyArch
	}
	if strings.EqualFold(idVal, "pop") ||
		strings.EqualFold(idVal, "ubuntu") ||
		strings.EqualFold(idVal, "debian") ||
		strings.EqualFold(idVal, "linuxmint") ||
		strings.EqualFold(idVal, "elementary") ||
		idLikeContains(idLike, "debian") ||
		idLikeContains(idLike, "ubuntu") {
		return FamilyDebian
	}
	if strings.EqualFold(idVal, "fedora") ||
		strings.EqualFold(idVal, "rhel") ||
		strings.EqualFold(idVal, "centos") ||
		strings.EqualFold(idVal, "rocky") ||
		strings.EqualFold(idVal, "almalinux") ||
		strings.EqualFold(idVal, "nobara") ||
		strings.EqualFold(idVal, "bazzite") ||
		idLikeContains(idLike, "fedora") ||
		idLikeContains(idLike, "rhel") {
		return FamilyFedora
	}
	if strings.HasPrefix(strings.ToLower(idVal), "opensuse") ||
		strings.EqualFold(idVal, "sles") ||
		strings.EqualFold(idVal, "suse") ||
		idLikeContains(idLike, "suse") ||
		idLikeContains(idLike, "opensuse") {
		return FamilyOpenSUSE
	}
	return FamilyOther
}

// ParseOsRelease parses a standard Linux os-release file into Info.
func ParseOsRelease(raw string, fromStatelessPath bool) Info {
	var idVal, idLike, nameVal, prettyVal string
	for _, line := range strings.Split(raw, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		eq := strings.IndexByte(line, '=')
		if eq < 0 {
			continue
		}
		key := strings.TrimSpace(line[:eq])
		val := unquoteOsReleaseValue(line[eq+1:])
		switch key {
		case "ID":
			idVal = val
		case "ID_LIKE":
			idLike = val
		case "NAME":
			nameVal = val
		case "PRETTY_NAME":
			prettyVal = val
		}
	}

	fam := classifyFamily(idVal, idLike)
	chosenName := prettyVal
	if chosenName == "" {
		chosenName = nameVal
	}
	if chosenName == "" {
		chosenName = idVal
	}
	return Info{
		Family:      fam,
		IDVal:       idVal,
		PrettyVal:   chosenName,
		IsStateless: fromStatelessPath || fam == FamilySolus,
	}
}

// DetectInPaths probes os-release paths in order and parses the first readable file.
func DetectInPaths(paths []string) Info {
	for _, p := range paths {
		raw, err := os.ReadFile(p)
		if err != nil {
			continue
		}
		return ParseOsRelease(string(raw), strings.Contains(p, "/defaults/etc/"))
	}
	return Info{}
}

// Detect detects the host Linux distribution via DefaultOsReleasePaths.
func Detect() Info {
	return DetectInPaths(DefaultOsReleasePaths)
}

// IsSolusLSIActive reports whether Solus Linux Steam Integration (LSI) native runtime mode is active.
func IsSolusLSIActive(env map[string]string, info Info, markerPaths []string) bool {
	if v := env["LSI_SHIM"]; v != "" && v != "0" {
		return true
	}
	if v := env["LSI_FORCE_NATIVE"]; v != "" && v != "0" {
		return true
	}
	if info.Family != FamilySolus {
		return false
	}
	for _, m := range markerPaths {
		if fsutil.FileExists(m, true) {
			return true
		}
	}
	return false
}
