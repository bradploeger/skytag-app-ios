import SwiftUI

/// One line of the manifesto's Markdown: the title, a section heading, a paragraph or a list item.
enum ManifestoBlock: Equatable {
    case title(String)
    case heading(String)
    case para(String)
    case item(mark: String, text: String)

    /// Reads the small set of Markdown the manifesto uses: #, ##, "- " bullets and "1. " numbered items.
    static func parse(_ md: String) -> [ManifestoBlock] {
        md.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { line -> ManifestoBlock in
                if line.hasPrefix("## ") { return .heading(String(line.dropFirst(3))) }
                if line.hasPrefix("# ") { return .title(String(line.dropFirst(2))) }
                if line.hasPrefix("- ") { return .item(mark: "•", text: String(line.dropFirst(2))) }
                if let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty,
                   line[line.index(after: dot)...].hasPrefix(" ") {
                    return .item(mark: String(line[...dot]), text: String(line[line.index(dot, offsetBy: 2)...]))
                }
                return .para(line)
            }
    }

    /// The bundled copy of MANIFESTO.md (Resources/manifesto.md).
    static func load() -> [ManifestoBlock] {
        guard let url = Bundle.main.url(forResource: "manifesto", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(text)
    }
}

/// Brad's manifesto, in full, as its own screen. The text lives in Resources/manifesto.md, a copy of
/// MANIFESTO.md at the top of the repository, so the app and the repository always say the same thing.
struct ManifestoView: View {
    @Environment(\.pfd) private var c
    let onClose: () -> Void
    private let blocks = ManifestoBlock.load()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .title(let t):
                        Text(t.uppercased()).font(pfdFont(18)).foregroundColor(c.target)
                    case .heading(let t):
                        Text(t.uppercased()).font(pfdFont(14)).foregroundColor(c.target).padding(.top, 10)
                    case .para(let t):
                        prose(t)
                    case .item(let mark, let t):
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(mark).font(pfdFont(13)).foregroundColor(c.value).frame(width: 22, alignment: .leading)
                            prose(t)
                        }
                    }
                }
                Softkey("CLOSE", action: onClose).padding(.top, 12)
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 32)
        }
        .background(SheetBackground())
        .tint(c.target)
    }

    /// Bold, italics and links inside one block. Links open in the browser.
    private func prose(_ md: String) -> some View {
        let text = (try? AttributedString(
            markdown: md, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(md)
        return Text(text).font(pfdFont(13, bold: false)).foregroundColor(c.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}
