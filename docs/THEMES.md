# Custom Themes Guide (Pixel-Level Schema v2)

By default, the 4PDA Flutter client ships with only the clean **Material You** (Material 3) theme from its first release. All additional visual designs are user-imported custom themes that can control virtually **every pixel of the UI**: colors of every widget & BBCode block, corner radii, margins, paddings, avatar shapes, dual bundled fonts (body + monospace), shadows, canvas patterns, dock indicator style, animations, and screen transitions.

## Importing a Theme

Open **Settings -> Themes & Customization**:
1. **From `.zip` / `.dart` / `.json`**: Place a `.zip` archive, Flutter `theme.dart`, or `theme.json` in your `Downloads` folder or provide its path directly.
2. **From GitHub / URL**: Paste any of the following:
   - A GitHub repository URL (`https://github.com/user/my-theme`) — the app automatically tries `main.zip` / `master.zip`, `theme.json`, and `theme.dart`.
   - A direct `.zip`, `.dart`, or `theme.json` link (including GitHub `blob` URLs and Release assets).
3. **Flutter / JSON Editor**: Switch between **Flutter (`.dart`)** and **JSON** inside the app to inspect, copy, edit, or apply any theme live.

## `.zip` Archive Layout

```text
my-custom-theme.zip
├── theme.dart        # Or theme.json — required manifest (root or top-level folder)
├── bg.jpg            # Optional wallpaper image (.png, .jpg, .jpeg, .webp)
├── font.ttf          # Optional UI font (.ttf or .otf)
└── mono.ttf          # Optional monospace font for [code] / [tt] blocks
```

## Writing a Full Pixel-Level Theme in Flutter / Dart (`theme.dart`)

No compilation is required — write standard Flutter/Dart syntax (`FourpdaTheme`, `ThemeData`, `ThemePalette`, `ThemeGeometry`, `ThemeTypography`, `ThemeChrome`, `Color(0xFF...)`, `Colors.*`, `BorderRadius.circular(...)`) and import `theme.dart` directly or from GitHub:

```dart
// theme.dart
final theme = FourpdaTheme(
  id: 'cyber_brutalist_glass',
  name: 'Cyber Glass Studio',
  author: 'your_nick',
  version: '2.0.0',
  description: 'Pixel-custom theme with custom quotes, code blocks, grid & dock',
  effect: ThemeEffect.liquidGlass, // none | liquidGlass | amoled | minimal | brutalist | neomorphic | retro
  preferredBrightness: 'dark',
  blurSigma: 22.0,
  surfaceOpacity: 0.26,
  borderRadius: BorderRadius.circular(18),
  borderWidth: 1.2,
  borderOpacity: 0.45,
  specularIntensity: 0.80,
  ambientMotion: true,
  floatingDock: true,
  fontFile: 'font.ttf',
  monoFontFile: 'mono.ttf',
  backgroundImage: 'bg.jpg',
  backgroundOpacity: 0.30,
  dark: ThemePalette(
    seedColor: Color(0xFF6EA8FF),
    background: Color(0xFF080C18),
    surface: Color(0xFF101729),
    cardColor: Color(0xFF15203B),
    appBarColor: Color(0xFF0E162B),
    appBarTextColor: Color(0xFFEAF2FF),
    dockColor: Color(0xFF131E38),
    dockActiveColor: Color(0xFF7DD3FC),
    dockInactiveColor: Color(0xFF7C8FB5),
    dockIndicatorColor: Color(0xFF38BDF8),
    borderColor: Color(0xFF9AC7FF),
    dividerColor: Color(0xFF243456),
    linkColor: Color(0xFF38BDF8),
    buttonBackground: Color(0xFF2563EB),
    buttonTextColor: Colors.white,
    inputBackground: Color(0xFF0C1324),
    inputBorderColor: Color(0xFF2D4373),
    inputFocusedBorderColor: Color(0xFF60A5FA),
    quoteBackground: Color(0xFF111C35),
    quoteBorderColor: Color(0xFF38BDF8),
    quoteTextColor: Color(0xFFD6E4FF),
    codeBackground: Color(0xFF070B14),
    codeBorderColor: Color(0xFF1E3257),
    codeTextColor: Color(0xFF7DD3FC),
    spoilerBackground: Color(0xFF0F182E),
    spoilerBorderColor: Color(0xFF2A4170),
    spoilerHeaderColor: Color(0xFF93C5FD),
    patternColor: Color(0xFF60A5FA),
    patternOpacity: 0.08,
    gradientColors: [Color(0xFF080D1B), Color(0xFF122143), Color(0xFF1D1438)],
    gradientType: ThemeGradientType.linear, // linear | radial | sweep
  ),
  geometry: ThemeGeometry(
    cardRadius: 18,
    buttonRadius: 12,
    inputRadius: 12,
    chipRadius: 8,
    dialogRadius: 22,
    sheetRadius: 24,
    dockRadius: 999,
    appBarRadius: 0,
    avatarRadius: 10,        // 0 = square, 10 = squircle, 999 = circle
    avatarBorderWidth: 1.5,
    quoteRadius: 10,
    quoteBorderWidth: 4.0,
    codeRadius: 10,
    spoilerRadius: 10,
    cardMarginH: 10,
    cardMarginV: 5,
    cardPaddingH: 14,
    cardPaddingV: 10,
    appBarHeight: 56,
    dockHeight: 62,
    dockMarginH: 14,
    dockMarginBottom: 10,
    dividerThickness: 1.0,
  ),
  typography: ThemeTypography(
    fontScale: 1.0,
    titleWeight: FontWeight.w700,
    bodyWeight: FontWeight.w400,
    titleLetterSpacing: 0.2,
    bodyLetterSpacing: 0.0,
    lineHeight: 1.4,
    appBarTitleSize: 19,
    postFontSize: 14.5,
    metaFontSize: 11.5,
    uppercaseLabels: false,
  ),
  chrome: ThemeChrome(
    pattern: ThemePatternType.dots,        // none | dots | grid | diagonal | crosshatch | scanlines
    patternScale: 24,
    backgroundFit: 'cover',                // cover | contain | fill | repeat
    blurCards: false,                      // true = BackdropFilter on every post/news card
    shadowBlur: 20,
    shadowOffsetX: 0,
    shadowOffsetY: 8,
    shadowOpacity: 0.35,
    centerAppBarTitle: false,
    dockIndicator: ThemeDockIndicator.pill, // pill | line | dot | glow | none
    iconSize: 22,
    durationScale: 1.0,
    motionCurve: ThemeMotionCurve.spring,  // standard | spring | snappy | linear
    pressScale: 0.94,
    pageTransition: ThemePageTransition.fade, // system | fade | slide | zoom | none
  ),
  lens: ThemeLens(
    width: 22.0,                            // refraction rim band width in logical px (0..64)
    strength: 16.0,                         // max displacement in logical px (0..48)
    chromatic: 0.10,                        // R/B chromatic aberration ratio (0..0.5)
    profile: [0.0, 0.08, 0.3, 0.7, 1.0],    // 5-point refraction curve from inner edge to outer rim (0..1)
    highlightAngle: 135.0,                  // specular rim light angle in degrees (0..360)
    highlightWidth: 0.40,                   // specular highlight spread along the rim (0..1)
  ),
  interaction: ThemeInteraction(
    buttonFeedback: ThemeButtonFeedback.bounce,     // scale | bounce | glow | lift | wiggle | ripple | none
    neighborReaction: ThemeNeighborReaction.repel,  // none | repel | magnetic | dim | wave
    neighborShiftPx: 6.0,                           // neighbor push/pull distance in px (0..14)
    dockMorph: ThemeDockMorph.stretch,              // slide | stretch | fade | pop
    listEntrance: ThemeListEntrance.slideUp,        // none | fade | slideUp | scale | staggerWave
    tabTransition: ThemeTabTransition.scaleFade,    // none | fade | slide | scaleFade
    haptics: ThemeHapticStyle.selection,            // none | light | medium | heavy | selection
    springStiffness: 420.0,                         // SpringSimulation stiffness (100..900)
    springDamping: 20.0,                            // SpringSimulation damping (6..40)
    staggerMs: 35,                                  // wave delay per item in ms (0..120)
  ),
);
```

## Interaction & Physics Engine (`ThemeInteraction`)

Control how buttons react to touch, how **neighboring buttons interact with each other**, how the dock lens morphs, spring physics, and haptic feedback — all editable live inside **Settings -> Customization Engine** or declared in `theme.dart` / `theme.json`:

| Field | Default | Allowed Values / Range | Description |
| --- | --- | --- | --- |
| `buttonFeedback` | `scale` | `scale`, `bounce`, `glow`, `lift`, `wiggle`, `ripple`, `none` | Tactile animation on button press/release (driven by `SpringSimulation`). |
| `neighborReaction` | `none` | `none`, `repel`, `magnetic`, `dim`, `wave` | How neighboring buttons in docks and button groups react when one button is pressed. |
| `neighborShiftPx` | `5.0` | `0.0..14.0` | Horizontal displacement distance in px for `repel`/`magnetic`/`wave`. |
| `dockMorph` | `slide` | `slide`, `stretch`, `fade`, `pop` | Active dock indicator transition choreography. |
| `tabTransition` | `none` | `none`, `fade`, `slide`, `scaleFade` | Content transition when switching top-level tabs. |
| `listEntrance` | `none` | `none`, `fade`, `slideUp`, `scale`, `staggerWave` | Entrance choreography for feed items. |
| `haptics` | `none` | `none`, `light`, `medium`, `heavy`, `selection` | Native haptic vibration feedback on press. |
| `springStiffness` | `380.0` | `100.0..900.0` | Physical spring stiffness for `SpringDescription`. |
| `springDamping` | `24.0` | `6.0..40.0` | Physical spring damping (lower = bouncier overshoot). |
| `staggerMs` | `35` | `0..120` | Delay between neighboring elements in wave animations. |

## Liquid Glass Lens & Specular Optics (`ThemeLens`)

When `effect: ThemeEffect.liquidGlass` is active on an Impeller-capable device, the `shaders/liquid_lens.frag` fragment shader refracts the background along the rounded edge of glass panels, while `_LiquidGlassRimPainter` renders the directional specular bevel highlight. Every `ThemeLens` parameter is strictly clamped so untrusted themes cannot break rendering:

| Field | Type | Default | Safe Clamp Range | Description |
| --- | --- | --- | --- | --- |
| `width` | `double` | `18.0` | `0.0..64.0` | Width of the refracting glass rim band in logical pixels (`uBand`). Values `<= 0.5` disable shader refraction and fall back to blur. |
| `strength` | `double` | `14.0` | `0.0..48.0` | Maximum refraction displacement in logical pixels (`uStrength`, scaled by `specularIntensity`). Values `<= 0.05` fall back to blur. |
| `chromatic` | `double` | `0.08` | `0.0..0.5` | Chromatic aberration offset applied to red (`1 + chromatic`) and blue (`1 - chromatic`) channels (`uChroma`). `0.0` skips extra texture taps. |
| `profile` | `List<double>` (5 floats) | `[0.0, 0.0625, 0.25, 0.5625, 1.0]` | Exactly 5 values in `0.0..1.0` | 5 control points sampled at `k = 0.0, 0.25, 0.5, 0.75, 1.0` with piecewise-linear interpolation inside `liquid_lens.frag`. Shorter lists are padded from defaults; longer lists are truncated to 5. |
| `highlightAngle` | `double` | `135.0` | `0.0..360.0` (wrapped) | Specular rim light direction in CSS degrees (`135°` = top-left to bottom-right, `180°` = top to bottom). |
| `highlightWidth` | `double` | `0.35` | `0.0..1.0` | Spread/reach of the specular rim highlight and inner bevel sheen. |

JSON example:

```json
"lens": {
  "width": 22.0,
  "strength": 16.0,
  "chromatic": 0.1,
  "profile": [0.0, 0.08, 0.3, 0.7, 1.0],
  "highlightAngle": 135.0,
  "highlightWidth": 0.4
}
```

## Supported Surface Effects (`effect`)
- `none`: Standard Material 3 surfaces.
- `liquidGlass`: Multi-layer `BackdropFilter` blur, directional specular bevel rim lighting, ambient orbs, and floating glass dock.
- `brutalist`: Neo-Brutalist crisp borders with hard zero-blur offset shadows (`shadowOffsetX`/`shadowOffsetY`).
- `neomorphic`: Soft embossed dual light/dark shadows.
- `amoled`: Deep `#000000` OLED styling.
- `minimal`: Clean flat cards with fine outlines.
- `retro`: Crisp bordered surfaces pairing cleanly with `ThemePatternType.scanlines` and monospace fonts.

## Generating a `.zip` Theme in Rust

```rust
use std::fs::File;
use std::io::Write;
use zip::write::SimpleFileOptions;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let manifest = serde_json::json!({
        "schemaVersion": 2,
        "id": "rust_brutalist",
        "name": "Rust Neo-Brutalism",
        "author": "dev",
        "effect": "brutalist",
        "borderWidth": 2.4,
        "borderOpacity": 1.0,
        "geometry": {
            "cardRadius": 4,
            "buttonRadius": 4,
            "avatarRadius": 0,
            "quoteBorderWidth": 5
        },
        "chrome": {
            "pattern": "grid",
            "dockIndicator": "line",
            "shadowOffsetX": 5,
            "shadowOffsetY": 5,
            "shadowBlur": 0,
            "pageTransition": "none"
        },
        "dark": {
            "seedColor": "#FF00E676",
            "background": "#FF0B0E11",
            "cardColor": "#FF141A22",
            "borderColor": "#FF00E676",
            "shadowColor": "#FF00E676",
            "quoteBackground": "#FF0E1D17",
            "quoteBorderColor": "#FF00E676"
        }
    });

    let file = File::create("rust_brutalist.zip")?;
    let mut zip = zip::ZipWriter::new(file);
    zip.start_file("theme.json", SimpleFileOptions::default())?;
    zip.write_all(serde_json::to_string_pretty(&manifest)?.as_bytes())?;
    zip.finish()?;
    Ok(())
}
```
