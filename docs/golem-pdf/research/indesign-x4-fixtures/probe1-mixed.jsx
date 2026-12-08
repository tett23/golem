// Probe 1: fonts, vertical text, missing glyph, spot colour, transparency, gradient, metadata.
// Exported with the built-in [PDF/X-4:2008 (日本)] preset; the document is closed without saving.
var outDir = Folder("/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures");
var doc = app.documents.add(false);
doc.documentPreferences.pageWidth = "100mm";
doc.documentPreferences.pageHeight = "100mm";
doc.documentPreferences.facingPages = false;
doc.viewPreferences.horizontalMeasurementUnits = MeasurementUnits.MILLIMETERS;
doc.viewPreferences.verticalMeasurementUnits = MeasurementUnits.MILLIMETERS;
var pg = doc.pages[0];
function tf(b, s, font, size) {
  var t = pg.textFrames.add({geometricBounds: b, contents: s});
  t.texts[0].appliedFont = app.fonts.itemByName(font);
  t.texts[0].pointSize = size;
  return t;
}
tf([5,5,12,95], "Arial OTTT Hamburg", "Arial\tRegular", 9);
tf([12,5,19,95], "Helvetica TTC Hamburg", "Helvetica\tRegular", 9);
tf([19,5,26,95], "Minion CFF Hamburg", "Minion Pro\tRegular", 9);
// U+3042 is not in Minion Pro: InDesign shows a missing glyph.
tf([26,5,33,95], "Minion missing あ end", "Minion Pro\tRegular", 9);
tf([33,5,40,95], "小塚明朝 横組", "小塚明朝 Pr6N\tR", 9);
var v = tf([42,80,95,95], "縦書き「テスト」。ー", "小塚明朝 Pr6N\tR", 10);
v.parentStory.storyPreferences.storyOrientation = StoryHorizontalOrVertical.VERTICAL;
var spot = doc.colors.add({name: "Probe Spot", model: ColorModel.SPOT, space: ColorSpace.CMYK, colorValue: [0, 60, 100, 0]});
var r1 = pg.rectangles.add({geometricBounds: [45,5,60,30], fillColor: spot, strokeColor: doc.swatches.itemByName("None")});
var r2 = pg.rectangles.add({geometricBounds: [45,35,60,60], fillColor: spot, fillTint: 40, strokeColor: doc.swatches.itemByName("None")});
r2.transparencySettings.blendingSettings.opacity = 50;
r2.transparencySettings.blendingSettings.blendMode = BlendMode.MULTIPLY;
var r3 = pg.rectangles.add({geometricBounds: [62,5,77,30], fillColor: doc.swatches.itemByName("Black"), strokeColor: doc.swatches.itemByName("None")});
r3.transparencySettings.dropShadowSettings.mode = ShadowMode.DROP;
var g = doc.gradients.add({name: "Probe Gradient", type: GradientType.LINEAR});
g.gradientStops[0].stopColor = spot;
g.gradientStops[1].stopColor = doc.swatches.itemByName("Black");
pg.rectangles.add({geometricBounds: [62,35,77,60], fillColor: g, strokeColor: doc.swatches.itemByName("None")});
var tt = tf([80,5,90,60], "Transparent text", "Arial\tRegular", 12);
tt.transparencySettings.blendingSettings.opacity = 60;
doc.metadataPreferences.documentTitle = "Probe 文書 title";
doc.metadataPreferences.author = "Probe Author";
doc.metadataPreferences.description = "Probe subject";
doc.metadataPreferences.keywords = ["alpha", "beta"];
var preset = app.pdfExportPresets.itemByName("[PDF/X-4:2008 (日本)]");
doc.exportFile(ExportFormat.PDF_TYPE, File(outDir.fsName + "/probe1-mixed.pdf"), false, preset);
doc.close(SaveOptions.NO);
"ok";
