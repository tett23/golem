// Probe 7: dashed stroke with fractional dash/gap, horizontal scaling and skew on text, miter limit.
// Built-in [PDF/X-4:2008 (日本)] preset; the document is closed without saving.
var outPath = "/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures";
Folder(outPath).create();
var d = app.documents.add(false);
d.documentPreferences.pageWidth = "60mm"; d.documentPreferences.pageHeight = "60mm"; d.documentPreferences.facingPages = false;
d.viewPreferences.horizontalMeasurementUnits = MeasurementUnits.MILLIMETERS; d.viewPreferences.verticalMeasurementUnits = MeasurementUnits.MILLIMETERS;
var log = [];
try {
  var sd = d.strokeStyles.add({name: "Probe Dash"});
} catch (e) { sd = null; }
var ds = d.dashedStrokeStyles.add({name: "Probe Dash Style", dashArray: [1.3, 0.7, 2.25, 0.45]});
var r = d.pages[0].rectangles.add({geometricBounds: [5, 5, 25, 55], fillColor: d.swatches.itemByName("None"), strokeColor: d.swatches.itemByName("Black")});
r.strokeWeight = 0.7; r.strokeType = ds; r.miterLimit = 7.5;
var t = d.pages[0].textFrames.add({geometricBounds: [30, 5, 45, 55], contents: "Scaled skew"});
t.texts[0].appliedFont = app.fonts.itemByName("Arial\tRegular"); t.texts[0].pointSize = 9.3;
t.texts[0].horizontalScale = 83.5; t.texts[0].skew = 7; t.texts[0].tracking = 13; t.texts[0].baselineShift = 0.7;
d.metadataPreferences.documentTitle = "7 operators";
try { d.exportFile(ExportFormat.PDF_TYPE, File(outPath + "/7-operators.pdf"), false, app.pdfExportPresets.itemByName("[PDF/X-4:2008 (日本)]")); log.push("exported"); } catch (e) { log.push("ERR " + e); }
d.close(SaveOptions.NO);
log.push("docs=" + app.documents.length);
log.join("\n");
