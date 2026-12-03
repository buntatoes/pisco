// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Discovers the installed NVIDIA Linux driver directory containing nvngx.dll
// in a Wayland-safe, pure-Go manner without requiring X11/GLX or cgo.

package gpu

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"

	"github.com/buntatoes/pisco/internal/distro"
	"github.com/buntatoes/pisco/internal/fsutil"
)

type nvidiaICDManifest struct {
	ICD struct {
		LibraryPath string `json:"library_path"`
	} `json:"ICD"`
}

func probeNvidiaDLLDirFromDir(dir string) string {
	candidates := []string{
		filepath.Join(dir, "nvidia", "wine"),
		filepath.Join(dir, "nvidia"),
	}
	for _, cand := range candidates {
		if fsutil.FileExists(filepath.Join(cand, "nvngx.dll"), true) {
			return cand
		}
	}
	return ""
}

// Following symlinks across three directories like a bloodhound chasing a raccoon that stole an NVIDIA driver blob.
func probeNvidiaDLLDirFromLibPath(libPath string) string {
	if libPath == "" {
		return ""
	}
	if realPath, err := filepath.EvalSymlinks(libPath); err == nil {
		if found := probeNvidiaDLLDirFromDir(filepath.Dir(realPath)); found != "" {
			return found
		}
	}
	if filepath.IsAbs(libPath) {
		return probeNvidiaDLLDirFromDir(filepath.Dir(libPath))
	}
	return ""
}

func resolveSonameInLibDirs(soname string, libDirs []string) string {
	for _, d := range libDirs {
		if d == "" {
			continue
		}
		cand := filepath.Join(d, soname)
		if fsutil.FileExists(cand, true) {
			if found := probeNvidiaDLLDirFromLibPath(cand); found != "" {
				return found
			}
		}
	}
	return ""
}

// ParseNvidiaICDLibraryPath extracts ICD.library_path from a Vulkan ICD JSON manifest.
func ParseNvidiaICDLibraryPath(jsonBytes []byte) string {
	var m nvidiaICDManifest
	if err := json.Unmarshal(jsonBytes, &m); err != nil {
		return ""
	}
	return strings.TrimSpace(m.ICD.LibraryPath)
}

// FindNvidiaVodkaDLLDirFromICDFiles probes Vulkan ICD JSON manifests for nvngx.dll.
func FindNvidiaVodkaDLLDirFromICDFiles(icdPaths []string, libSearchDirs []string) string {
	for _, p := range icdPaths {
		raw, err := os.ReadFile(p)
		if err != nil {
			continue
		}
		libPath := ParseNvidiaICDLibraryPath(raw)
		if libPath == "" {
			continue
		}
		if filepath.IsAbs(libPath) {
			if found := probeNvidiaDLLDirFromLibPath(libPath); found != "" {
				return found
			}
		} else {
			if found := resolveSonameInLibDirs(libPath, libSearchDirs); found != "" {
				return found
			}
		}
	}
	return ""
}

// FindNvidiaVodkaDLLDirInDirs probes candidate directories directly for nvngx.dll.
func FindNvidiaVodkaDLLDirInDirs(candidateDirs []string) string {
	for _, d := range candidateDirs {
		if fsutil.FileExists(filepath.Join(d, "nvngx.dll"), true) {
			return d
		}
	}
	return ""
}

// FindNvidiaVodkaDLLDirForDistro discovers the host NVIDIA driver directory containing nvngx.dll.
func FindNvidiaVodkaDLLDirForDistro(dinfo distro.Info) string {
	libDirs := append([]string{}, dinfo.Lib64Dirs()...)
	libDirs = append(libDirs, distro.AllLib64Dirs...)
	if ldPath := os.Getenv("LD_LIBRARY_PATH"); ldPath != "" {
		libDirs = append(libDirs, strings.Split(ldPath, ":")...)
	}

	// Try libEGL_nvidia and nvidia_icd.json when libGLX_nvidia is missing, because assuming a pure Wayland box still keeps ancient X11 GLX fossils in its basement is straight-up clown shit.
	sonames := []string{"libGLX_nvidia.so.0", "libEGL_nvidia.so.0", "libnvidia-ml.so.1"}
	for _, s := range sonames {
		if found := resolveSonameInLibDirs(s, libDirs); found != "" {
			return found
		}
	}

	var distroICDs []string
	for _, icdDir := range dinfo.VulkanICDDirs() {
		distroICDs = append(distroICDs, filepath.Join(icdDir, "nvidia_icd.json"))
	}
	if found := FindNvidiaVodkaDLLDirFromICDFiles(distroICDs, libDirs); found != "" {
		return found
	}
	if found := FindNvidiaVodkaDLLDirFromICDFiles(distro.AllNvidiaICDPaths, libDirs); found != "" {
		return found
	}
	if found := FindNvidiaVodkaDLLDirInDirs(dinfo.NvidiaWineDirs()); found != "" {
		return found
	}
	return FindNvidiaVodkaDLLDirInDirs(distro.AllNvidiaWineDirs)
}
