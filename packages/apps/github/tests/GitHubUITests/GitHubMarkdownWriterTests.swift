import Foundation
import Testing
@testable import GitHubUI

/// What a GitHub body becomes for Nora.ui to draw.
struct GitHubMarkdownWriterTests {
    private func pieces(_ source: String, served: Bool = true) -> [GitHubMarkdownPiece] {
        GitHubMarkdownWriter { _ in served }.pieces(GitHubMarkdownDocument.parse(source))
    }

    private func text(_ source: String, served: Bool = true) -> String? {
        let pieces = pieces(source, served: served)
        guard pieces.count == 1, case let .text(text) = pieces[0] else { return nil }
        return text
    }

    @Test func ordinaryMarkdownStaysAsItIs() {
        for source in [
            "Some **bold**, *slanted* and ~~struck~~ text with `code`.\nA second line.",
            "# One\n\n### Three",
            "- one\n- two\n  - nested\n\n    more of it\n- three",
            "3. three\n4. four",
            "1. Run\n\n   ```sh\n   make\n\n   make test\n   ```\n\n   and wait\n2. Done",
            "- [x] done\n- neither",
            "- [x] done\n- [ ] to do",
            "> quoted\n>\n> - a list\n>\n> > deeper",
            "> [!WARNING]\n> Careful.",
            "```swift\nlet a = 1\n\n\tlet b = 2\n```",
            "[a page](https://example.com/a?b=c#d)",
            "![shot](<https://example.com/a.png>)",
            "| a | b |\n| --- | :-: |\n| 1 | 2 |",
        ] { #expect(text(source) == source) }
    }

    @Test func marksThatAreMeantAsTextStayText() {
        #expect(text(#"\- not a list"#) == #"\- not a list"#)
        #expect(text(#"1\. not a list"#) == #"1\. not a list"#)
        #expect(text("\\# not a heading") == "\\# not a heading")
        #expect(text(#"a snake_case name and 2 \* 3"#) == #"a snake\_case name and 2 \* 3"#)
        // Nora.ui reads `\[` and `$` as formulas.
        #expect(text(#"\[Bug\] costs $5 or $x"#) == #"&#91;Bug\] costs &#36;5 or &#36;x"#)
        #expect(text(#"\(a\) and `\[code\]`"#) == #"(a) and `\[code\]`"#)
        #expect(text("first\n<br>- second") == "first\n\n\\- second")
        #expect(text("R&amp;D and &amp;copy;") == "R&amp;D and &amp;copy;")
    }

    @Test func formulasAreKept() {
        #expect(text("Where $a_b + c$ holds") == "Where $a_b + c$ holds")
        #expect(text("$$\na_b\n$$") == "$$a_b$$")
        #expect(text("Quoted $`a_b`$, and `$x$` as code") == "Quoted $a_b$, and `$x$` as code")
        #expect(text("From $5 to $10, $HOME/$USER") == "From &#36;5 to &#36;10, &#36;HOME/&#36;USER")
        #expect(text("```math\na_b\n```") == "```math\na_b\n```")
    }

    @Test func linksLeadOnlyToPages() {
        #expect(text("[here](javascript:alert(1)) and [there](/docs)") == "here and there")
        #expect(text("[wiki](https://example.com/a_(b))") == "[wiki](https://example.com/a_%28b%29)")
    }

    @Test func htmlBecomesMarkdown() {
        #expect(text("<h2>Changes in <code>a_b</code></h2>\n<ul><li>one</li><li><b>two</b></li></ul>") == "## Changes in `a_b`\n\n- one\n- <b>two</b>")
        #expect(text("<p>a &lt;div&gt; &amp; $5</p>") == "a \\<div\\> &amp; &#36;5")
        #expect(text("- one\n\n  <p align=\"center\">two</p>") == "- one\n\n  two")
        #expect(text("H<sub>2</sub>O, press <kbd>Esc</kbd>") == "H<sub>2</sub>O, press <kbd>Esc</kbd>")
        #expect(text("<p>\n<strong>\nalone\n</strong>\n</p>") == "<b>alone</b>")
        #expect(text("<table><tr><td>a|b</td><td>x</td><td>one<br>two</td></tr><tr><td colspan=3>wide</td></tr></table>")
            == "| a\\|b | x | one<br>two |\n| --- | --- | --- |\n| wide |  |  |")
        #expect(text("<table><tr><td colspan=2>wide</td></tr><tr><td>a</td><td>b</td></tr></table>") == "| wide |  |\n| --- | --- |\n| a | b |")
    }

    @Test func aPictureIsAsLargeAsItsTagAsks() {
        #expect(text(#"<img width="1200" height="630" alt="a "b"" src="https://example.com/a.png?x=1&y=2" />"#.replacingOccurrences(of: "\"b\"", with: "&quot;b&quot;"))
            == #"<img src="https://example.com/a.png?x=1&amp;y=2" alt="a &quot;b&quot;" width="1200" height="630">"#)
        #expect(text(#"Look: <img src="https://example.com/a.png" width="50%"> there"#) == #"""
        Look: 

        <img src="https://example.com/a.png" alt="" width="50%">

         there
        """#.replacingOccurrences(of: "\n there", with: "\nthere"))
        #expect(text(#"<p align="center"><a href="https://example.com"><img src="https://example.com/a.png" height=20></a></p>"#)
            == #"[<img src="https://example.com/a.png" alt="" height="20">](<https://example.com>)"#)
    }

    @Test func linksWrittenAsHTMLAreLinks() {
        #expect(text(#"See <a href="https://example.com">the [docs]</a>, or <a name="x">not</a>."#) == #"See [the &#91;docs\]](https://example.com), or not."#)
        #expect(text(#"<sup><a href="https://example.com/?a=1&b=2">Open in [code]smith</a> · Tag <code>@a_b</code></sup>"#)
            == #"<sup>[Open in &#91;code\]smith](https://example.com/?a=1&b=2) · Tag `@a_b`</sup>"#)
        #expect(text(#"- <a href="https://example.com"><code>1a2b</code></a> **b** <a href="https://a.com">https://b.com</a>"#)
            == "- [`1a2b`](https://example.com) **b** [https://b.com](https://a.com)")
        #expect(text(#"<a href="javascript:alert(1)">x</a> and <a href="https://example.com">open"#) == "x and open")
        #expect(text("| a |\n| --- |\n| <a href=\"https://example.com\">b</a> |") == "| a |\n| --- |\n| [b](https://example.com) |")
    }

    /// What a bot leaves at the end of a pull request: a rule under a comment, a button and a line of links.
    @Test func aFooterKeepsItsRuleItsButtonAndItsLinks() {
        #expect(text("""
        Text

        <!-- footer -->
        ---
        <a href="https://example.com/go?a=1&b=2"><picture><source media="(prefers-color-scheme: dark)" srcset="https://example.com/d.svg"><img alt="Go" src="https://example.com/d.png" width="140" height="28"></picture></a>
        <sup><a href="https://example.com/open">Open</a> · more</sup>
        """) == """
        Text

        ___

        [<img src="https://example.com/d.png" alt="Go" width="140" height="28">](<https://example.com/go?a=1&b=2>)


        <sup>[Open](https://example.com/open) · more</sup>
        """)
    }

    @Test func picturesInLinksArePictures() {
        #expect(text("<a href=\"https://example.com\">\n  <picture>\n    <source srcset=\"https://example.com/b.svg\">\n    <img alt=\"Open\" src=\"https://example.com/a.svg\">\n  </picture>\n</a>")
            == "[![Open](<https://example.com/a.svg>)](<https://example.com>)")
        #expect(text("<div><a href=\"https://example.com\">\n  read\n  more\n</a></div>") == "[read more](https://example.com)")
    }

    @Test func commentsAreLeftOutToTheirEnd() {
        #expect(text("<!-- one -->\n<!-- two\n**hidden**\n-->\n\nShown") == "Shown")
    }

    @Test func tasksAreTasksInAQuoteToo() {
        #expect(text("> [!NOTE]\n> - [ ] <!-- {} --> Resume\n> - [x] Done") == "> [!NOTE]\n> - [ ] Resume\n> - [x] Done")
    }

    @Test func footnotesFollowTheTextThatRefersToThem() {
        #expect(pieces("Two[^a].\n\n<details><summary>More</summary>None</details>\n\nThree.\n\n[^a]: Not three.") == [
            .text("Two[^a].\n\n[^a]: Not three."), .disclosure(title: "More", pieces: [.text("None")], isExpanded: false), .text("Three."),
        ])
    }

    @Test func windowsLineEndsAreLineEnds() {
        #expect(pieces("<details>\r\n<summary>Commands</summary>\r\n<br />\r\n\r\nRun `a <b> c`:\r\n- one\r\n\r\n</details>\r\n\r\nAfter") == [
            .disclosure(title: "Commands", pieces: [.text("Run `a <b> c`:\n\n- one")], isExpanded: false), .text("After"),
        ])
    }

    @Test func whatIsFoldedStandsBetweenTheText() {
        #expect(pieces("Before\n\n<details><summary><b>Release</b> notes</summary>\n\n- one\n\n</details>\n\nAfter") == [
            .text("Before"),
            .disclosure(title: "<b>Release</b> notes", pieces: [.text("- one")], isExpanded: false),
            .text("After"),
        ])
        #expect(String(GitHubMarkdownDocument.title("<b>Release</b> &#91;notes\\]").characters) == "Release [notes]")
    }

    @Test func aListGoesOnAfterAPictureWithoutTurningIntoCode() {
        #expect(text("- one\n  - two\n\n    ![a](https://example.com/a.png)\n\n    after\n- three")
            == "- one\n  - two\n\n![a](<https://example.com/a.png>)\n\nafter\n- three")
    }

    @Test func aPictureThatCannotBeHadIsALink() {
        #expect(text("![a \\[shot\\]](https://example.com/a.png)", served: false) == "[a &#91;shot\\]](https://example.com/a.png)")
        #expect(text("![](https://example.com/a.png)", served: false)?.hasSuffix("](https://example.com/a.png)") == true)
        #expect(text("![gone](docs/a.png)", served: false) == "gone")
        #expect(text("[![build](https://example.com/a.svg)](https://example.com/builds)", served: false) == "[build](https://example.com/builds)")
    }

    @Test func listsOneAfterAnotherStayApart() {
        #expect(text("- a\n\n* b\n\n- c") == "- a\n\n* b\n\n- c")
        #expect(text("1. a\n\n1) b") == "1. a\n\n1) b")
    }
}
