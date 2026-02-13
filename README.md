# Proof Sheet — Lightroom Classic Plugin

A Lightroom Classic plugin that generates printable contact sheet JPGs from selected images. Designed for analog film photographers who camera-scan their negatives and want to print a contact sheet to store alongside physical negatives in archival binders.

## Installation

1. Download or clone this repository
2. Copy the `proof-sheet.lrplugin` folder to your Lightroom plugins directory:
   - **Mac:** `~/Library/Application Support/Adobe/Lightroom/Modules/`
   - **Windows:** `C:\Users\[You]\AppData\Roaming\Adobe\Lightroom\Modules\`
3. Open Lightroom Classic, go to **File > Plug-in Manager**
4. Click **Add** and select the `proof-sheet.lrplugin` folder
5. Enable the plugin

### Adding ImageMagick Binaries

The plugin requires a bundled ImageMagick binary to compose the final proof sheet. You need to download it once:

1. Go to https://imagemagick.org/script/download.php
2. Download the **portable/static** build for your platform:
   - **Mac:** Download the macOS binary, rename it to `magick`, and place it in `proof-sheet.lrplugin/bin/mac/`
   - **Windows:** Download the portable Windows build (`.exe`), rename it to `magick.exe`, and place it in `proof-sheet.lrplugin/bin/win/`
3. On Mac, ensure the binary is executable: `chmod +x bin/mac/magick`

The plugin will verify the binary exists on each run and show an error with instructions if it's missing.

## Usage

1. Open Lightroom Classic and switch to the **Library** module
2. Select the images you want on the proof sheet (maintain your desired order)
3. Go to **File > Plug-in Extras > Generate Proof Sheet**
4. Fill in the metadata fields (all optional):
   - Roll Number / ID
   - Date Shot
   - Film Stock
   - EI / ISO
   - Camera & Lens
   - Developer & Dev Time / Temp
   - Notes
5. Choose output size:
   - **8x10** (203mm x 254mm) — standard archival print size
   - **4x6 Postcard** (102mm x 152mm) — compact reference card
6. Choose a save location
7. Click **Generate**

The plugin exports thumbnails, composes the grid with ImageMagick, and saves a high-quality JPG (300dpi, 95% quality) ready for printing.

### Output

- **Filename format:** `proof_[roll]_[date].jpg` (or `proof_sheet_[timestamp].jpg` if no roll/date entered)
- **Frame numbers** appear below each thumbnail
- **Star ratings** (1+) are shown as ★ next to the frame number
- **Pick flags** are shown as ● next to the frame number

## Output Examples

### 8x10 Layout
A 2400x3000px image (8"x10" at 300dpi) with a metadata header at top, followed by a 6-column grid of thumbnails. Each row shows 6 frames — matching a standard 35mm film strip. Frame numbers with rating/pick indicators appear below each row.

### 4x6 Postcard Layout
A 1800x1200px landscape image (6"x4" at 300dpi) with a condensed 2-line header and a 6-column grid. Suitable for quick reference cards or smaller binder pages.

## Known Limitations (v1)

- Only supports 35mm (6-column) layout; no medium format or other film sizes
- No negative inversion or color correction
- Metadata fields are manual entry only (EXIF data from scanning cameras is not used)
- No crop or rotation adjustments on individual frames
- Requires manually downloading and placing ImageMagick binaries
- Frame order follows Lightroom selection order — no automatic sorting options

## Requirements

- Adobe Lightroom Classic (CC 2015 / v5.0 SDK minimum)
- ImageMagick v7 portable binary (see installation instructions above)
- macOS or Windows

## License

[MIT](LICENSE)
