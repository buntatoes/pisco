// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Parses Proton user_settings.py (Python dict syntax) or user_settings.json without a Python interpreter.
// Hand-lexing Python dict literals in pure Go so we don't have to invite a whole damn snake into the launcher just to read four environment variables.

package settings

import (
	"os"
	"strings"

	"github.com/buntatoes/pisco/internal/fsutil"
)

// Entry represents a single key-value override from user_settings.
type Entry struct {
	Key   string
	Value string
}

func parseQuotedString(input string, pos *int) (string, bool) {
	if *pos >= len(input) {
		return "", false
	}
	quote := input[*pos]
	if quote != '"' && quote != '\'' {
		return "", false
	}
	*pos++

	var out strings.Builder
	for *pos < len(input) {
		c := input[*pos]
		*pos++
		if c == quote {
			return out.String(), true
		}
		if c == '\\' && *pos < len(input) {
			esc := input[*pos]
			*pos++
			switch esc {
			case 'n':
				out.WriteByte('\n')
			case 'r':
				out.WriteByte('\r')
			case 't':
				out.WriteByte('\t')
			case '\\', '"', '\'':
				out.WriteByte(esc)
			default:
				out.WriteByte(esc)
			}
		} else {
			out.WriteByte(c)
		}
	}
	return "", false
}

func skipWsAndComments(input string, pos *int) {
	for *pos < len(input) {
		c := input[*pos]
		if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
			*pos++
		} else if c == '#' {
			for *pos < len(input) && input[*pos] != '\n' {
				*pos++
			}
		} else {
			break
		}
	}
}

// ParseUserSettingsPy parses `user_settings = { "KEY": "VAL", ... }` dict or JSON object syntax.
func ParseUserSettingsPy(content string) []Entry {
	pos := 0
	foundBrace := false
	for pos < len(content) {
		if content[pos] == '#' {
			for pos < len(content) && content[pos] != '\n' {
				pos++
			}
		} else if content[pos] == '{' {
			pos++
			foundBrace = true
			break
		} else {
			pos++
		}
	}
	if !foundBrace {
		return nil
	}

	var entries []Entry
	for pos < len(content) {
		skipWsAndComments(content, &pos)
		if pos >= len(content) || content[pos] == '}' {
			break
		}
		if content[pos] == ',' {
			pos++
			continue
		}
		key, ok := parseQuotedString(content, &pos)
		if !ok {
			break
		}
		skipWsAndComments(content, &pos)
		if pos >= len(content) || content[pos] != ':' {
			break
		}
		pos++
		skipWsAndComments(content, &pos)
		val, ok := parseQuotedString(content, &pos)
		if !ok {
			break
		}
		if !strings.HasPrefix(key, "_") {
			entries = append(entries, Entry{Key: key, Value: val})
		}
		skipWsAndComments(content, &pos)
		if pos < len(content) && content[pos] == ',' {
			pos++
		}
	}
	return entries
}

// LoadUserSettings loads overrides from pyPath if present, otherwise jsonPath.
func LoadUserSettings(pyPath, jsonPath string) ([]Entry, error) {
	if fsutil.FileExists(pyPath, true) {
		raw, err := os.ReadFile(pyPath)
		if err != nil {
			return nil, err
		}
		return ParseUserSettingsPy(string(raw)), nil
	}
	if fsutil.FileExists(jsonPath, true) {
		raw, err := os.ReadFile(jsonPath)
		if err != nil {
			return nil, err
		}
		return ParseUserSettingsPy(string(raw)), nil
	}
	return nil, nil
}
