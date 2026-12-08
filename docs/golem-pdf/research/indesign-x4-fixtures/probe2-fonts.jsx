// Probe 2: unhinted TrueType, symbolic TrueType, bitmap font, PUA missing glyphs, vertical proportional metrics.
// Exported with the built-in [PDF/X-4:2008 (日本)] preset; the document is closed without saving.
var outDir = Folder("/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures");
var doc = app.documents.add(false);
doc.documentPreferences.pageWidth = "100mm";
doc.documentPreferences.pageHeight = "100mm";
doc.documentPreferences.facingPages = false;
doc.viewPreferences.horizontalMeasurementUnits = MeasurementUnits.MILLIMETERS;
doc.viewPreferences.verticalMeasurementUnits = MeasurementUnits.MILLIMETERS;
var pg = doc.pages[0];
var log = [];
function tf(b, s, font, size) {
  var t = pg.textFrames.add({geometricBounds: b, contents: s});
  var f = app.fonts.itemByName(font);
  log.push(font + " valid=" + f.isValid);
  t.texts[0].appliedFont = f;
  t.texts[0].pointSize = size;
  return t;
}
tf([5,5,12,95], "Optima unhinted", "Optima\tRegular", 9);
tf([12,5,19,95], "Wing ABC", "Wingdings\tRegular", 9);
tf([19,5,26,95], "中文ABC", "GB18030Bitmap\tRegular", 9);
tf([26,5,33,95], "Arial pua  end", "Arial\tRegular", 9);
tf([33,5,40,95], "Minion pua  end", "Minion Pro\tRegular", 9);
tf([40,5,47,95], "Koz pua  end", "小塚明朝 Pr6N\tR", 9);
var v = tf([50,70,95,95], "「あい」、ーAB", "小塚明朝 Pr6N\tR", 10);
v.parentStory.storyPreferences.storyOrientation = StoryHorizontalOrVertical.VERTICAL;
try { v.texts[0].otfProportionalMetrics = true; log.push("vpal on"); } catch (e) { log.push("vpal err " + e); }
var v2 = tf([50,45,95,65], "「あい」、ー", "ヒラギノ明朝 ProN\tW3", 10);
v2.parentStory.storyPreferences.storyOrientation = StoryHorizontalOrVertical.VERTICAL;
try { v2.texts[0].otfProportionalMetrics = true; } catch (e) {}
doc.metadataPreferences.documentTitle = "Probe 2";
var preset = app.pdfExportPresets.itemByName("[PDF/X-4:2008 (日本)]");
doc.exportFile(ExportFormat.PDF_TYPE, File(outDir.fsName + "/probe2-fonts.pdf"), false, preset);
doc.close(SaveOptions.NO);
log.join("\n");
