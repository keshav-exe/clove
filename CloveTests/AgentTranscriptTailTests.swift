import Foundation
import Testing
@testable import Clove

struct AgentTranscriptTailTests {
    private static let prompt = #"{"type":"user","uuid":"p1","timestamp":"2026-12-31T10:00:00.000Z","cwd":"/Users/me/app","message":{"role":"user","content":"Fix the héro 🎉"}}"#

    private static func step(_ index: Int, padding: Int = 0) -> [String] {
        [
            #"{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","id":"t\#(index)","name":"Edit","input":{"file_path":"/Users/me/app/Café\#(index % 3).swift","old_string":"a","new_string":"b\nc"}}]}}"#,
            #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t\#(index)","content":"é🎉\#(String(repeating: "x", count: padding))"}]}}"#,
        ]
    }

    private func temporaryFile() throws -> URL {
        let file = URL.temporaryDirectory.appending(path: "tail-\(UUID().uuidString).jsonl")
        try Data().write(to: file)
        return file
    }

    private func append(_ data: Data, to file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    /// Reading as it's written, cut anywhere (mid-line, mid-emoji), says the
    /// same thing as reading it all at once.
    @Test func readingInPiecesMatchesReadingAtOnce() throws {
        let file = try temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let lines = [Self.prompt] + (0..<20).flatMap { Self.step($0) }
        let bytes = Data((lines.joined(separator: "\n") + "\n").utf8)

        var tail = AgentTranscriptTail(path: file.path, agent: .claude)
        var start = 0
        for size in sequence(first: 7, next: { $0 % 211 + 13 }) {
            guard start < bytes.count else { break }
            let end = min(bytes.count, start + size)
            try append(bytes[start..<end], to: file)
            _ = tail.read()
            start = end
        }
        let piecesRead = tail.read()
        let pieces = try #require(piecesRead)
        let whole = try #require(AgentTranscriptReader.claude(lines: lines.map { Substring($0) }, id: file.path, modified: pieces.updatedAt))
        #expect(pieces == whole)
        #expect(pieces.promptID == "p1")
        #expect(pieces.steps.count == AgentTranscriptReader.maxSteps)
    }

    /// The point of it: a new line costs that line, however long the transcript.
    @Test func onlyReadsWhatsNew() throws {
        let file = try temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let history = ([Self.prompt] + (0..<300).flatMap { Self.step($0, padding: 2000) }).joined(separator: "\n") + "\n"
        try append(Data(history.utf8), to: file)

        var tail = AgentTranscriptTail(path: file.path, agent: .claude)
        _ = tail.read()
        #expect(tail.bytesRead == AgentTranscriptTail.firstRead)

        let added = Data((Self.step(300).joined(separator: "\n") + "\n").utf8)
        try append(added, to: file)
        let sessionRead = tail.read()
        let session = try #require(sessionRead)
        #expect(tail.bytesRead == AgentTranscriptTail.firstRead + added.count)
        #expect(session.steps.last?.id == "t300")

        _ = tail.read()
        #expect(tail.bytesRead == AgentTranscriptTail.firstRead + added.count)
    }

    /// The task keeps its identity after its first message is far behind, so
    /// a long one isn't announced as starting again.
    @Test func aLongTaskKeepsItsPrompt() throws {
        let file = try temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        try append(Data((Self.prompt + "\n").utf8), to: file)
        var tail = AgentTranscriptTail(path: file.path, agent: .claude)
        let read1 = tail.read()
        #expect(read1?.promptID == "p1")
        for index in 0..<300 {
            try append(Data((Self.step(index, padding: 2000).joined(separator: "\n") + "\n").utf8), to: file)
            _ = tail.read()
        }
        let read2 = tail.read()
        #expect(read2?.promptID == "p1")
    }

    @Test func startsOverWhenTheFileIsRewritten() throws {
        let file = try temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        try append(Data(([Self.prompt] + Self.step(0) + Self.step(1)).joined(separator: "\n").utf8), to: file)
        var tail = AgentTranscriptTail(path: file.path, agent: .claude)
        let read3 = tail.read()
        #expect(read3?.steps.count == 2)
        try Data((Self.prompt + "\n").utf8).write(to: file)
        let sessionRead = tail.read()
        let session = try #require(sessionRead)
        #expect(session.steps.isEmpty)
    }

    @Test func aMissingFileHasNoSession() {
        var tail = AgentTranscriptTail(path: "/nonexistent/\(UUID().uuidString).jsonl", agent: .codex)
        let read4 = tail.read()
        #expect(read4 == nil)
    }
}
