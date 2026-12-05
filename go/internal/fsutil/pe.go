// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Portable Executable (PE32/PE32+) header inspection and Vodka builtin DLL
// classification helpers.

package fsutil

import (
	"encoding/binary"
	"os"
	"path/filepath"
	"strings"
)

const (
	imageDOSSignature           uint16 = 0x5A4D     // "MZ"
	imageNTSignature            uint32 = 0x00004550 // "PE\0\0"
	imageNTOptionalHdr32Magic   uint16 = 0x010B
	imageNTOptionalHdr64Magic   uint16 = 0x020B
	imageDirEntryCOMDescriptor         = 14
)

// PeSrvInfo contains PE header fields required for symbol store indexing.
type PeSrvInfo struct {
	Timestamp   uint32
	SizeOfImage uint32
	IsManaged   bool
}

var vodkaBuiltinSymlinkSuffixes = []string{
	"/lib/vodka/i386-unix",
	"/lib/vodka/i386-windows",
	"/lib/vodka/x86_64-unix",
	"/lib/vodka/x86_64-windows",
	"/lib/vodka/aarch64-unix",
	"/lib/vodka/aarch64-windows",
	"/lib/vodka",
	"/lib/vodka/fakedlls",
	"/lib64/vodka",
	"/lib64/vodka/fakedlls",
	"/lib64/vodka/x86_64-unix",
	"/lib64/vodka/x86_64-windows",
}

var foreignBuiltinSymlinkSuffixes = []string{
	"/lib/wine/i386-unix",
	"/lib/wine/i386-windows",
	"/lib/wine/x86_64-unix",
	"/lib/wine/x86_64-windows",
	"/lib/wine/aarch64-unix",
	"/lib/wine/aarch64-windows",
	"/lib/wine",
	"/lib/wine/fakedlls",
	"/lib64/wine",
	"/lib64/wine/fakedlls",
	"/lib64/wine/x86_64-unix",
	"/lib64/wine/x86_64-windows",
}

// DirnameEndsWithVodkaLibDir reports whether target's parent directory ends
// with a known Vodka library directory suffix.
func DirnameEndsWithVodkaLibDir(target string) bool {
	dir := filepath.ToSlash(filepath.Dir(target))
	for _, suffix := range vodkaBuiltinSymlinkSuffixes {
		if strings.HasSuffix(dir, suffix) {
			return true
		}
	}
	return false
}

// DirnameEndsWithForeignLibDir reports whether target's parent directory ends
// with a foreign Wine/Proton runtime library directory suffix.
func DirnameEndsWithForeignLibDir(target string) bool {
	dir := filepath.ToSlash(filepath.Dir(target))
	for _, suffix := range foreignBuiltinSymlinkSuffixes {
		if strings.HasSuffix(dir, suffix) {
			return true
		}
	}
	return false
}

// IsVodkaBuiltinDLL reports whether path is a Vodka builtin/placeholder DLL or
// symlink targeting a Vodka runtime library directory.
func IsVodkaBuiltinDLL(path string) bool {
	if IsSymlink(path) {
		if target, err := os.Readlink(path); err == nil {
			if DirnameEndsWithVodkaLibDir(target) {
				return true
			}
		}
	}
	if !FileExists(path, true) {
		return false
	}
	var buf [0x40 + 24]byte
	n, err := ReadFilePrefix(path, buf[:])
	if err != nil || n < 0x40+17 {
		return false
	}
	tag := string(buf[0x40:n])
	return strings.HasPrefix(tag, "Vodka placeholder DLL") ||
		strings.HasPrefix(tag, "Vodka builtin DLL")
}

// IsForeignRuntimeBuiltinDLL reports whether path is a foreign Wine/Proton
// builtin/placeholder DLL or symlink targeting a foreign runtime library directory.
func IsForeignRuntimeBuiltinDLL(path string) bool {
	if IsSymlink(path) {
		if target, err := os.Readlink(path); err == nil {
			if DirnameEndsWithForeignLibDir(target) {
				return true
			}
		}
	}
	if !FileExists(path, true) {
		return false
	}
	var buf [0x40 + 24]byte
	n, err := ReadFilePrefix(path, buf[:])
	if err != nil || n < 0x40+16 {
		return false
	}
	tag := string(buf[0x40:n])
	return strings.HasPrefix(tag, "Wine placeholder DLL") ||
		strings.HasPrefix(tag, "Wine builtin DLL")
}

// IsReplaceableBuiltinDLL reports whether an existing file in a prefix may be
// safely replaced by Vodka's builtin DLL during prefix setup/migration without
// overwriting genuine native Windows redistributables.
func IsReplaceableBuiltinDLL(path string) bool {
	return IsVodkaBuiltinDLL(path) || IsForeignRuntimeBuiltinDLL(path)
}

// ParseDLLBitness returns 32 for PE32, 64 for PE32+, or 0 if not a valid PE image.
func ParseDLLBitness(b []byte) uint8 {
	if len(b) < 0x40 {
		return 0
	}
	eLfanew := int(binary.LittleEndian.Uint32(b[0x3c:0x40]))
	if eLfanew < 0 || eLfanew+0x1a > len(b) {
		return 0
	}
	magic := binary.LittleEndian.Uint16(b[eLfanew+0x18 : eLfanew+0x1a])
	switch magic {
	case imageNTOptionalHdr32Magic:
		return 32
	case imageNTOptionalHdr64Magic:
		return 64
	default:
		return 0
	}
}

// ParsePeSrvInfo extracts TimeDateStamp, SizeOfImage, and managed-CLR flag from PE bytes.
func ParsePeSrvInfo(b []byte) (PeSrvInfo, bool) {
	if len(b) < 0x40 {
		return PeSrvInfo{}, false
	}
	if binary.LittleEndian.Uint16(b[0:2]) != imageDOSSignature {
		return PeSrvInfo{}, false
	}
	eLfanew := int(int32(binary.LittleEndian.Uint32(b[0x3c:0x40])))
	if eLfanew < 0 || eLfanew+26 > len(b) {
		return PeSrvInfo{}, false
	}
	if binary.LittleEndian.Uint32(b[eLfanew:eLfanew+4]) != imageNTSignature {
		return PeSrvInfo{}, false
	}
	timestamp := binary.LittleEndian.Uint32(b[eLfanew+8 : eLfanew+12])
	optOff := eLfanew + 24
	optMagic := binary.LittleEndian.Uint16(b[optOff : optOff+2])

	var sizeOfImage, numRvaSizes uint32
	var dataDirOff int
	switch optMagic {
	case imageNTOptionalHdr64Magic:
		if optOff+112 > len(b) {
			return PeSrvInfo{}, false
		}
		sizeOfImage = binary.LittleEndian.Uint32(b[optOff+56 : optOff+60])
		numRvaSizes = binary.LittleEndian.Uint32(b[optOff+108 : optOff+112])
		dataDirOff = optOff + 112
	case imageNTOptionalHdr32Magic:
		if optOff+96 > len(b) {
			return PeSrvInfo{}, false
		}
		sizeOfImage = binary.LittleEndian.Uint32(b[optOff+56 : optOff+60])
		numRvaSizes = binary.LittleEndian.Uint32(b[optOff+92 : optOff+96])
		dataDirOff = optOff + 96
	default:
		return PeSrvInfo{}, false
	}

	isManaged := false
	if uint32(imageDirEntryCOMDescriptor) < numRvaSizes {
		comOff := dataDirOff + imageDirEntryCOMDescriptor*8
		if comOff+8 <= len(b) {
			if binary.LittleEndian.Uint32(b[comOff+4:comOff+8]) != 0 {
				isManaged = true
			}
		}
	}
	return PeSrvInfo{
		Timestamp:   timestamp,
		SizeOfImage: sizeOfImage,
		IsManaged:   isManaged,
	}, true
}
