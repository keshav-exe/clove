import Foundation

/// Follows transcripts as agents append to them. Each one is read from where
/// the last read stopped, so a new line costs that line, not another pass
/// over everything before it.
actor AgentTranscriptTails {
    private var tails: [String: AgentTranscriptTail] = [:]

    func read(_ jobs: [(path: String, agent: AgentSession.Agent)]) -> [(path: String, session: AgentSession?)] {
        jobs.map { path, agent in
            var tail = tails[path] ?? AgentTranscriptTail(path: path, agent: agent)
            let session = tail.read()
            tails[path] = tail
            return (path, session)
        }
    }

    /// Lets go of transcripts nobody is following any more.
    func keep(only paths: Set<String>) {
        tails = tails.filter { paths.contains($0.key) }
    }
}

/// One transcript, and how far into it Clove has read.
struct AgentTranscriptTail {
    /// How much of the end to read the first time. A turn's steps fit well inside this.
    static let firstRead = 384 * 1024
    private static let newline = UInt8(ascii: "\n")

    let path: String
    let agent: AgentSession.Agent
    private(set) var bytesRead = 0

    private var parser: AgentTranscriptReader.Parser
    private var file: UInt64?
    private var offset: UInt64 = 0
    /// The start of a line still being written.
    private var partial = Data()
    /// The first read usually starts in the middle of a line, which is skipped.
    private var skipsToNewline = false

    init(path: String, agent: AgentSession.Agent) {
        self.path = path
        self.agent = agent
        parser = AgentTranscriptReader.Parser(agent: agent, id: path)
    }

    /// The session as it stands, or nil when the file is gone or has no turn yet.
    mutating func read() -> AgentSession? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var info = stat()
        guard fstat(handle.fileDescriptor, &info) == 0 else { return nil }
        let size = UInt64(max(0, info.st_size))

        // Replaced, rewritten shorter, or far ahead after a long sleep: start over from the end.
        if file != info.st_ino || size < offset || size - offset > UInt64(Self.firstRead) {
            file = info.st_ino
            parser = AgentTranscriptReader.Parser(agent: agent, id: path)
            offset = size > UInt64(Self.firstRead) ? size - UInt64(Self.firstRead) : 0
            partial = Data()
            skipsToNewline = offset > 0
        }

        if size > offset {
            guard (try? handle.seek(toOffset: offset)) != nil,
                  let data = try? handle.read(upToCount: Int(size - offset)) else { return nil }
            offset += UInt64(data.count)
            bytesRead += data.count
            consume(data)
        }
        let modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)
        return parser.session(modified: modified)
    }

    private mutating func consume(_ data: Data) {
        var rest = data[...]
        if skipsToNewline {
            guard let end = rest.firstIndex(of: Self.newline) else { return }
            rest = rest[(end + 1)...]
            skipsToNewline = false
        }
        while let end = rest.firstIndex(of: Self.newline) {
            if partial.isEmpty {
                parser.add(rest[..<end])
            } else {
                partial.append(rest[..<end])
                parser.add(partial)
                partial = Data()
            }
            rest = rest[(end + 1)...]
        }
        partial.append(rest)
        // A last line without its newline still counts once it's whole.
        if partial.last == UInt8(ascii: "}"), parser.add(partial) { partial = Data() }
    }
}
