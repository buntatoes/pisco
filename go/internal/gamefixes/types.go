// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Shared types for Pisco's 3-tier launcher compatibility architecture:
//   Tier 1: Universal Core launcher/prefix runtime
//   Tier 2: Engine Modules (`internal/gamefixes/engines/*.go`)
//   Tier 3: Per-Game Modules (`internal/gamefixes/games/g<appid>_<slug>.go`)

package gamefixes

// EnvOverride represents a default environment variable key/value pair.
type EnvOverride struct {
	Key   string
	Value string
}

// GameStatus tracks a title's verified compatibility status.
type GameStatus uint8

const (
	StatusInProgress GameStatus = iota
	StatusPlayable
	StatusConditions
	StatusPlanned
	StatusBroken
)

// EngineKind classifies the game's engine family for Tier 2 module resolution.
type EngineKind uint8

const (
	EngineGeneric EngineKind = iota
	EngineUnity
	EngineUE4
	EngineUE5
	EngineSDLLove
	EngineSource
	EngineCustom
)

// LaunchHooks is the direct Core hook vtable bound exclusively for the active title.
type LaunchHooks struct {
	BeforeLaunch func(appid string)
}

// EngineProfile defines Tier 2 engine-wide defaults and hooks.
type EngineProfile struct {
	Kind        EngineKind
	Slug        string
	Name        string
	CompatFlags []string
	EnvDefaults []EnvOverride
	Hooks       LaunchHooks
}

// GameFixProfile defines a Tier 3 isolated per-game launcher profile.
type GameFixProfile struct {
	AppID       string
	Name        string
	Engine      EngineKind
	Status      GameStatus
	CompatFlags []string
	EnvDefaults []EnvOverride
	Hooks       LaunchHooks
}
