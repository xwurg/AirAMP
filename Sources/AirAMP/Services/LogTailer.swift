import Foundation

enum LogReader {
    static func readTail(of url: URL, maxBytes: Int = 128_000) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return ""
        }
        defer { try? handle.close() }

        let fileSize = (try? handle.seekToEnd()) ?? 0
        if fileSize == 0 { return "" }

        let offset: UInt64 = fileSize > UInt64(maxBytes) ? fileSize - UInt64(maxBytes) : 0
        try? handle.seek(toOffset: offset)
        let data = handle.readDataToEndOfFile()
        var text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if offset > 0, let newlineIdx = text.firstIndex(of: "\n") {
            text = String(text[text.index(after: newlineIdx)...])
        }
        return text
    }

    static func clear(url: URL) {
        try? Data().write(to: url, options: .atomic)
    }
}
