---
name: Verified Playable Report
about: Report a game tested end-to-end and verified Playable under Pisco.

---

# Verified Playable Game Report

- **Game title:**
- **Steam AppID:**
- **Compatibility mode:** <!-- Windows (Shochu/Bitters/Tonic) or Native Linux (Pisco Linux Runtime / pisco 0.1-linux) -->
- **Engine / Graphics API:** <!-- e.g. Unity (Direct3D 11), Source (Linux OpenGL), Unreal Engine 4 (Direct3D 11/12) -->

## System Information
- **CPU:** <!-- e.g. AMD Ryzen 7 7800X3D -->
- **GPU:** <!-- e.g. AMD Radeon RX 7900 XT, NVIDIA RTX 4070, Intel Arc A770 -->
- **GPU driver / Mesa version:** <!-- e.g. Mesa 25.0 (RADV/RadeonSI), NVIDIA 570.xx, Intel ANV -->
- **Host OS & kernel:** <!-- e.g. FreeBSD 15.1-RELEASE, Fedora 42 (kernel 6.14) -->
- **Display server & compositor:** <!-- Wayland (KWin, Mutter, Sway, Hyprland, Gamescope) vs. X11 -->
- **Pisco version / commit:**

## Verification Checklist
- [ ] Pressing **Play** in Steam launches the game cleanly (list any required [runtime configuration options](https://github.com/buntatoes/pisco#runtime-configuration) below if needed).
- [ ] Gameplay, rendering, input, and audio have been verified end-to-end.
- [ ] I have checked [docs/SUPPORTED_GAMES.md](https://github.com/buntatoes/pisco/blob/Pisco_Stable/docs/SUPPORTED_GAMES.md) and existing issues to avoid duplicates.

## Launch Options / Notes
- **Launch options / `user_settings.json` overrides (if any):** <!-- e.g. none, PISCO_ENABLE_WAYLAND=1 -->
- **Known minor quirks (if any):**
