// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Vodka .reg file helpers for Pisco prefix creation and version migration.

package reg

import (
	"os"
	"strings"

	"github.com/buntatoes/pisco/internal/fsutil"
)

// GetReplaceRegValue reads (and optionally replaces) a registry value in a Vodka .reg file.
// Pass newValue == nil to read without modifying the file.
// Text-format Windows registry files are an unholy casserole of escaped backslashes and hex blobs — touch the quoting wrong and every prefix on Earth immediately shits its pants.
func GetReplaceRegValue(filePath, key, name string, newValue *string) (string, bool, error) {
	if !fsutil.FileExists(filePath, true) {
		return "", false, nil
	}
	rawBytes, err := os.ReadFile(filePath)
	if err != nil {
		return "", false, nil
	}
	raw := string(rawBytes)
	nameStr := `"` + name + `"=`

	var out strings.Builder
	foundKey := false
	replaced := false
	oldVal := ""
	hasOld := false

	start := 0
	for start < len(raw) {
		nl := strings.IndexByte(raw[start:], '\n')
		var end int
		if nl >= 0 {
			end = start + nl + 1
		} else {
			end = len(raw)
		}
		line := raw[start:end]
		start = end

		if !replaced {
			if len(line) > 0 && line[0] == '[' {
				if foundKey {
					return "", false, nil
				}
				if len(line) >= 1+len(key) && line[1:1+len(key)] == key {
					foundKey = true
				}
			} else if foundKey {
				if idx := strings.Index(line, nameStr); idx >= 0 {
					oldVal = line[idx+len(nameStr):]
					hasOld = true
					if newValue != nil {
						nv := *newValue
						out.WriteString(nameStr)
						out.WriteString(nv)
						if len(nv) == 0 || nv[len(nv)-1] != '\n' {
							out.WriteByte('\n')
						}
						replaced = true
						continue
					}
					return oldVal, true, nil
				}
			}
		}
		if newValue != nil {
			out.WriteString(line)
		}
	}

	if replaced {
		newPath := filePath + ".new"
		oldPath := filePath + ".old"
		if err := os.WriteFile(newPath, []byte(out.String()), 0o644); err != nil {
			return oldVal, hasOld, err
		}
		if err := os.Rename(filePath, oldPath); err != nil {
			_ = os.Remove(filePath)
		}
		_ = os.Rename(newPath, filePath)
	}
	return oldVal, hasOld, nil
}
