# Ghost of Tsushima DIRECTOR'S CUT

Enable HDR in the game's Display menu and open the **RenoDX** tab in ReShade. Install only one copy of the addon. Both tone mappers give RenoDX control over Peak Brightness, Game Brightness and UI Brightness.

- **Vanilla** preserves Ghost's native HDR curve and artistic grading. RenoDX hides the Color Grading section and bypasses those adjustments in the shader.
- **PsychoV-39** is the default. It uses Ghost's lighting, white balance and artistic LUTs with a custom HDR tone curve, adjustable scene grading and optional effects.

Presets #1 to #3 save settings independently. **Reset All** restores the defaults for the active preset. Select preset **Off** to return control to the game. SDR output is unchanged.

**Peak Brightness** uses the peak reported by the display, with a 1,000-nit fallback and a manual range of 48 to 10,000 nits. A manual setting of 1,000 nits survives a restart. Reset uses the peak detected when the HDR swapchain was last initialized. **Game Brightness** and **UI Brightness** default to 203 nits and operate independently.

### PsychoV-39 grading and effects

Vanilla hides and bypasses both Color Grading and Effects. Switching back to PsychoV-39 restores your adjustments.

| Control | Default | What it changes |
| --- | --- | --- |
| Highlights / Shadows | 50 | Adjust scene exposure above or below the input anchor. |
| Highlight Contrast | 50 | Raises or lowers highlights after tone mapping, keeping the peak fixed. |
| Shadow Contrast | 50 | Higher values deepen shadows while keeping black fixed. |
| Midtone Contrast | 50 | Adjusts both contrast ranges together while preserving middle gray. |
| Cone Bleaching | 100% | Blends in the response of individual cones to change how bright colors lose saturation. |
| Hue Clip Strength | 35% | Simulates highlight hue shifts without clipping scene brightness. |
| Hue Clip Gamut | AP1 | Selects AP1, BT.709 or BT.2020 for the hue simulation only. |
| Hue Clip Point | 1.00 | Sets the simulated clipping point relative to game white. |
| Highlight Saturation | 50 | Adjusts color above mapped middle gray. Small steps near 50 provide fine control. |
| Color Filter | 100% | Keeps the full scene grade at 100%. Lower values reduce the tint while retaining lighting and graded luminance. |
| Bloom Intensity | 100% | Scales native bloom before blur. 0% removes bloom and 200% doubles it. Lens flares remain separate. |
| Lilium RCAS Sharpening | 0 | Keeps the game's sharpening at 0. Higher values apply HDR RCAS after reconstruction and bypass the recognized native RCAS passes. |
| Chromatic Aberration | 0 | Adds color fringing toward the edges. The central 70% of each axis stays clear. |
| Perceptual Film Grain | 0 | Adds animated grain after sharpening and color fringing. The game's output dither stays active. |

## Rendering

**Vanilla** uses the six coefficients measured from the game's Default native HDR curve, the game's color matrices, its square-root LUT shoulder, its artistic LUTs and the native reconstruction and composition scale. The masked variant keeps its per-pixel LUT weight. The output pass uses the measured native display fit, BT.2020 conversion, native PQ approximation and dither. At 203-nit game white and a 1,000-nit peak the scene's original composition signal passes directly to the HUD blend.

RenoDX calibrates the finished HDR scene before HUD blending. The peak control fits the upper range to the chosen peak and limits output there. At the native 1,000-nit calibration, the game's display fit can produce about 1,042 nits at the top code. The output limit accounts for this overshoot. HUD draws retain the original composition space. Brightness scaling is applied in linear display light.

### PsychoV-39

**Display P3 (D65)** is the default gamut target. BT.709 and BT.2020 are also available. [PsychoV-39](./psychov39.hlsli) fits colors directly to the chosen target with Log 1-Step. Ghost adds a P3 target to the supplied shader in both the fit and the return conversion. All three targets use the BT.2020 HDR10 container.

| Setting | Reset value |
| --- | --- |
| Adaptation Anchor | 0.18 |
| Background Anchor | 0.145 |
| Tone Slope | 63 (cone exponent 1.26) |
| Highlight Compression | 0.86 (0 selects automatic compression) |
| HDR Gamut Target | Display P3 |
| Flare | 69 |

Existing presets retain their saved values. The former Exact/Smooth selector and Color Purity setting have no equivalents in PsychoV-39. Their saved values are ignored. Hue Clip Gamut and Hue Clip Point appear when Hue Clip Strength is above zero.

At unit exposure, the default anchors map a neutral 0.18 at the mapper input to 14.5% of game white, about 29.4 nits at 203 nits. Ghost's exposure, white balance and LUTs can change a scene pixel before it reaches that input. Flare now acts inside PsychoV and preserves the anchor. The default of 69 closely matches the previous response above 0.1 nit, with a gentler transition to black.

Both scene shaders (`0x313ABA52` and `0x43D9A412`) retain local exposure, the two color matrices and LUT blending. The second shader also respects the per-pixel mask. A [C-infinity shoulder](https://github.com/clshortfuse/renodx/blob/b3ed369424f77005afe8e43825506f4f8ace7cf9/src/games/deathstranding2/tonemap/tonemap.hlsli#L113-L134) based on the largest channel temporarily fits highlights into the lookup range. The shader uses Ghost's square-root texture coordinates, decodes the blended HDR LUT sample as sRGB once and restores the linear scale. For signed input it samples the gamut boundary and a matching neutral to reconstruct the LUT's color direction.

PsychoV receives extended linear BT.709 RGB after global saturation and blowout. Highlights and Shadows adjust exposure on either side of the input anchor. PsychoV-39 computes the response from Stockman cone signals, applies flare once and uses its adapted output anchor for the three contrast controls. The two split controls work on opposite sides of the anchor. Midtone Contrast adjusts both together. At 50 each contrast adjustment is neutral. Optional cone bleaching changes the cone ratios before the gamut fit.

The peak is relative to game white. Below 100% Color Filter, the shader also maps a reference from before Ghost's color matrices and LUTs. It blends both colors at the fully graded luminance and limits chroma to the selected gamut. Full Color Filter and zero Saturation each skip the extra evaluation. Highlight Saturation adjusts the blended color after PsychoV-39. Its strength increases smoothly from zero at the background anchor to full strength at peak brightness. It preserves luminance and limits extra chroma to the space left in the selected gamut. The result goes to BT.2020 for composition. Luma written to Ghost's auxiliary target remains separate from the RGB mapping.

### Scene effects

Native bloom extraction (`0xB71F148A`) precedes blur and scene grading. With sharpening enabled, FSR 3 RCAS (`0xC8192EEF` and its variants) and standalone RCAS (`0xD75731AE`) copy the reconstructed scene without sharpening it. After a pre-HUD pass failure, the next attempt retains native sharpening and skips custom sharpening to avoid applying both. DLSS and TAA retain their reconstruction passes.

After reconstruction, the mod applies [Lilium's HDR RCAS](https://github.com/clshortfuse/renodx/blob/34cabaeb5ab9ed511a467b60d42b39702ed23bc9/src/games/nioh3/lilium_rcas.hlsl), chromatic aberration and perceptual grain in that order. No separate native full-screen aberration or film grain pass was identified in the tested paths. The mod adds these effects to the scene.

With a HUD, a full-resolution pass runs before the first HUD draw. With no HUD, the output shader applies the same effects before display encoding. The map artwork draw (`0x50B1BF00`) excludes the next scene from effects even when reconstruction moves the artwork to another texture. Map layers drawn directly into the scene are also excluded. TAA identifies the scene by its first color target even when the auxiliary luma target is also bound. Setting all three post-processing sliders to 0 skips the extra pass.

### Ghost's display transfer

Sucker Punch describes its custom working primaries, matrix white balance and 32³ sRGB grading LUTs in [Real-Time Samurai Cinema, slides 147–156](https://www.glowybits.com/talks/real-time_samurai_cinema/real-time_samurai_cinema.pdf#page=147). The [Rec.709 encoding and BT.1886 display response](https://www.glowybits.com/blog/2017/01/04/ifl_iss_hdr_2/) were documented for inFamous. On PC, Ghost's SDR output shader `0x571EE768` contains a Rec.709 encoding step. Ghost's native HDR output shader `0x53EBE0F3` uses fitted functions around the color-space conversion. A fixed power of 2.4 cannot invert that fit.

PsychoV grades and tone maps only the scene. Before the HUD draws, the scene shader inverts Ghost's display fit so the final HDR pass restores the mapped brightness. This lets translucent menus, brush strokes and text edges blend with Ghost's native response. There is no SDR display-gamma correction.

The 10-bit intermediate uses BT.2020 primaries in PsychoV mode so it can carry colors outside BT.709. At native calibration, grayscale HUD codes pass through unchanged. For other UI brightness values or a scaled HDR range, both modes recover the opaque HUD color, scale its native 203-nit response in display light, then restore the original coverage. PsychoV also converts colored UI from BT.709 to BT.2020. Multiplicative masks keep their original values. Translucent edges can still vary with peak brightness because Ghost blends in its nonlinear composition space. Both modes use Ghost's display fit, PQ approximation and dither. `0x5D10D1A2` passes the result through.

## Verification

Build the Release target `gotsushima` and install `renodx-gotsushima.addon64` beside `GhostOfTsushima.exe`. On Linux, run `~/.local/bin/renodx-build --repo . gotsushima` from the checkout root. Confirm that ReShade registers `RenoDX - Ghost of Tsushima` and shows the **RenoDX** tab.

1. Check the generated `build/gotsushima.include/embed/shaders.h` for both scene shaders, the display and HUD replacements, bloom, both RCAS copies and the private pass (`0x7C4BC81C`, `0xE4B02509`).
2. Compare preset Off at Default contrast and neutral brightness with Vanilla at 1,000/203/203 nits. Vary peak, game and UI brightness separately. Check a bright highlight, a shaded area and opaque HUD text.
3. Set extreme exposure and saturation in PsychoV-39. Switch to Vanilla and verify that Color Grading disappears and the original Vanilla scene returns. Switch back and check that the grading controls retain their values.
4. Open Options with equal Peak and UI Brightness in both modes. Compare the dark top bar, painted buttons, text edges and pale background. Check that scene grading leaves opaque menu elements unchanged.
5. Save a 1,000-nit override and check it after restarting. Switch through the three presets. In a spare preset, use Reset All and verify the PsychoV-39 values above. Compare Display P3, BT.709 and BT.2020 on saturated foliage or fire. Neutral grays should stay at the same brightness across targets.
6. Vary each split contrast control separately, then return both to 50. Check Midtone Contrast in both ranges. Set Hue Clip Strength above zero, vary the gamut and point, then return it to zero and verify the extra controls disappear. Check Cone Bleaching on bright colored highlights. Restore Hue Clip Strength to 35% and Cone Bleaching to 100%. Compare Highlight Saturation at 49, 50 and 51, then 0 and 100. Check that highlights change gradually and shadows remain stable. Compare Color Filter at 0% and 100% under tinted lighting. Check that the hue changes without a jump in brightness. Compare bloom at 0%, 100% and 200% around a bright light.
7. Test FSR Quality and DLSS Quality with sharpening, fringing and grain enabled. Inspect the edges of the scene and opaque menu text. Return to gameplay and let the HUD fade. The scene effects should continue without affecting the UI. Check the `[Ghost Effects]` entries in `ReShade.log` for both paths.
