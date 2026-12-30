// ax IN.pdf : the accessibility tree of PDFKit (what VoiceOver is given by an application that shows the PDF with PDFKit),
// read in this process with no window shown and no VoiceOver; the roles, labels, values, frames and nesting
import AppKit
import PDFKit
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let d = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
let v = PDFView(frame: NSRect(x: 0, y: 0, width: 600, height: 800)); v.document = d; v.layoutDocumentView()
let win = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: true); win.contentView = v
RunLoop.main.run(until: Date(timeIntervalSinceNow: 3))
var n = 0
func walk(_ o: Any, _ k: Int) {
  n += 1
  let e = o as AnyObject; var l = String(repeating: "  ", count: k) + String(describing: type(of: o))
  if let a = o as? NSAccessibilityProtocol {
    l += " role=\(a.accessibilityRole()?.rawValue ?? "-") desc=\(a.accessibilityRoleDescription() ?? "-") label=\(a.accessibilityLabel() ?? "-") value=\(String(describing: a.accessibilityValue() ?? "-").debugDescription) frame=\(a.accessibilityFrame()) url=\(String(describing: a.accessibilityURL())) help=\(a.accessibilityHelp() ?? "-") title=\(a.accessibilityTitle() ?? "-")"
    print(l); for c in a.accessibilityChildren() ?? [] { walk(c, k + 1) }
  } else if let r = e.accessibilityAttributeValue?(.role) {
    print(l, "role=\(r ?? "-") value=\(String(describing: e.accessibilityAttributeValue?(.value) ?? "-").prefix(200))")
    for c in (e.accessibilityAttributeValue?(.children) as? [Any]) ?? [] { walk(c, k + 1) }
  } else { print(l, "no accessibility") }
}
walk(v, 0); print("elements", n)
