# Keepwright Look-Dev Reference Board & Process (Step 0)

## Target Style
> **Grounded diorama-real** — crisp architectural form, believable natural light and bounce, scanned CC0 materials with real depth, and deliberate placed weathering rather than noisy procedural shaders.

## Reference Board (`docs/lookdev/references/`)
Place 3–5 target reference images in `docs/lookdev/references/` (`.png`, `.jpg`, or `.webp`). The comparison tool automatically includes them in every side-by-side report.

## Process Rules
1. **Change one thing at a time.**
2. **Capture locked shots** before and after every change:
   ```bash
   python3 tools/lookdev_compare.py capture 00_baseline
   python3 tools/lookdev_compare.py capture 01_gray_clay
   python3 tools/lookdev_compare.py report \
     --before docs/lookdev/shots/00_baseline \
     --after  docs/lookdev/shots/01_gray_clay
   ```
3. **Human judges whether each change stays** based on the side-by-side shots and frame times.
