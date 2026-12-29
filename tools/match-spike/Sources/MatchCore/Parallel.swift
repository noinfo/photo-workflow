import Foundation

/// Splits `count` rows or blocks over all processor cores.
func inParallel(_ count: Int, _ work: @Sendable (Range<Int>) -> Void) {
    let parts = min(count, ProcessInfo.processInfo.activeProcessorCount * 2)
    DispatchQueue.concurrentPerform(iterations: parts) { part in
        work((count * part / parts)..<(count * (part + 1) / parts))
    }
}

/// Memory that several cores write to at once, each to its own part.
struct Shared<Element>: @unchecked Sendable {
    let start: UnsafeMutablePointer<Element>
}

/// Makes an array row by row on all cores. `fill` has to set every element of its row.
func parallelRows<Element: BitwiseCopyable>(
    _ height: Int, width: Int, _ fill: @Sendable (_ row: Int, _ out: UnsafeMutablePointer<Element>) -> Void
) -> [Element] {
    guard width > 0, height > 0 else { return [] }
    return Array(unsafeUninitializedCapacity: width * height) { buffer, count in
        let shared = Shared(start: buffer.baseAddress!)
        inParallel(height) { rows in for row in rows { fill(row, shared.start + row * width) } }
        count = width * height
    }
}
