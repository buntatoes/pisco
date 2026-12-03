// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package reg

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestGetReplaceRegValue(t *testing.T) {
	regPath := filepath.Join(t.TempDir(), "system.reg")
	content := "VODKA REGISTRY Version 2\n[Software\\\\Microsoft\\\\Cryptography] 123456\n\"MachineGuid\"=\"old-guid-123\"\n[Software\\\\Next] 123456\n"
	if err := os.WriteFile(regPath, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}

	nv := "\"new-guid-456\"\n"
	old, ok, err := GetReplaceRegValue(regPath, "Software\\\\Microsoft\\\\Cryptography", "MachineGuid", &nv)
	if err != nil || !ok {
		t.Fatalf("expected replacement ok=%v err=%v", ok, err)
	}
	if old != "\"old-guid-123\"\n" {
		t.Fatalf("unexpected old value: %q", old)
	}
	updated, err := os.ReadFile(regPath)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(updated), `"MachineGuid"="new-guid-456"`) {
		t.Fatalf("updated reg missing new MachineGuid: %s", string(updated))
	}
}
