# Custom Themes Guide (`.zip` & GitHub)

By default, the 4PDA Flutter client uses the clean **Material You** (Material 3) theme from its first release. All additional visual styles — including **Liquid Glass** (`BackdropFilter` blur + specular glass borders + floating pill dock), OLED dark palettes, custom wallpapers, and bundled `.ttf`/`.otf` fonts — are user-imported custom themes.

## Importing a Theme

Open **Settings -> Themes & Customization**:
1. **From `.zip` / `.dart` / `.json`**: Place a `.zip` archive, Flutter `theme.dart`, or `theme.json` in your `Downloads` folder or provide its path directly.
2. **From GitHub / URL**: Paste any of the following:
   - A GitHub repository URL (`https://github.com/user/my-theme`) — the app automatically downloads `main.zip` / `master.zip`, `theme.json`, or `theme.dart`.
   - A direct `.zip`, `.dart`, or `theme.json` link (including GitHub `blob` URLs and Release assets).
3. **Flutter / JSON Editor**: Switch between **Flutter (`.dart`)** and **JSON** inside the app to edit, copy, or apply a theme live.

## `.zip` Archive Layout

```text
my-liquid-glass.zip
├── theme.dart        # Or theme.json — required manifest (root or top-level folder)
├── bg.jpg            # Optional wallpaper image (.png, .jpg, .jpeg, .webp)
└── font.ttf          # Optional custom font (.ttf or .otf)
```

## Writing a Theme in Flutter / Dart (`theme.dart`)

You can write themes directly using familiar Flutter/Dart syntax (`FourpdaTheme`, `ThemeData`, `ColorScheme`, `Color(0xFF...)`, `Colors.*`, `LinearGradient`, `BorderRadius.circular(...)`) and import `theme.dart` directly, inside a `.zip`, or straight from a GitHub repository — no compilation required:

```dart
// theme.dart
final theme = FourpdaTheme(
  id: 'ocean_liquid_glass',
  name: 'Ocean Liquid Glass',
  author: 'your_nick',
  version: '1.0.0',
  description: 'Translucent ocean glassmorphism theme',
  effect: ThemeEffect.liquidGlass,
  preferredBrightness: 'dark',
  blurSigma: 22.0,
  surfaceOpacity: 0.26,
  borderRadius: BorderRadius.circular(22),
  borderWidth: 1.1,
  borderOpacity: 0.42,
  specularIntensity: 0.78,
  ambientMotion: true,
  floatingDock: true,
  backgroundImage: 'bg.jpg',
  light: ThemePalette(
    seedColor: Color(0xFF3A6DF0),
    cardColor: Colors.white,
    borderColor: Colors.white,
    gradientColors: [Color(0xFFE3EEFF), Color(0xFFF3E7FF), Color(0xFFD9F3FF)],
  ),
  dark: ThemePalette(
    seedColor: Color(0xFF6EA8FF),
    background: Color(0xFF0A0F1F),
    cardColor: Color(0xFF1A2540),
    appBarColor: Color(0xFF131D36),
    dockColor: Color(0xFF182442),
    borderColor: Color(0xFF9AC7FF),
    gradientColors: [Color(0xFF090D1C), Color(0xFF132042), Color(0xFF1F163B)],
  ),
);
```

Standard Flutter `ThemeData(...)` snippets (with `ColorScheme.fromSeed`, `scaffoldBackgroundColor`, `cardTheme: CardThemeData(color: ...)`, `appBarTheme: AppBarTheme(backgroundColor: ...)`, `navigationBarTheme: NavigationBarThemeData(backgroundColor: ...)`) are also parsed automatically!

## `theme.json` Schema (v1)

```json
{
  "schemaVersion": 1,
  "id": "ocean_liquid_glass",
  "name": "Ocean Liquid Glass",
  "author": "your_nick",
  "version": "1.0.0",
  "description": "Translucent ocean glassmorphism theme",
  "effect": "liquidGlass",
  "preferredBrightness": "dark",
  "blurSigma": 22,
  "surfaceOpacity": 0.26,
  "borderRadius": 22,
  "borderWidth": 1.1,
  "borderOpacity": 0.42,
  "specularIntensity": 0.78,
  "ambientMotion": true,
  "cardElevation": 0,
  "postDensity": 1.0,
  "floatingDock": true,
  "backgroundImage": "bg.jpg",
  "backgroundOpacity": 0.35,
  "fontFamily": "OceanSans",
  "fontFile": "font.ttf",
  "light": {
    "seedColor": "#FF3A6DF0",
    "cardColor": "#FFFFFFFF",
    "borderColor": "#FFFFFFFF",
    "gradientColors": ["#FFE3EEFF", "#FFF3E7FF", "#FFD9F3FF"],
    "gradientAngle": 135
  },
  "dark": {
    "seedColor": "#FF6EA8FF",
    "background": "#FF0A0F1F",
    "cardColor": "#FF1A2540",
    "appBarColor": "#FF131D36",
    "dockColor": "#FF182442",
    "borderColor": "#FF9AC7FF",
    "gradientColors": ["#FF090D1C", "#FF132042", "#FF1F163B"],
    "gradientAngle": 140
  }
}
```

### Supported `effect` Values
- `none`: Standard Material 3 surfaces.
- `liquidGlass`: Translucent cards, `BackdropFilter` blur, ambient gradient/wallpaper backdrop, specular borders, and optional floating pill dock.
- `amoled`: Pure black `#000000` OLED-friendly styling.
- `minimal`: Flat low-elevation cards with crisp borders.

## Generating a `.zip` Theme in Rust

Because themes are standard `.zip` archives with a JSON manifest, you can build or procedurally generate themes in Rust (or any language) and publish the `.zip` or repository directly on GitHub:

```rust
use std::fs::File;
use std::io::Write;
use zip::write::SimpleFileOptions;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let manifest = serde_json::json!({
        "schemaVersion": 1,
        "id": "rust_liquid_glass",
        "name": "Rust Liquid Glass",
        "author": "dev",
        "effect": "liquidGlass",
        "blurSigma": 22.0,
        "surfaceOpacity": 0.26,
        "borderRadius": 22.0,
        "specularIntensity": 0.78,
        "ambientMotion": true,
        "floatingDock": true,
        "dark": {
            "seedColor": "#FF6EA8FF",
            "gradientColors": ["#FF080D1B", "#FF14244A", "#FF1E1338"]
        }
    });

    let file = File::create("rust_liquid_glass.zip")?;
    let mut zip = zip::ZipWriter::new(file);
    zip.start_file("theme.json", SimpleFileOptions::default())?;
    zip.write_all(serde_json::to_string_pretty(&manifest)?.as_bytes())?;
    zip.finish()?;
    Ok(())
}
```
