// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package launcher

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/buntatoes/pisco/internal/fsutil"
)

func TestShlexAndHelpers(t *testing.T) {
	toks := ShlexSplit(`gdb --ex 'run arg' "foo bar"`)
	if len(toks) != 4 || toks[0] != "gdb" || toks[1] != "--ex" || toks[2] != "run arg" || toks[3] != "foo bar" {
		t.Fatalf("unexpected shlex tokens: %#v", toks)
	}
	if !Nonzero("1") || Nonzero("0") || Nonzero("") {
		t.Fatalf("unexpected Nonzero behavior")
	}
	if !CommaEscaped(`abc\`) || CommaEscaped(`abc\\`) {
		t.Fatalf("unexpected CommaEscaped behavior")
	}
}

func TestGstreamerPluginPathPrecedenceAndOptOut(t *testing.T) {
	tmp := t.TempDir()
	h64A := filepath.Join(tmp, "usr_lib_gst")
	h64B := filepath.Join(tmp, "usr_lib_x86_64_gst")
	h64Sym := filepath.Join(tmp, "lib64_gst_sym")
	h32A := filepath.Join(tmp, "usr_lib32_gst")
	_ = os.MkdirAll(h64A, 0o755)
	_ = os.MkdirAll(h64B, 0o755)
	_ = os.MkdirAll(h32A, 0o755)
	_ = os.Symlink(h64A, h64Sym)

	base := "/opt/pisco/files/lib/x86_64-linux-gnu/gstreamer-1.0:/opt/pisco/files/lib/i386-linux-gnu/gstreamer-1.0"
	env := map[string]string{}
	got := BuildGstreamerPluginSystemPath(env, base, []string{h64A, h64Sym, filepath.Join(tmp, "missing"), h64B}, []string{h32A}, true)
	want := base + ":" + h64A + ":" + h64B + ":" + h32A
	if got != want {
		t.Fatalf("got %q, want %q", got, want)
	}

	env["PISCO_NO_HOST_GST_PLUGINS"] = "1"
	if gotOptOut := BuildGstreamerPluginSystemPath(env, base, []string{h64A}, []string{h32A}, true); gotOptOut != base {
		t.Fatalf("expected opt-out %q, got %q", base, gotOptOut)
	}
}

func TestBuildVodkaDLLPathAndOverrides(t *testing.T) {
	if got := BuildVodkaDLLPath("/opt/pisco/files/lib/", true, ""); got != "/opt/pisco/files/lib/vodka/bitters:/opt/pisco/files/lib/vodka/tonic:/opt/pisco/files/lib/vodka" {
		t.Fatalf("unexpected bitters dllpath: %q", got)
	}
	if got := BuildVodkaDLLPath("/opt/pisco/files/lib/", false, ""); got != "/opt/pisco/files/lib/vodka/tonic:/opt/pisco/files/lib/vodka" {
		t.Fatalf("unexpected vodkagfx dllpath: %q", got)
	}

	ov := map[string]string{}
	cfg := map[string]struct{}{}
	ApplyGraphicsDLLOverrides(ov, cfg, "")
	for _, dll := range BittersDLLNames {
		if ov[dll] != "n" {
			t.Fatalf("expected %s=n, got %q", dll, ov[dll])
		}
	}
	ApplySpeechDLLOverrides(ov, "")
	if ov["sapi"] != "n" {
		t.Fatalf("expected sapi=n")
	}

	ov2 := map[string]string{}
	ApplySpeechDLLOverrides(ov2, "sapi=b")
	if _, exists := ov2["sapi"]; exists {
		t.Fatalf("expected user sapi=b respected")
	}
}

func TestApplyOptionalNvapiWithFallback(t *testing.T) {
	tmp := t.TempDir()
	pfxDir := filepath.Join(tmp, "pfx") + "/"
	ext64 := filepath.Join(tmp, "ext64") + "/"
	ext32 := filepath.Join(tmp, "ext32") + "/"
	fb64 := filepath.Join(tmp, "fb64") + "/"
	fb32 := filepath.Join(tmp, "fb32") + "/"
	_ = os.MkdirAll(pfxDir+"drive_c/windows/system32", 0o755)
	_ = os.MkdirAll(pfxDir+"drive_c/windows/syswow64", 0o755)
	_ = os.MkdirAll(ext64, 0o755)
	_ = os.MkdirAll(ext32, 0o755)
	_ = os.MkdirAll(fb64, 0o755)
	_ = os.MkdirAll(fb32, 0o755)

	ov := map[string]string{}
	if ApplyOptionalNvapiWithFallback(ov, pfxDir, ext64, ext32, "", "", nil) {
		t.Fatalf("expected false when absent")
	}

	_ = os.WriteFile(fb64+"nvapi64.dll", []byte("MZ"), 0o644)
	_ = os.WriteFile(fb32+"nvapi.dll", []byte("MZ"), 0o644)
	if !ApplyOptionalNvapiWithFallback(ov, pfxDir, ext64, ext32, fb64, fb32, nil) {
		t.Fatalf("expected fallback install true")
	}
	if ov["nvapi64"] != "n" || ov["nvapi"] != "n" || ov["nvcuda"] != "b" {
		t.Fatalf("unexpected nvapi overrides: %+v", ov)
	}
	if !fsutil.FileExists(pfxDir+"drive_c/windows/system32/nvapi64.dll", true) {
		t.Fatalf("expected nvapi64.dll copied into prefix")
	}
}
