import Foundation

/// The rules of plan/05 §4. A wrong pair is worse than an unpaired RAW.
public func belongTogether(_ a: Asset, _ b: Asset) -> Bool {
    guard a.kind != b.kind, stem(a.fileName) == stem(b.fileName),
          let camera = a.cameraModel, camera == b.cameraModel,
          let first = a.captureDate, let second = b.captureDate else { return false }
    // Within one import, the same name in another folder is another photo.
    if a.batchID == b.batchID && a.folder != b.folder { return false }
    return abs(first.timeIntervalSince(second)) <= 2
}

/// Close enough to ask the user, never enough to decide.
func mightBelongTogether(_ a: Asset, _ b: Asset) -> Bool {
    guard a.kind != b.kind else { return false }
    if let first = a.cameraModel, let second = b.cameraModel, first != second { return false }
    if let first = a.captureDate, let second = b.captureDate { return abs(first.timeIntervalSince(second)) <= 2 }
    return stem(a.fileName) == stem(b.fileName)
}
