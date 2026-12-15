import Foundation

/// A gap buffer of Unicode scalars: the classic text-editor storage structure.
///
/// The elements live in one array with an unused "gap" at the cursor. Inserting or deleting at the gap is
/// O(1); moving the gap costs O(distance), so edits that cluster around one place (typing) are cheap even in
/// documents with millions of characters. Offsets used by this type are *Unicode scalar* offsets.
struct GapBuffer: Sendable {
    private var storage: [Unicode.Scalar]
    private var gapStart: Int
    private var gapEnd: Int

    init(_ string: String = "") {
        storage = Array(string.unicodeScalars)
        gapStart = storage.count
        gapEnd = storage.count
    }

    /// Number of scalars stored (the gap is not counted).
    var count: Int { storage.count - (gapEnd - gapStart) }

    /// Returns the scalar at logical offset `index`. `index` must be in `0..<count`.
    subscript(index: Int) -> Unicode.Scalar {
        index < gapStart ? storage[index] : storage[index + (gapEnd - gapStart)]
    }

    /// The text in `range` (clamped to the valid area).
    func string(in range: Range<Int>) -> String {
        let lower = max(0, min(range.lowerBound, count))
        let upper = max(lower, min(range.upperBound, count))
        var view = String.UnicodeScalarView()
        view.reserveCapacity(upper - lower)
        for index in lower..<upper { view.append(self[index]) }
        return String(view)
    }

    /// Inserts `scalars` at logical offset `position` (clamped to `0...count`).
    mutating func insert(_ scalars: [Unicode.Scalar], at position: Int) {
        guard !scalars.isEmpty else { return }
        moveGap(to: max(0, min(position, count)))
        ensureGap(scalars.count)
        for scalar in scalars {
            storage[gapStart] = scalar
            gapStart += 1
        }
    }

    /// Removes and returns the scalars in `range` (clamped to the valid area).
    @discardableResult
    mutating func remove(_ range: Range<Int>) -> [Unicode.Scalar] {
        let lower = max(0, min(range.lowerBound, count))
        let upper = max(lower, min(range.upperBound, count))
        guard upper > lower else { return [] }
        let removed = (lower..<upper).map { self[$0] }
        moveGap(to: lower)
        gapEnd += upper - lower
        return removed
    }

    // MARK: - Gap management

    private mutating func moveGap(to position: Int) {
        if position == gapStart { return }
        let start = gapStart
        let end = gapEnd
        let gapSize = end - start
        let stride = MemoryLayout<Unicode.Scalar>.stride
        storage.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            if position < start {
                // Move storage[position..<start] to the end of the gap.
                let moved = start - position
                _ = memmove(base + (end - moved), base + position, moved * stride)
            } else {
                // Move storage[end..<end + moved] to the start of the gap.
                let moved = position - start
                _ = memmove(base + start, base + end, moved * stride)
            }
        }
        if position < gapStart {
            gapEnd -= gapStart - position
            gapStart = position
        } else {
            let moved = position - gapStart
            gapStart += moved
            gapEnd = gapStart + gapSize
        }
    }

    private mutating func ensureGap(_ needed: Int) {
        let gapSize = gapEnd - gapStart
        guard gapSize < needed else { return }
        let extra = max(needed - gapSize, max(64, storage.count / 2))
        storage.insert(contentsOf: repeatElement(Unicode.Scalar(UInt8(0)), count: extra), at: gapEnd)
        gapEnd += extra
    }
}
