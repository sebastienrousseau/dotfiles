---
render_with_liquid: false
---

# Themes

Themes are auto-generated from wallpapers. K-Means clustering in CIELAB color space extracts dominant colors. Every theme is WCAG AAA compliant.

A generated catalog ships in `defaults/.theme-manifest/themes.toml`; `dot theme rebuild` makes themes from your own wallpapers in `~/.local/share/dotfiles/themes.toml`, beside it. Run `dot theme list` to see what's available.

## Source of truth

Wallpapers, not `themes.toml`, are the source of truth. They come from two places:

1. **System wallpapers**, only with `DOTFILES_THEME_SYSTEM=1`: macOS `/System/Library/Desktop Pictures/`, Linux `/usr/share/backgrounds/` and `/usr/share/wallpapers/`
2. **Custom wallpapers** — `~/Pictures/Wallpapers/` (custom overrides system on name collision)

`extract-theme.py` runs K-Means++ in CIELAB on each wallpaper, generates a 16-color terminal palette plus UI/app mappings, and enforces WCAG AAA contrast. Semantic status colors are tuned independently for light and dark appearances so error, warning, success, and info remain distinct under protan, deutan, and tritan simulation. `rebuild-themes.sh` orchestrates discovery → parallel extraction → assembly into the catalog (cached in `~/.cache/dotfiles/themes/`, regenerated only when wallpapers change).

Both files are **generated**. Do not edit them directly.

It lives outside `.chezmoidata/` on purpose: chezmoi hands everything under `.chezmoidata/` to every template it renders, and with the manifest there `chezmoi apply --dry-run` took about 1.9 s instead of under 1 s. Theme templates load it themselves, with your own themes in front, through the `theme-subset` partial and pass the result to the `theme-name` partial.

## Quick Start

```bash
dot theme              # Interactive picker (paired wallpaper themes only)
dot theme tahoe-dark   # Switch directly
dot theme toggle       # Swap dark↔light within current family
dot theme rebuild      # Make themes from your own wallpapers
dot theme list         # Show paired themes, and where each comes from
```

## Runtime Apply Behavior

`dot theme` writes the selected theme to machine-local chezmoi data, validates and regenerates target configs inside a serialized transaction, then attempts live reloads for running applications. The tracked `.chezmoidata.toml` remains the fresh-install default. A required failure restores file and symlink snapshots; optional applications report typed skip/failure outcomes.

- **macOS**:
  - Applies system Light/Dark appearance via `osascript` (`System Events`)
  - Applies the wallpaper's derived accent color via `defaults write -g AppleAccentColor` and `AppleHighlightColor`
  - Forces UI refresh via `killall cfprefsd SystemUIServer Dock "System Settings"`
  - Sets desktop wallpaper across all displays via `osascript`
- **Linux**:
  - Applies desktop color scheme through `gsettings`
  - Sets `picture-uri` and `picture-uri-dark` separately
  - Auto-converts HEIC → PNG via `magick`/`heif-convert`/`convert`
  - DMS (Dank Material Shell) integration when present

## Theme Naming

Themes follow the pattern `<wallpaper-name>-<dark|light>`. The wallpaper filename (lowercased, hyphenated) becomes the theme family.

Examples (depend on what's present on your system):

| Wallpaper file | Generated themes |
|:---|:---|
| `~/Pictures/Wallpapers/tahoe.heic` (dynamic HEIC, 2 frames) | `tahoe-dark`, `tahoe-light` |
| `/System/Library/Desktop Pictures/Sonoma.heic` | `sonoma-dark`, `sonoma-light` |
| `/System/Library/Desktop Pictures/.thumbnails/Monterey Dark.heic` + `Monterey Light.heic` | `monterey-dark`, `monterey-light` |

Only paired themes (with both dark and light variants) appear in `dot theme` and `dot theme list`.

## Custom Wallpapers — Dynamic HEIC

Custom wallpapers in `~/Pictures/Wallpapers/` ship as Apple-compatible dynamic HEIC files: a single `.heic` containing both light and dark images, tagged with `apple_desktop:apr` XMP metadata. macOS auto-switches the displayed image based on appearance mode.

To merge separate dark + light pairs into a single dynamic HEIC:

```bash
bash plugins/theme/libexec/merge-wallpaper.sh           # merge all pairs in ~/Pictures/Wallpapers/
bash plugins/theme/libexec/merge-wallpaper.sh tahoe     # merge a specific family
bash plugins/theme/libexec/merge-wallpaper.sh --dry-run # preview only
```

## Generated Theme Schema

Each theme block in the generated `themes.toml` follows this schema:

```toml
[themes.example-dark]
mode = "dark"               # "dark" or "light"
family = "example"          # groups dark/light variants
macos_accent = 4            # derived from accent hue (0-6, -1=Graphite)
wallpaper = "/path/to/wallpaper.heic"
source = "custom"           # "custom" or "system"

[themes.example-dark.term]
bg, fg, cursor, cursor_text, sel_bg, sel_fg
c0  .. c15                  # 16 ANSI colors

[themes.example-dark.ui]
accent, accent_text         # black/white text always >= 7:1 against accent
error, warning, success, info
panel, border               # contrast-bound (1.03-2.0 for panel, 1.08-3.5 for border)

[themes.example-dark.app]
nvim, nvim_style, lualine
gtk_theme, gtk_icon, gnome_shell, gnome_gtk
vscode, vscode_dark, vscode_light
cat_wallpaper
starship_palette
```

## Adding a Theme

To add a new theme, add a wallpaper — there are no manual TOML edits.

1. Drop a wallpaper into `~/Pictures/Wallpapers/`
2. (Optional) Use `merge-wallpaper.sh` to combine separate dark/light files into a single dynamic HEIC
3. Run `dot theme rebuild` (about 1 to 4 seconds per wallpaper, four at a time)
4. Run `dot theme <name>` to test
5. Verify with `chezmoi diff` before applying

## Palette Quality Audit

Every generated catalog is checked independently of the generator:

```bash
make audit-palettes
python3 plugins/theme/libexec/audit-palettes.py --json
python3 plugins/theme/libexec/audit-palettes.py --theme maui-dark
```

The versioned report checks body and semantic text contrast, focus and
selection contrast, truecolor ANSI readability, separately quantized
xterm-256 readability, wallpaper-support color distance, and semantic-role
distance under protan/deutan/tritan simulation. The committed 296-theme catalog
has no exceptions; a failure exits non-zero and identifies the theme, metric,
observed value, and required floor.

For best results, wallpapers should be 6016×6016 dynamic HEIC with ~1.6× brightness ratio between dark and light variants (golden ratio). Lower-resolution images are auto-resized; non-paired wallpapers are skipped from the picker.

## See Also

- [Theming Guide](../guides/THEMING.md) — full pipeline documentation
- [Utilities](UTILS.md) — `dot theme` command reference
