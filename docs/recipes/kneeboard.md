# Kneeboard Pages

A mission can add image pages to the in-cockpit kneeboard. DCS shows them after the aircraft's own pages.

## Folder Layout

Put the images in a `KNEEBOARD` folder at the root of the `.miz`, beside `mission`:

| Path in the `.miz`                   | Shown in                        |
| ------------------------------------ | ------------------------------- |
| `KNEEBOARD/IMAGES/*.png`             | Every aircraft                  |
| `KNEEBOARD/<unit type>/IMAGES/*.png` | Only aircraft of that unit type |

`<unit type>` is the unit's `type` string in the `mission` file, such as `FA-18C_hornet`, `F-16C_50`, or `A-10C_2`, not the display name. Match the case of the folder names exactly. DCS shows the pages in file name order. Give each file a zero-padded numeric prefix (`01-comms.png`, `02-airfields.png`) to set the order. Without one, `fa-18c-carrier.png` comes before `fa-18c-shore.png`.

Mission pages need no `mapResource` or `dictionary` entries.

## Aspect Ratio

Draw pages at 2:3 portrait. DCS stretches each image over the whole kneeboard without keeping its proportions (`image_page_template` in `Scripts/Aircrafts/_Common/Cockpit/KNEEBOARD/indicator/init.lua`). The cockpit kneeboard is 0.142 × 0.214 (`declare_kneeboard_device.lua`), a 2:3 portrait, and the default 2D kneeboard window is 2:3 too. ED's own 768 × 1024 (3:4) pages are drawn 12.5% taller than they are.

A pilot who resizes the 2D window distorts every page, so no aspect ratio is correct in that case.

## Resolution

Use 1024 × 1536. It is sharper than ED's 768 px page width, and a page of text tables is about 110 KB as PNG after oxipng.

The 2D window is half the screen height wide by default, about 540 px on a 1080p screen, so pages wider than about 1536 px add no detail for most pilots. Every byte in the `.miz` is downloaded by every player who joins a server. VEAF measured 36 pages at 1536 × 2304 adding 9 to 18 MB to a mission, and chose 1024 × 1536 for that reason.

Text on a 1024 px page is drawn at about half its size in the default 2D window on a 1080p screen. A 22 px font is drawn at about 12 px.

## File Format

DCS loads `.png`, `.jpg`, `.bmp`, `.tga`, and `.dds` pages.

| Content                   | Format                                                                                                                                                                                                                                                                                 |
| ------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Text, tables, diagrams    | 24-bit RGB PNG. JPEG blurs text edges and is not smaller for text pages. Compress with [oxipng](https://github.com/oxipng/oxipng) with color type and bit depth reductions turned off, so it does not write a palette PNG. Level 6 is about 25% smaller than Pillow's `optimize=True`. |
| Photos and scanned charts | JPEG at quality 80.                                                                                                                                                                                                                                                                    |

Do not save indexed (palette) or 1-bit PNGs. Pilots report the white background of such pages drawn red in DCS.

## Safe Area

The 2D window draws its controls over two corners of the page. On a 1024 × 1536 page, keep text out of the top-left 75 × 120 px and the bottom-right corner below y = 1450 and right of x = 975. Margins of 80 px on the left and right and 96 px at the bottom cover both.

## Sources

- `Scripts/Aircrafts/_Common/Cockpit/KNEEBOARD/` in the DCS install
- VEAF Mission Creation Tools, [`docs/agents/dcs-runtime-traps.md`](https://github.com/VEAF/VEAF-Mission-Creation-Tools/blob/develop/docs/agents/dcs-runtime-traps.md) (kneeboard stretching and safe area, measured 2026-10-18) and `FIX-KNEEBOARD-PAGE-WEIGHT`
- [OpenKneeboard DCS documentation](https://github.com/OpenKneeboard/OpenKneeboard/blob/master/docs/features/dcs.md) (`KNEEBOARD/IMAGES`)
- DCS forum: [custom imported kneeboard PNG shows up red](https://forum.dcs.world/topic/314073-custom-imported-kneeboard-png-shows-up-red)
