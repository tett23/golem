// Bisection: one small document per feature, each exported with the built-in [PDF/X-4:2008 (日本)] preset.
// Output goes to the scratch directory named in outPath; documents are closed without saving.
var outPath = "/Users/tett23/repositories/src/github.com/tett23/golem/.worktrees/proposal-pdf-x4-complete/docs/golem-pdf/research/indesign-x4-fixtures";
var cases = [
  ["a-optima", "Optima unhinted", "Optima\tRegular", false],
  ["b-wingdings", "Wing ABC", "Wingdings\tRegular", false],
  ["c-bitmap", "中文ABC", "GB18030Bitmap\tRegular", false],
  ["d-arial-pua", "Arial pua  end", "Arial\tRegular", false],
  ["e-vertical-vpal", "「あい」、ー", "小塚明朝 Pr6N\tR", true],
  ["f-arial-plain", "Arial plain", "Arial\tRegular", false]
];
var preset = app.pdfExportPresets.itemByName("[PDF/X-4:2008 (日本)]");
var log = [];
for (var i = 0; i < cases.length; i++) {
  var c = cases[i];
  var doc = app.documents.add(false);
  doc.documentPreferences.pageWidth = "60mm";
  doc.documentPreferences.pageHeight = "60mm";
  doc.documentPreferences.facingPages = false;
  doc.viewPreferences.horizontalMeasurementUnits = MeasurementUnits.MILLIMETERS;
  doc.viewPreferences.verticalMeasurementUnits = MeasurementUnits.MILLIMETERS;
  var t = doc.pages[0].textFrames.add({geometricBounds: [5, 5, 55, 55], contents: c[1]});
  t.texts[0].appliedFont = app.fonts.itemByName(c[2]);
  t.texts[0].pointSize = 8;
  if (c[3]) { t.parentStory.storyPreferences.storyOrientation = StoryHorizontalOrVertical.VERTICAL; t.texts[0].otfProportionalMetrics = true; }
  doc.metadataPreferences.documentTitle = c[0];
  try { doc.exportFile(ExportFormat.PDF_TYPE, File(outPath + "/" + c[0] + ".pdf"), false, preset); log.push(c[0] + " exported"); }
  catch (e) { log.push(c[0] + " ERROR " + e); }
  doc.close(SaveOptions.NO);
}
log.join("\n");
