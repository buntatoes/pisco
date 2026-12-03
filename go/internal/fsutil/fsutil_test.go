// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package fsutil

import (
	"encoding/binary"
	"os"
	"path/filepath"
	"testing"
)

func TestSteampipeProcessAndRestoreRoundtrip(t *testing.T) {
	base := t.TempDir()
	emptySub := filepath.Join(base, "empty_sub")
	filesDir := filepath.Join(base, "files")
	roFile := filepath.Join(filesDir, "readonly.dll")
	_ = os.MkdirAll(emptySub, 0o755)
	_ = os.MkdirAll(filesDir, 0o755)
	if err := os.WriteFile(roFile, []byte("hello"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(roFile, 0o444); err != nil {
		t.Fatal(err)
	}

	manifest := filepath.Join(base, DefaultSteampipeManifest)
	if err := SteampipeProcess(base, manifest); err != nil {
		t.Fatal(err)
	}
	_ = os.RemoveAll(emptySub)
	_ = os.Chmod(roFile, 0o644)

	if err := SteampipeRestore(base, manifest); err != nil {
		t.Fatal(err)
	}
	if !IsDir(emptySub) {
		t.Fatalf("expected empty_sub restored")
	}
	st, err := os.Lstat(roFile)
	if err != nil {
		t.Fatal(err)
	}
	if (st.Mode().Perm() & 0o200) != 0 {
		t.Fatalf("expected readonly.dll write bit stripped, got %o", st.Mode().Perm())
	}
}

func TestParsePeSrvInfoAndFnmatch(t *testing.T) {
	buf := make([]byte, 512)
	binary.LittleEndian.PutUint16(buf[0:2], imageDOSSignature)
	binary.LittleEndian.PutUint32(buf[0x3c:0x40], 0x80)
	binary.LittleEndian.PutUint32(buf[0x80:0x84], imageNTSignature)
	binary.LittleEndian.PutUint32(buf[0x88:0x8c], 0x65432100)
	opt := 0x80 + 24
	binary.LittleEndian.PutUint16(buf[opt:opt+2], imageNTOptionalHdr64Magic)
	binary.LittleEndian.PutUint32(buf[opt+56:opt+60], 0x12000)
	binary.LittleEndian.PutUint32(buf[opt+108:opt+112], 16)

	if ParseDLLBitness(buf) != 64 {
		t.Fatalf("expected 64-bit PE")
	}
	info, ok := ParsePeSrvInfo(buf)
	if !ok || info.Timestamp != 0x65432100 || info.SizeOfImage != 0x12000 || info.IsManaged {
		t.Fatalf("unexpected PE info: %+v ok=%v", info, ok)
	}
	comOff := opt + 112 + imageDirEntryCOMDescriptor*8
	binary.LittleEndian.PutUint32(buf[comOff+4:comOff+8], 72)
	info2, ok := ParsePeSrvInfo(buf)
	if !ok || !info2.IsManaged {
		t.Fatalf("expected managed PE")
	}

	if !Fnmatch("D3DCompiler_47.dll", "d3dcompiler_*.dll") || Fnmatch("kernel32.dll", "d3dcompiler_*.dll") {
		t.Fatalf("unexpected fnmatch results")
	}
}
