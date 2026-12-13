// Probe 3: one small document per case, all exported with the built-in [PDF/X-4:2008 (日本)] preset.
// Only documents created here are closed (without saving); no presets or preferences are changed.
var outPath = "/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures";
Folder(outPath).create();
var fx = "/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures";
var base = app.pdfExportPresets.itemByName("[PDF/X-4:2008 (日本)]");
var log = [];
var cur = null;
function newDoc() {
  var d = app.documents.add(false); cur = d;
  d.documentPreferences.pageWidth = "80mm"; d.documentPreferences.pageHeight = "80mm"; d.documentPreferences.facingPages = false;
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
run("3b", function () {
  var d = newDoc();
  var t = text(d, [5,5,30,75], "Inline graphic here: X and more text after it.", "Arial\tRegular", 9);
  var r = t.parentStory.insertionPoints[21].rectangles.add({geometricBounds: [0,0,3,3]});
  r.fillColor = d.swatches.itemByName("Black");
  r.transparencySettings.blendingSettings.opacity = 50;
  var r2 = t.parentStory.insertionPoints[10].rectangles.add({geometricBounds: [0,0,3,3]});
  r2.fillColor = d.swatches.itemByName("Black");
  d.metadataPreferences.documentTitle = "3b inline";
  exp(d, "3b-inline-graphic");
});
run("3c", function () {
  var d = newDoc();
  var c = d.pages[0].rectangles.add({geometricBounds: [2,2,78,78]});
  c.fillColor = d.swatches.itemByName("None");
  for (var i = 1; i <= 34; i++) {
    c = c.rectangles.add({geometricBounds: [2 + i, 2 + i, 78 - i, 78 - i]});
    c.fillColor = d.swatches.itemByName("None");
  }
  c.fillColor = d.swatches.itemByName("Black");
  d.metadataPreferences.documentTitle = "3c nested clip";
  exp(d, "3c-nested-clip");
});
run("3d", function () {
  var d = newDoc();
  var names = [], s = "";
  for (var i = 0; i < 200; i++) s += String.fromCharCode(65 + (i % 26));
  names.push(s);
  var sp = ""; for (var j = 0; j < 50; j++) sp += (j % 2 ? " " : "W");
  names.push(sp + sp);
  var jp = ""; for (var m = 0; m < 50; m++) jp += String.fromCharCode(0x3042 + m);
  names.push(jp);
  for (var k = 0; k < names.length; k++) {
    var c = d.colors.add({model: ColorModel.SPOT, space: ColorSpace.CMYK, colorValue: [10 * k, 50, 0, 0]});
    try { c.name = names[k]; } catch (e) { log.push("3d name " + k + " " + e); }
    log.push("3d name " + k + " len=" + c.name.length);
    d.pages[0].rectangles.add({geometricBounds: [5 + 10 * k, 5, 13 + 10 * k, 30], fillColor: c, strokeColor: d.swatches.itemByName("None")});
  }
  d.metadataPreferences.documentTitle = "3d spot names";
  exp(d, "3d-spot-names");
});
run("3e", function () {
  var d = newDoc();
  text(d, [5,5,40,75], "Greek αβγ Cyrillic жзи fi ffl ⅓ ő", "Minion Pro\tRegular", 9);
  d.metadataPreferences.documentTitle = "3e minion extended";
  exp(d, "3e-minion-extended");
});
run("3f", function () {
  var d = newDoc();
  d.transparencyPreferences.blendingSpace = BlendingSpace.RGB;
  var r = d.pages[0].rectangles.add({geometricBounds: [5,5,30,40], fillColor: d.swatches.itemByName("Black")});
  r.transparencySettings.blendingSettings.opacity = 50;
  r.transparencySettings.blendingSettings.blendMode = BlendMode.SCREEN;
  d.metadataPreferences.documentTitle = "3f rgb blend";
  exp(d, "3f-rgb-blend");
});
run("3g", function () {
  var d = newDoc();
  text(d, [5,5,15,75], "meta", "Arial\tRegular", 9);
  d.metadataPreferences.documentTitle = "";
  d.metadataPreferences.author = "Alpha, Beta; Gamma";
  d.metadataPreferences.keywords = ["k1, k2", "k3"];
  exp(d, "3g-meta-empty-title");
});
run("3h", function () {
  var d = newDoc();
  d.colors.add({name: "Mix Spot A", model: ColorModel.SPOT, space: ColorSpace.CMYK, colorValue: [0, 80, 80, 0]});
  d.colors.add({name: "Mix Spot B", model: ColorModel.SPOT, space: ColorSpace.CMYK, colorValue: [80, 0, 0, 0]});
  var m = d.mixedInks.add([d.inks.itemByName("Mix Spot A"), d.inks.itemByName("Mix Spot B"), d.inks.itemByName("Process Black")], [50, 30, 20]);
  d.pages[0].rectangles.add({geometricBounds: [5,5,30,40], fillColor: m, strokeColor: d.swatches.itemByName("None")});
  d.metadataPreferences.documentTitle = "3h mixed ink";
  exp(d, "3h-mixed-ink");
});
run("3i", function () {
  var d = newDoc();
  d.colors.add({name: "Probe Spot", model: ColorModel.SPOT, space: ColorSpace.CMYK, colorValue: [100, 0, 0, 0]});
  d.pages[0].rectangles.add({geometricBounds: [2,2,10,20], fillColor: d.swatches.itemByName("Probe Spot"), strokeColor: d.swatches.itemByName("None")});
  var fr = d.pages[0].rectangles.add({geometricBounds: [12,2,78,78]});
  fr.place(File(fx + "/probe1-mixed.pdf"));
  d.metadataPreferences.documentTitle = "3i placed conflicting spot";
  exp(d, "3i-placed-conflict");
});
log.push("docs open after: " + app.documents.length);
log.join("\n");
