// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Tier 2 Engine Module Registry (Unity, UE4, UE5, SDL2 / LOVE2D, Generic).

package gamefixes

// ResolveEngine returns the Tier 2 EngineProfile for kind.
func ResolveEngine(kind EngineKind) EngineProfile {
	switch kind {
	case EngineUnity:
		return engineUnity
	case EngineUE4:
		return engineUE4
	case EngineUE5:
		return engineUE5
	case EngineSDLLove:
		return engineSDLLove
	default:
		return engineGeneric
	}
}
