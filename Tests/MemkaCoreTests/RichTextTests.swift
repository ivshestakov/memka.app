import Foundation
import Testing
@testable import MemkaCore

@Suite struct RichTextTests {
    typealias Run = RichText.Run
    typealias Line = RichText.Line

    @Test(arguments: [
        ("просто", [Line([Run("просто")])]),
        ("**да** и *нет*", [Line([Run("да", .bold), Run(" и "), Run("нет", .italic)])]),
        ("- ~~хлеб~~\n- молоко", [Line(bullet: true, [Run("хлеб", .strike)]), Line(bullet: true, [Run("молоко")])]),
        ("**a***b*", [Line([Run("a", .bold), Run("b", .italic)])]),
        ("**a*b***", [Line([Run("a", .bold), Run("b", [.bold, .italic])])]),
        ("5*3", [Line([Run("5*3")])]),              // маркер не закрыт — просто текст
        ("**начал", [Line([Run("**начал")])]),
        (#"2\*2\*2"#, [Line([Run("2*2*2")])]),
    ])
    func parse(_ markdown: String, _ lines: [Line]) {
        #expect(RichText(markdown: markdown).lines == lines)
        // Записанное нами читается обратно точно.
        #expect(RichText(markdown: RichText(lines: lines).markdown).lines == lines)
    }

    /// Любые соседние стили и служебные символы переживают запись и чтение.
    @Test func roundTrip() {
        let styles = (0..<8).map(RichText.Style.init(rawValue:))
        for a in styles { for b in styles where b != a { for c in styles where c != b {
            for text in ["x", "*", "~~", #"\"#, " - ", "**", "- "] {
                for bullet in [false, true] {
                    let rich = RichText(lines: [Line(bullet: bullet, [Run(text, a), Run("y" + text, b), Run(text + "z", c)]), Line([Run("конец")])])
                    #expect(RichText(markdown: rich.markdown) == rich, "\(rich.markdown)")
                }
            }
        } } }
    }

    @Test func plainIsNeverMarkup() {
        for s in ["- не пункт", "a * b * c", "~~", "**x**", #"\*"#, "", "строка\n- вторая"] {
            #expect(RichText(markdown: RichText(plain: s).markdown).plain == s)
            #expect(RichText(markdown: RichText(plain: s).markdown).lines.allSatisfy { !$0.bullet })
        }
    }

    @Test func trimmed() {
        #expect(RichText(markdown: "\n- \n  ").trimmed == nil)
        #expect(RichText(markdown: "\n- хлеб\n\nещё\n- ").trimmed?.markdown == "- хлеб\n\nещё")
    }

    @Test func oldReasonBecomesComment() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","personIds":[],"text":"a","rawText":"a","createdAt":0,"source":"typed","reason":"5*3*2"}"#
        let note = try JSONDecoder().decode(Note.self, from: Data(json.utf8))
        #expect(note.comment.map { RichText(markdown: $0).plain } == "5*3*2")
    }
}
