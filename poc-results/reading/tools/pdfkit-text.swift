// pdfkit-text IN.pdf : what PDFKit gives without a screen, as JSON lines: the string of every page, the selections by line, and the bounds of every character
import PDFKit
let d = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
func j(_ o: Any) { FileHandle.standardOutput.write(try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])); print() ; fflush(stdout) }
for i in 0..<d.pageCount { autoreleasepool {
  let p = d.page(at: i)!; let s = p.string ?? ""
  let lines = (p.selection(for: p.bounds(for: .mediaBox))?.selectionsByLine() ?? []).map { $0.string ?? "" }
  let bounds = (0..<p.numberOfCharacters).map { k -> String in let b = p.characterBounds(at: k); return String(format: "%.3f,%.3f,%.3f,%.3f", b.minX, b.minY, b.width, b.height) }
  j(["page": i + 1, "string": s, "lines": lines, "bounds": bounds, "n": p.numberOfCharacters] as [String: Any])
} }
