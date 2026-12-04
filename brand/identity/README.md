# PEZVO brand identity

English / Version 1.0 / 1 November 2026

Start with `output/pdf/PEZVO-Brand-Identity.pdf`. It is a 14-page guide covering the brand foundation, proposed audience focus, personality, logo use, colours, typography, graphic language, verbal identity, copy examples, photography direction and applications.

`output/pdf/PEZVO-Visual-Identity-Board.pdf` is the one-page visual reference. A PNG version is in `previews`.

## Files

- `output/pdf`: identity guide and visual board.
- `editable`: 15 editable SVG presentation pages/board, the full brand copy in Markdown, and colour/type/message tokens in JSON and CSS.
- `assets`: unchanged approved PNG, five scalable flat logo adaptations, previous application examples and licensed font files.
- `previews`: visual board PNG and guide cover PNG.
- `source`: authoring script, dependency list and verification results.

## Approved material and proposed guidance

The supplied PEZVO logo, water-drop/ripple accent, tagline and teal/aqua/gold direction are retained. The primary logo on the cover and board is the unchanged approved PNG. Flat vector versions are traced production adaptations from the existing vendor kit; they do not reproduce the original gradients.

Positioning language, audience hypotheses, personality and communication guidance are proposed from the business brief. No market research, trademark search or new photography was commissioned for this package. The stated vision remains an ambition.

The application examples come from the previous vendor kit and retain dummy contact details. Replace those before production or publication. The detailed banner, flyer, uniform and other production layouts remain in that vendor kit.

## Editing

Install the three supplied fonts before editing SVG text. The PDF previews use embedded font subsets and are the visual reference for typography. Original logo images are embedded raster references inside some SVG pages; flat logo variants are vector paths. Do not treat a presentation SVG containing the original PNG as an all-vector logo master.

The source script requires Python with Pillow and ReportLab. All required image and font assets are bundled. Run `python3 source/build_identity.py` from any folder to regenerate PDFs, SVG presentation pages and design tokens. Render new PDFs with Poppler after edits and inspect line wrapping and alignment. The separate Markdown copy document is the editable prose reference; the script contains the condensed presentation copy, so update both if changing the wording.

Colour HEX values are RGB references. A printer must select its output profile and approve colour on the chosen material. Gold is a colour simulation unless a metallic process is specified separately. The identity PDFs are presentation/reference files, not print production artboards for signs, uniforms or packaging.
