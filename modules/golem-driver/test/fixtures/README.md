# Driver test data

The Golem projects used by the driver tests are listed in [Driver examples](../../../../examples/driver/README.md).

| Directory | Contents |
| --- | --- |
| `bundled-diagnostics/` | a small project that calls each command Golem implements in bundled Emet so that it gives a diagnostic; `BundledGoldenSpec` keeps its IR, diagnostics and dependencies, and `scripts/determinism.sh` builds it. It is not under `examples/driver/`, whose books the PDF tests build without errors ([root ADR 0611](../../../../docs/adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)) |
| `figures-external/` | figures written by Inkscape, LibreOffice Draw, Chromium's print, matplotlib, pdfTeX, LuaTeX and draw.io, with their sources and commands in its `README.md`; `FigureExternalSpec` places each, expects it placed or refused as the README says, and compares each placed PDF with its page in `pdftoppm` ([docs/adr/0232](../../../../docs/adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)) |
| [Unicode fonts](unicode-fonts/README.md) | Subset fonts for testing Unicode font selection. |
