// Probe 4: shared-glyph ActualText, overflowing nested clips, Minion with more than 256 glyphs.
// Built-in [PDF/X-4:2008 (日本)] preset; only documents created here are closed (without saving).
var outPath = "/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures";
Folder(outPath).create();
var base = app.pdfExportPresets.itemByName("[PDF/X-4:2008 (日本)]");
var log = [], cur = null;
function newDoc(w, h) {
  var d = app.documents.add(false); cur = d;
  d.documentPreferences.pageWidth = (w || 80) + "mm"; d.documentPreferences.pageHeight = (h || 80) + "mm"; d.documentPreferences.facingPages = false;
  d.viewPreferences.horizontalMeasurementUnits = MeasurementUnits.MILLIMETERS; d.viewPreferences.verticalMeasurementUnits = MeasurementUnits.MILLIMETERS;
  return d;
}
function text(d, b, s, font, size) {
  var t = d.pages[0].textFrames.add({geometricBounds: b, contents: s});
  t.texts[0].appliedFont = app.fonts.itemByName(font); t.texts[0].pointSize = size; return t;
}
function exp(d, name) {
  try { d.exportFile(ExportFormat.PDF_TYPE, File(outPath + "/" + name + ".pdf"), false, base); log.push(name + " exported"); }
  catch (e) { log.push(name + " EXPORT ERROR " + e); }
}
function run(name, f) {
  cur = null;
  try { f(); } catch (e) { log.push(name + " ERROR line " + e.line + ": " + e); }
  if (cur !== null && cur.isValid) cur.close(SaveOptions.NO);
}
run("4a", function () {
  var d = newDoc();
  text(d, [5,5,15,75], "一⼀一 字", "小塚明朝 Pr6N\tR", 10);
  d.metadataPreferences.documentTitle = "4a shared glyph";
  exp(d, "4a-shared-glyph");
});
run("4b", function () {
  var d = newDoc();
  var c = d.pages[0].rectangles.add({geometricBounds: [30,30,50,50]});
  c.fillColor = d.swatches.itemByName("None");
  for (var i = 1; i <= 34; i++) {
    c = c.rectangles.add({geometricBounds: [30 - i * 0.5, 30 - i * 0.5, 50 + i * 0.5, 50 + i * 0.5]});
    c.fillColor = d.swatches.itemByName("None");
    c.rotationAngle = 2;
  }
  c.fillColor = d.swatches.itemByName("Black");
  d.metadataPreferences.documentTitle = "4b nested overflow";
  exp(d, "4b-nested-overflow");
});
run("4c", function () {
  var d = newDoc(200, 200);
  var s = "";
  var ranges = [[0x0100, 0x017F], [0x0391, 0x03C9], [0x0410, 0x044F], [0x1E00, 0x1E3F]];
  for (var r = 0; r < ranges.length; r++) for (var u = ranges[r][0]; u <= ranges[r][1]; u++) s += String.fromCharCode(u);
  text(d, [5,5,195,195], s, "Minion Pro\tRegular", 8);
  d.metadataPreferences.documentTitle = "4c minion many glyphs";
  exp(d, "4c-minion-many");
});
log.push("docs open after: " + app.documents.length);
log.join("\n");
