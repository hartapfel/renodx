# Marvel’s Spider-Man Remastered and Miles Morales

Enable HDR in the game and select **Vanilla+** in RenoDX. Vanilla+ applies the RenoDX ACES output transform to exposed scene radiance, then applies the game’s active color-correction look. **Vanilla** and **Preset Off** use the original renderer and native display calibration.

**Peak Brightness** uses the display-reported peak by default, with a 1,000-nit fallback and a manual range of 48–10,000 nits. **Game Brightness** controls scene white and **UI Brightness** controls HUD white. Both default to 203 nits. The native brightness, contrast, HDR peak and paper white controls are overridden in Vanilla+.

The scene defaults to Gamma 2.2, with sRGB and Gamma 2.4 available. The HUD always uses Gamma 2.2. ACES Mid Gray defaults to 0.10415. At a 1,000-nit peak and 203-nit scene white, the neutral 18% test input measures 20.94 nits. The games’ shared neutral SDR LUT evaluated at Gamma 2.2 gives about 21.14 nits at the same reference white.

Bloom, Vignette and Chromatic Aberration scale the corresponding enabled game effect. Use 0 to remove it, 50 for native strength, and 100 for double strength. Film Grain and Sharpening default to Native. Selecting Perceptual Film Grain or Lilium HDR RCAS reveals its strength control. These effects run before HUD composition.

## Build and verify

1. Build `cmake --build --preset clang-x64-release --target spiderman_2018_miles`. Check the shader binaries under `build/spiderman_2018_miles.include/embed` and install `build/Release/renodx-spiderman_2018_miles.addon64` beside `Spider-Man.exe` or `MilesMorales.exe`. Replace the older shared gamma-fix addon with this file. Remove any standalone Remastered or Miles HDR addon from that game folder before launching.
2. Test the Release addon by itself, with DevKit disabled. Enable HDR and select Vanilla+. Check ReShade.log for `Spider-Man HDR: HDR display grading LUT ready.` Pause over a lit scene with white UI text. Moving the four game calibration sliders should preserve scene and HUD output. Select Vanilla to check the game’s controls again.
3. At the 203-nit UI default, opaque white should measure about 203 nits and 50% gray about 44.2 nits in the decoded HDR10 buffer. Change UI Brightness and check an uncovered scene region. Repeat with Game Brightness and observe opaque text.
4. Compare the effects at 0, 50 and 100 on a bright light and a textured frame edge. Switch between numbered presets and check that each retains its settings.
5. In DevKit, the combined compositor `0xB5DBD65C` writes HDR10 output at u0 and the optional HUDless output at u1. With DLSS Frame Generation active, compare u1 and the UI at t12 with the NGX `HUDLess` and `UI` tags. HDR flip `0x794C7595` presents the calibrated image.
6. In each game, compare the same dark scene in Vanilla+ before and after the update. Inspect hair or foliage beside a lit surface. Decode PQ to linear BT.2020, then convert to BT.709 before checking individual channels. Check that blue no longer stays elevated as the other channels approach black, and compare midtones and highlights at the same exposure.

FSR Frame Generation uses a separate UI merge (`0x55D93252`). The scene is carried through interpolation as a peak-normalized Gamma 2.2 signal. The merge composites the separate HUD and writes HDR10 PQ on each presented frame.
