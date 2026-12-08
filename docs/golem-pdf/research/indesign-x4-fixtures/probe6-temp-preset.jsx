// Probe 6: a temporary export preset named "golem-x4-probe-tmp", copied from [PDF/X-4:2008 (日本)].
// Case 6a: output intent profile "Japan Web Coated (Ad)" (not in the ICC registry), tagged PDF and layers on.
// The built-in preset is not modified; the temporary preset is removed at the end; the document is closed without saving.
var outPath = "/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures";
Folder(outPath).create();
var base = app.pdfExportPresets.itemByName("[PDF/X-4:2008 (日本)]");
var log = [];
var p = app.pdfExportPresets.add({name: "golem-x4-probe-tmp"});
try {
  var props = base.properties;
  delete props.name; delete props.id; delete props.index; delete props.parent; delete props.isValid;
  try { p.properties = props; } catch (e) { log.push("copy " + e); }
  p.pdfXProfile = "Japan Web Coated (Ad)";
  p.includeStructure = true;
  p.exportLayers = true;
  log.push("tmp std=" + p.standardsCompliance + " xprof=" + p.pdfXProfile + " struct=" + p.includeStructure + " layers=" + p.exportLayers);
  var d = app.documents.add(false);
  try {
    d.documentPreferences.pageWidth = "60mm"; d.documentPreferences.pageHeight = "60mm"; d.documentPreferences.facingPages = false;
    d.viewPreferences.horizontalMeasurementUnits = MeasurementUnits.MILLIMETERS; d.viewPreferences.verticalMeasurementUnits = MeasurementUnits.MILLIMETERS;
    var t = d.pages[0].textFrames.add({geometricBounds: [5, 5, 15, 55], contents: "Tagged line"});
    t.texts[0].appliedFont = app.fonts.itemByName("Arial\tRegular");
    var l2 = d.layers.add({name: "Probe Layer 2"});
    var t2 = d.pages[0].textFrames.add({geometricBounds: [20, 5, 30, 55], contents: "Layer two"});
    t2.texts[0].appliedFont = app.fonts.itemByName("Arial\tRegular"); t2.itemLayer = l2;
    d.metadataPreferences.documentTitle = "6a temp preset";
    d.exportFile(ExportFormat.PDF_TYPE, File(outPath + "/6a-jwc-tagged-layers.pdf"), false, p);
    log.push("6a exported");
  } catch (e) { log.push("6a ERROR " + e); }
  d.close(SaveOptions.NO);
} finally {
  p.remove();
}
var left = 0; for (var i = 0; i < app.pdfExportPresets.length; i++) if (app.pdfExportPresets[i].name == "golem-x4-probe-tmp") left++;
log.push("temp presets left=" + left + " docs=" + app.documents.length);
log.join("\n");
