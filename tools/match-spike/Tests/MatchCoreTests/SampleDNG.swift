import Foundation

/// A small RAW file with soft gray and color waves, because real photos stay out of the public repository.
/// `light` colors the scene, `asShot` is the light the camera took it for.
func sampleDNG(width: Int, height: Int, light: [Double] = [1, 1, 1], asShot: [Double] = [1, 1, 1]) -> Data {
    func bytes(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
    func rational(_ values: [Double]) -> [UInt8] { values.flatMap { bytes(Int($0 * 10_000), 4) + bytes(10_000, 4) } }
    func text(_ value: String) -> [UInt8] { Array(value.utf8) + [0] }
    func short(_ value: Int) -> [UInt8] { bytes(value, 2) }
    func long(_ value: Int) -> [UInt8] { bytes(value, 4) }
    // sRGB primaries, so the sensor's colors are nearly the final ones.
    let matrix = [3.2405, -1.5371, -0.4985, -0.9693, 1.8760, 0.0416, 0.0556, -0.2040, 1.0572]
    let neutral = [0.5, 1, 0.6]
    // Tag, type, bytes per value, value. In the order of the tags, as the format asks.
    let start = 8
    let tags: [(Int, Int, Int, [UInt8])] = [
        (254, 4, 4, long(0)), (256, 4, 4, long(width)), (257, 4, 4, long(height)), (258, 3, 2, short(16)),
        (259, 3, 2, short(1)), (262, 3, 2, short(32803)), (271, 2, 1, text("Sample")), (272, 2, 1, text("Sample")),
        (273, 4, 4, long(start)), (274, 3, 2, short(1)), (277, 3, 2, short(1)), (278, 4, 4, long(height)),
        (279, 4, 4, long(width * height * 2)), (284, 3, 2, short(1)), (33421, 3, 2, short(2) + short(2)),
        (33422, 1, 1, [0, 1, 1, 2]), (50706, 1, 1, [1, 4, 0, 0]), (50707, 1, 1, [1, 1, 0, 0]),
        (50708, 2, 1, text("Sample")), (50714, 3, 2, short(0)), (50717, 4, 4, long(65535)),
        (50721, 10, 8, rational(matrix)), (50728, 5, 8, rational(zip(neutral, asShot).map { $0 * $1 })), (50778, 3, 2, short(21)),
    ]
    var data = Data([0x49, 0x49, 42, 0]) + bytes(start + width * height * 2, 4)
    for y in 0..<height { for x in 0..<width {
        let u = Double(x), v = Double(y), channel = y % 2 + x % 2
        let wave = [sin(u / 90), sin(v / 70), cos((u + v) / 110)][channel]
        let block = (x / 40) % 5 == 0 && (y / 40) % 4 == 0 ? 0.5 : 1
        data += bytes(Int((0.18 + 0.1 * wave) * block * neutral[channel] * light[channel] * 65535), 2)
    } }
    var extra: [UInt8] = []
    let extraStart = data.count + 2 + tags.count * 12 + 4
    data += short(tags.count)
    for (tag, type, size, value) in tags {
        data += short(tag) + short(type) + long(value.count / size)
        if value.count <= 4 { data += value + [UInt8](repeating: 0, count: 4 - value.count) } else {
            data += long(extraStart + extra.count)
            extra += value + [UInt8](repeating: 0, count: value.count % 2)
        }
    }
    return data + long(0) + extra
}
