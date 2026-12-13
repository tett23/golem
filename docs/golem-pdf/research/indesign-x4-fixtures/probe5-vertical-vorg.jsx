// Probe 5: vertical text with Kozuka glyphs whose VORG differs from the default 880 (full-width digits and symbols).
// Built-in [PDF/X-4:2008 (日本)] preset; the document is closed without saving.
var outPath = "/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures";
Folder(outPath).create();
var d = app.documents.add(false);
d.documentPreferences.pageWidth = "60mm"; d.documentPreferences.pageHeight = "60mm"; d.documentPreferences.facingPages = false;
d.viewPreferences.horizontalMeasurementUnits = MeasurementUnits.MILLIMETERS; d.viewPreferences.verticalMeasurementUnits = MeasurementUnits.MILLIMETERS;
var t = d.pages[0].textFrames.add({geometricBounds: [5, 40, 55, 55], contents: "０１２＃＄あ"});
t.texts[0].appliedFont = app.fonts.itemByName("小塚明朝 Pr6N\tR"); t.texts[0].pointSize = 10;
t.parentStory.storyPreferences.storyOrientation = StoryHorizontalOrVertical.VERTICAL;
d.metadataPreferences.documentTitle = "5 vertical vorg";
var r = "ok";
try { d.exportFile(ExportFormat.PDF_TYPE, File(outPath + "/5-vertical-vorg.pdf"), false, app.pdfExportPresets.itemByName("[PDF/X-4:2008 (日本)]")); } catch (e) { r = "ERR " + e; }
d.close(SaveOptions.NO);
r + " docs=" + app.documents.length;
