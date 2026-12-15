import Foundation

/// Incremental UTF-8 decoder for byte streams such as PTY output.
///
/// Reads from a pipe or PTY can end in the middle of a multi-byte character. Decoding each chunk on its own
/// (`String(bytes:encoding:)`) then fails and the whole chunk is lost. This decoder keeps the incomplete tail
/// (at most 3 bytes) and prepends it to the next chunk; genuinely invalid bytes become U+FFFD.
///
/// Not thread-safe: use it from one queue/actor only.
final class UTF8StreamDecoder {
    private var pending = [UInt8]()

    /// Appends `bytes` and returns all text that is complete so far (possibly empty).
    func decode(_ bytes: [UInt8]) -> String {
        pending.append(contentsOf: bytes)
        return drain(holdBackIncomplete: true)
    }

    /// Returns whatever is still buffered (an incomplete sequence is emitted as U+FFFD). Call at end of stream.
    func flush() -> String {
        drain(holdBackIncomplete: false)
    }

    private func drain(holdBackIncomplete: Bool) -> String {
        guard !pending.isEmpty else { return "" }
        let hold = holdBackIncomplete ? incompleteTailLength() : 0
        let usable = pending.count - hold
        let text = String(decoding: pending[0..<usable], as: UTF8.self)
        pending = Array(pending[usable...])
        return text
    }

    /// Number of trailing bytes that form the start of a multi-byte character whose remaining bytes have not
    /// arrived yet (0 if the buffer ends on a character boundary or in invalid data).
    private func incompleteTailLength() -> Int {
        var index = pending.count - 1
        var continuationBytes = 0
        while index >= 0 && continuationBytes < 3 {
            let byte = pending[index]
            if byte & 0xC0 == 0x80 { // continuation byte: keep looking for the lead byte
                index -= 1
                continuationBytes += 1
                continue
            }
            let needed: Int
            if byte & 0xE0 == 0xC0 { needed = 2 }
            else if byte & 0xF0 == 0xE0 { needed = 3 }
            else if byte & 0xF8 == 0xF0 { needed = 4 }
            else { return 0 } // ASCII or invalid lead byte
            let have = pending.count - index
            return have < needed ? have : 0
        }
        return 0
    }
}
