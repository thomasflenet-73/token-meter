// Reads the text of every snapshot with Apple's text recognition (Vision), as
// people see it: writes <shot>-texts.json next to each PNG, one line of text
// per entry, and prints the lines cut by an ellipsis ("…"), which tell a
// sentence too long for its place.
// Usage: swift tools/read-shots.swift /tmp/TokenMeter-shots/fr_FR/*.png
// Exit 1 when a line is cut.
import AppKit
import Vision

var cut = 0
for path in CommandLine.arguments.dropFirst() where path.hasSuffix(".png") {
    guard let image = NSImage(contentsOfFile: path),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["fr-FR", "en-US"]
    request.usesLanguageCorrection = false
    try? VNImageRequestHandler(cgImage: cg).perform([request])
    // Lines read with confidence only: the tiny marks of charts read as noise.
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first }
        .filter { $0.confidence >= 0.5 }.map(\.string)
    let json = try! JSONSerialization.data(withJSONObject: lines, options: [.prettyPrinted])
    try? json.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-texts.json")))
    let name = URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent + "/" + (path as NSString).lastPathComponent
    for line in lines where (line.hasSuffix("…") || line.hasSuffix("...")) && line.count >= 6 {
        cut += 1
        print("CUT \(name): \(line)")
    }
}
print(cut == 0 ? "READ PASS no line cut" : "READ FAIL \(cut) lines cut")
exit(cut == 0 ? 0 : 1)
