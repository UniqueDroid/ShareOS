# ShareOS

Open NAS firmware for D-Link ShareCenter boxes. This folder holds the ShareOS logo as vector files and the rules for using it across the box UI, the website and the icons. Colour, type, spacing and radius values are in [`tokens.json`](tokens.json).

## Starting point

Until now the logo only existed as PNG rasters in the repo (`src/shareos-core/www/logo-light.png`, `logo-dark.png`, `icon-512.png`, 421 × 266 and 512 × 512 px). Every file here is an **SVG redraw** of that logo: same idea, same colours, same spelling.

**The idea:** a NAS enclosure with three drive bays stands in front of a cloud. Circuit traces with ring nodes run out in every direction: local storage that shares to the network.

**Spelling:** always **ShareOS** (one word, capital S, capital OS). In the wordmark, "Share" is a single colour (`logo-ink`) and "OS" carries the gradient `brand-cyan` → `brand-blue`. Only the box UI uses the all-caps text fallback `SHAREOS`.

## The files

| | File(s) | Use |
|---|---|---|
| **A · Original, vectorised** | `logos/shareos-logo-stacked-light.svg`, `…-dark.svg` | Drop-in replacement for `logo-light.png` / `logo-dark.png`: login page, website hero, GitHub README. Primary logo. |
| **B · Horizontal** | `logos/shareos-logo-horizontal-light.svg`, `…-dark.svg` | Box UI header (`.brandlogo`, 72 px tall), website navigation, social preview. Far more legible than A at small heights. |
| **C · App icon + favicon** | `app-icons/shareos-app-icon.svg`, `shareos-favicon.svg` | Replaces `icon-512.png` / `icon-192.png` / `apple-touch-icon.png`. The favicon is a **simplified** mark (no cloud or diagonals, heavier lines) for 16–48 px. |
| **D · Mono / accent colour** | `logos/shareos-logo-mono.svg`, `shareos-mark-mono.svg` | Single colour in `currentColor`. Embedded inline in the box UI it follows the chosen accent (Blue, Teal, Green, Orange …) and replaces the current CSS `filter` hue-rotate trick (`LOGO_FILTER` in `core.js`). |
| Mark only | `logos/shareos-mark.svg` | Where the name already sits next to it (sidebar, splash). |
| Wordmark only | `logos/shareos-wordmark-light.svg`, `…-dark.svg` | Running contexts, footers, banners. |

All files are pure vectors with no font dependency (text converted to outlines), with `<title>` and `role="img"` for screen readers.

**Where to use what:** A as the primary logo, B in the box UI header, D (inline) wherever the accent colour should apply, C for all icons.

## Colour

The gradient runs diagonally from top left to bottom right: `brand-cyan` (0 %) → `brand-blue` (55 %) → `brand-violet` (100 %). It belongs to the logo and the mark only; none of the three brand colours is legible enough as text on a light ground. For text use `text`, `muted` and `accent`.

- `logo-ink` colours "Share": `#0b1624` on light grounds, `#f2f7fd` on dark grounds. That is why A, B and the wordmark each come as `-light` (for light grounds) and `-dark` (for dark grounds).
- `logo-tile` (`#1b2433`) is the app icon tile, the same in both themes.

## Type

The wordmark is set in **Audiowide** (Google Fonts, SIL OFL), stretched to 112 % width. That is the closest match to the existing wordmark; the PNG's original typeface is unknown. Audiowide is for the **name only**. The website uses Inter (`font-sans`), the box UI JetBrains Mono (`font-mono`).

## Usage rules

- **Clear space:** keep at least the height of the wordmark's "S" free on every side; for the mark alone, a quarter of its width.
- **Minimum sizes:** A from 160 px wide, B from 28 px tall, mark from 48 px. Below that, use the favicon (C).
- **Don't** recolour the gradient (that is what D is for), distort, add shadows or outlines, or split or reorder "Share" and "OS".
- On busy or mid-tone backgrounds, use the app icon (C) instead of the free-standing logo.
- The `-mono` files use `currentColor`. Loaded as `<img>` they render black; they only pick up the accent colour when the SVG is inline in the HTML.

## Next steps

- PNG exports (192 / 512 / maskable, 64 px favicon) can be generated from the SVGs, e.g. `rsvg-convert -w 512 app-icons/shareos-app-icon.svg -o icon-512.png`.
