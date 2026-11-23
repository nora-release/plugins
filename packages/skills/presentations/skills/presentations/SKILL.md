---
name: presentations
description: |
  Create or revise an editable PowerPoint deck (.pptx): story, design, native text, tables and charts, generated images, then render and check every slide.
  Use for PPT, PPTX, slide decks, presentations, pitches, lesson slides, and any request involving an attached PowerPoint file.
metadata:
  displayName: Presentations
  icon: rectangle.on.rectangle.angled
  color: orange
  placeholder: Topic, audience, and roughly how many slides
---

# Presentations

Build decks with `python-pptx` run through `uv` (nothing installed globally):

```bash
uv run --with python-pptx python3 build_deck.py
```

Keep the build script next to the output so revisions edit the script and rebuild, rather than patching the .pptx.

## Workflow

1. **Brief.** Audience, purpose, the one core message, slide count, any template or brand. If the request already says, go on without asking.
2. **Sources.** Read every supplied file. For an attached .pptx, inspect it first:
   ```bash
   uv run --with python-pptx python3 - "$PPTX" <<'PY'
   import sys; from pptx import Presentation
   p = Presentation(sys.argv[1])
   print("size", p.slide_width, p.slide_height)
   for i, l in enumerate(p.slide_layouts): print("layout", i, l.name)
   for n, s in enumerate(p.slides, 1):
       print(f"--- slide {n} [{s.slide_layout.name}]")
       for sh in s.shapes:
           if sh.has_text_frame and sh.text_frame.text.strip(): print(" ", sh.name, ":", sh.text_frame.text[:120])
   PY
   ```
   Keep every number, unit, label and caveat exactly; never invent data.
3. **Story.** One sentence per slide, in order. Each slide has one purpose.
4. **Design.** Pick one direction: palette (2–3 colors + neutrals), one font pair, title ≥ 32 pt, body ≥ 17 pt, 16:9 (13.333 × 7.5 in). A supplied template or brand always wins — build on `Presentation(template)` and its layouts.
5. **Visuals.** Per slide decide: the person's image, a generated image (`generate_image`, 16:9, a specific art-direction prompt, one per slide), a native chart/table, or strong typography. Never ask an image model to draw data, labels or UI.
6. **Build.** Native text boxes, `add_table`, `add_chart` (so numbers stay editable), speaker notes for sources. Vary layouts between neighbouring slides.
7. **Render and check.** Convert to images and look at every slide:
   ```bash
   soffice --headless --convert-to pdf --outdir "$OUT" deck.pptx \
     && pdftoppm -r 50 -png "$OUT/deck.pdf" "$OUT/slide"
   ```
   (LibreOffice: `brew install --cask libreoffice`; `pdftoppm` from `brew install poppler`. If neither is available and the person declines installing, check text overflow by estimating line counts and say visual review was not possible.) `read` the slide images a few at a time; fix overflow, overlap, clipped text, low contrast, and empty-looking slides, then rebuild.
8. **Deliver** the .pptx path (and the PDF if useful), with one line on what is in it.

## Design rules

- One composition per slide; no grids of cards by default.
- Title slide minimal; direct, natural copy; no filler subtitles or slogan triads.
- Do not reuse the same image on several slides unless it is a background or brand mark.
- Sources and disclosures go in speaker notes unless they must be visible.

## Honesty

- If image generation fails or no image model is set up, switch that slide to typography or native data and say so.
- If the model cannot see images, say the slides were not visually reviewed.
- Never claim a slide was checked that was not rendered.
