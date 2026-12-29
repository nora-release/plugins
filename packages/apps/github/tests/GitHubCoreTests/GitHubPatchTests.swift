import Testing
@testable import GitHubCore

struct GitHubPatchTests {
    @Test func aFilesHunksComeOutOfAWholeDiff() {
        let diff = """
        diff --git a/first.swift b/first.swift
        --- a/first.swift
        +++ b/first.swift
        @@ -1 +1 @@
        -old
        +new
        diff --git a/second.swift b/second.swift
        --- a/second.swift
        +++ b/second.swift
        @@ -1 +1 @@
        -before
        +after
        """
        #expect(GitHubPatch.file("second.swift", in: diff) == "@@ -1 +1 @@\n-before\n+after")
        #expect(GitHubPatch.file("unknown.swift", in: diff) == nil)
    }

    @Test func linesThatLookLikeHeadersStayInTheirHunk() {
        let diff = "diff --git a/notes.sql b/notes.sql\n--- a/notes.sql\n+++ b/notes.sql\n@@ -1,2 +1,2 @@\n--- old remark\n+++ new remark\n context\ndiff --git a/x b/x\n"
        #expect(GitHubPatch.file("notes.sql", in: diff) == "@@ -1,2 +1,2 @@\n--- old remark\n+++ new remark\n context")
    }

    @Test func renamedDeletedAndQuotedPathsAreFound() {
        let diff = """
        diff --git a/old name.txt b/new name.txt
        similarity index 90%
        rename from old name.txt
        rename to new name.txt
        --- a/old name.txt\t
        +++ b/new name.txt\t
        @@ -1 +1 @@
        -a
        +b
        diff --git a/gone.txt b/gone.txt
        deleted file mode 100644
        --- a/gone.txt
        +++ /dev/null
        @@ -1 +0,0 @@
        -gone
        diff --git "a/\\344\\275\\240.txt" "b/\\344\\275\\240.txt"
        --- "a/\\344\\275\\240.txt"
        +++ "b/\\344\\275\\240.txt"
        @@ -1 +1 @@
        -x
        +y
        """
        #expect(GitHubPatch.file("new name.txt", in: diff) == "@@ -1 +1 @@\n-a\n+b")
        #expect(GitHubPatch.file("gone.txt", in: diff) == "@@ -1 +0,0 @@\n-gone")
        #expect(GitHubPatch.file("你.txt", in: diff) == "@@ -1 +1 @@\n-x\n+y")
    }
}
