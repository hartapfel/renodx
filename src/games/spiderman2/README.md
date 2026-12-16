# Marvel’s Spider-Man 2

Enable HDR in the game and select **Vanilla+** in RenoDX. Vanilla+ uses the repository ACES output transform with the game's scene grading and color-correction LUTs. **Vanilla** uses the original game compositor and its display calibration.

Game Brightness controls scene white. UI Brightness controls the HUD and menu white independently. SDR EOTF Emulation defaults to Gamma 2.2. The other scene options are sRGB and Gamma 2.4.

The HDR HUD uses a fixed Gamma 2.2 display response for all three scene settings. UI Brightness sets the luminance of opaque white. At the default 203 nits, opaque 50% gray measures about 44.2 nits.

With FSR Frame Generation enabled, Vanilla+ carries the scene through interpolation in peak-normalized Gamma 2.2. The game's FSR UI merge (`0x50C68868`) composites the separate HUD at UI Brightness and encodes the resulting frame as HDR10 PQ.

Peak Brightness defaults to the peak reported by the active HDR display, with a 1,000-nit fallback. Each numbered preset can store a manual peak from 48 to 10,000 nits. Reset returns to the detected default.

ACES Mid Gray defaults to 0.10415. With neutral grading, a 1,000-nit peak and 203-nit game white, an 18% neutral input measures about 20.9 nits at Gamma 2.2.

## Effects

In Vanilla+, Bloom, Vignette and Chromatic Aberration scale the effects enabled in the game's settings. Set a slider to 0 to remove the effect, 50 for the game's strength, or 100 to double it. Vignette scales the amount of darkening up to black. Chromatic Aberration scales the red and blue channel displacement at the frame edges.

Film Grain Type and Sharpening Type both default to Native and follow the in-game settings. Select Perceptual or Lilium HDR RCAS to reveal that effect's Strength slider. Zero disables the selected effect. RCAS acts on the scene radiance before bloom. Perceptual grain runs after tone mapping and before HUD composition.

## Build and verify

1. Build `cmake --build --preset clang-x64-release --target spiderman2`. Inspect the compiled shaders in `build/spiderman2.include/embed` and install `build/Release/renodx-spiderman2.addon64` beside `Spider-Man2.exe`.
2. Pause a scene with visible highlights and opaque white HUD text. In Vanilla+, move the game's brightness, contrast, HDR max luminance and paper white controls. Compare the same scene and HUD pixels, excluding the moving slider and its text.
3. Raise RenoDX UI Brightness and compare opaque HUD white against an uncovered scene region. Repeat with Game Brightness and Peak Brightness. In DevKit, compare `g_TmOutput` with the swapchain output of flip shader `0x5D10D1A2`. Decode the BT.2020 PQ values to nits.
4. Switch to Vanilla and check that native calibration responds again. Return to Vanilla+ and verify the RenoDX settings take effect immediately.
5. Set different UI Brightness values in Preset #1 and Preset #2. Select Off to compare with native calibration, then return to each numbered preset and check that its value is restored.
6. Enable Bloom, Vignette and Chromatic Aberration in the game. At 0, 50 and 100, compare the glow around a light, darkening at the corners and color fringing on an off-center edge. Compare perceptual grain on a flat midtone and RCAS on a textured edge at zero and maximum strength. Opaque HUD text should stay identical. Return both selectors to Native and check that their Strength sliders disappear.
7. Compare the same dark scene in Vanilla+ before and after the update. Inspect hair or foliage beside a lit surface. Decode PQ to linear BT.2020, then convert to BT.709 before checking individual channels. Check that blue no longer stays elevated as the other channels approach black, and compare midtones and highlights at the same exposure.
