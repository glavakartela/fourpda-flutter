# Custom Themes Guide (`.zip` & GitHub)

The 4PDA Flutter client supports user-created visual themes with Material 3 color palettes, **Liquid Glass** (`BackdropFilter` blur + specular glass borders + floating pill dock), custom wallpapers, and bundled `.ttf`/`.otf` fonts.

## Importing a Theme

Open **Settings -> Themes & Customization**:
1. **From `.zip` archive**: Place a `.zip` file in your `Downloads` folder or provide its path directly.
2. **From GitHub / URL**: Paste any of the following:
   - A GitHub repository URL (`https://github.com/user/my-theme`) — the app automatically downloads `main.zip` / `master.zip` or `theme.json`.
   - A direct `.zip` link (e.g., a GitHub Release asset).
   - A direct raw `theme.json` URL.
3. **JSON / Export**: Customize sliders inside the app and export your active theme as a ready-to-share `theme.json`.

## `.zip` Archive Layout

```text
my-liquid-glass.zip
├── theme.json        # Required manifest (root or inside a single top-level folder)
├── bg.jpg            # Optional wallpaper image (.png, .jpg, .jpeg, .webp)
└── font.ttf          # Optional custom font (.ttf or .otf)
```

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
