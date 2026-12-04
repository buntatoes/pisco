// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Pisco 3-Tier Per-Game & Engine Compatibility Registry dispatcher.

package gamefixes

// AllProfiles lists every registered Tier 3 isolated per-game profile.
var AllProfiles = []GameFixProfile{
	profile2784470NineKings,
	profile548430DRG,
	profile739630Phasmophobia,
	profile2379780Balatro,
	profile374320DS3,
}

// ResolveForAppID returns the matching GameFixProfile or a zero generic profile.
func ResolveForAppID(appid string) GameFixProfile {
	if appid == "" {
		return GameFixProfile{}
	}
	for _, p := range AllProfiles {
		if p.AppID == appid {
			return p
		}
	}
	return GameFixProfile{}
}

// ResolveEngineForAppID returns the Tier 2 EngineProfile for the given AppID.
func ResolveEngineForAppID(appid string) EngineProfile {
	return ResolveEngine(ResolveForAppID(appid).Engine)
}

// ApplyCompatFlags merges Tier 2 engine flags and Tier 3 per-game flags into compatConfig.
func ApplyCompatFlags(appid string, compatConfig map[string]struct{}) {
	profile := ResolveForAppID(appid)
	engine := ResolveEngine(profile.Engine)
	for _, flag := range engine.CompatFlags {
		compatConfig[flag] = struct{}{}
	}
	for _, flag := range profile.CompatFlags {
		compatConfig[flag] = struct{}{}
	}
}

// ApplyEnvDefaults exports PISCO_ENGINE and applies per-game defaults followed
// by engine defaults without overriding any explicit user-supplied env vars.
func ApplyEnvDefaults(appid string, env map[string]string) {
	profile := ResolveForAppID(appid)
	engine := ResolveEngine(profile.Engine)
	if engine.Slug != "" {
		if _, exists := env["PISCO_ENGINE"]; !exists {
			env["PISCO_ENGINE"] = engine.Slug
		}
	}
	for _, ov := range profile.EnvDefaults {
		if _, exists := env[ov.Key]; !exists {
			env[ov.Key] = ov.Value
		}
	}
	for _, ov := range engine.EnvDefaults {
		if _, exists := env[ov.Key]; !exists {
			env[ov.Key] = ov.Value
		}
	}
}

// RunBeforeLaunchHooks invokes Tier 2 then Tier 3 pre-launch hooks for appid.
func RunBeforeLaunchHooks(appid string) {
	profile := ResolveForAppID(appid)
	engine := ResolveEngine(profile.Engine)
	if engine.Hooks.BeforeLaunch != nil {
		engine.Hooks.BeforeLaunch(appid)
	}
	if profile.Hooks.BeforeLaunch != nil {
		profile.Hooks.BeforeLaunch(appid)
	}
}
