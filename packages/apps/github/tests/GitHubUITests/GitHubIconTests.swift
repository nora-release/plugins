import Foundation
import GitHubCore
import NoraPluginKit
import Testing
@testable import GitHubUI

struct GitHubIconTests {
    private func value(_ source: String) throws -> GitHubValue { try JSONDecoder().decode(GitHubValue.self, from: Data(source.utf8)) }

    @Test func aStateIsReadFromTheListAndFromTheDetails() throws {
        #expect(try value(#"{"state":"open"}"#).status == .open)
        #expect(try value(#"{"state":"open","draft":true}"#).status == .draft)
        #expect(try value(#"{"state":"closed","merged":false,"draft":false}"#).status == .closed)
        #expect(try value(#"{"state":"closed","merged":true}"#).status == .merged)
        #expect(try value(#"{"state":"closed","pull_request":{"merged_at":"2026-01-01T00:00:00Z"}}"#).status == .merged)
    }

    @Test func toolbarIconsAreSmallStaticVectors() throws {
        for source in [#"{"state":"open"}"#, #"{"state":"closed","merged":true}"#, #"{"state":"open","draft":true}"#] {
            let svg = GitHubNativeIcon.svg(for: try value(source))
            #expect(svg.utf8.count < 16 * 1024 && svg.contains("currentColor") && svg.contains("<path"))
            #expect(throws: Never.self) { try NoraPluginIconAsset.validate(data: Data(svg.utf8), path: "icon.svg") }
        }
    }
}
