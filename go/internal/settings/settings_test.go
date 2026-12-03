// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes

package settings

import "testing"

func TestParseUserSettingsPy(t *testing.T) {
	sample := `# User settings
user_settings = {
    # "COMMENTED": "1",
    "_comment": "ignored",
    "PROTON_LOG": "1",
    'PROTON_ENABLE_WAYLAND': '1',
    "VODKADEBUG": "+waylanddrv,+timestamp", # inline comment
}
`
	entries := ParseUserSettingsPy(sample)
	if len(entries) != 3 {
		t.Fatalf("expected 3 entries, got %d: %+v", len(entries), entries)
	}
	if entries[0].Key != "PROTON_LOG" || entries[0].Value != "1" {
		t.Fatalf("entry 0 mismatch: %+v", entries[0])
	}
	if entries[1].Key != "PROTON_ENABLE_WAYLAND" || entries[1].Value != "1" {
		t.Fatalf("entry 1 mismatch: %+v", entries[1])
	}
	if entries[2].Key != "VODKADEBUG" || entries[2].Value != "+waylanddrv,+timestamp" {
		t.Fatalf("entry 2 mismatch: %+v", entries[2])
	}
}
