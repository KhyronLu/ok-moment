import Foundation

/// Supports conventional 32³ / 33³ / 64³ .cube files with a unit input domain.
/// Unsupported / malformed LUTs safely fall back to recipe parameters.
final class CubeLUTCache {
    struct Cube {
        let dimension: Int
        let data: Data
    }

    private var cached: [String: Cube] = [:]
    private var unavailable: Set<String> = []
    private let lock = NSLock()

    func load(name: String) -> Cube? {
        lock.lock()
        defer { lock.unlock() }
        if let cube = cached[name] { return cube }
        if unavailable.contains(name) { return nil }
        let path = name as NSString
        let resource = path.deletingPathExtension
        let ext = path.pathExtension.isEmpty ? "cube" : path.pathExtension
        guard ext.lowercased() == "cube",
              let url = Bundle.main.url(forResource: resource, withExtension: ext),
              let contents = try? String(contentsOf: url, encoding: .utf8),
              let cube = Self.parse(contents) else {
            unavailable.insert(name)
            return nil
        }
        cached[name] = cube
        return cube
    }

    static func parse(_ contents: String) -> Cube? {
        var dimension = 0
        var values: [Float] = []
        for line in contents.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
                .split(whereSeparator: \.isWhitespace)
            guard let first = fields.first else { continue }
            switch first {
            case "TITLE": continue
            case "LUT_3D_SIZE":
                guard fields.count == 2, let size = Int(fields[1]), [32, 33, 64].contains(size),
                      dimension == 0 else { return nil }
                dimension = size
                values.reserveCapacity(size * size * size * 4)
            case "DOMAIN_MIN", "DOMAIN_MAX":
                let expected: Float = first == "DOMAIN_MIN" ? 0 : 1
                guard fields.count == 4,
                      fields.dropFirst().allSatisfy({ Float($0) == expected }) else { return nil }
            default:
                guard dimension > 0, fields.count == 3,
                      let red = Float(fields[0]), let green = Float(fields[1]),
                      let blue = Float(fields[2]), red.isFinite, green.isFinite, blue.isFinite,
                      values.count < dimension * dimension * dimension * 4 else { return nil }
                values.append(contentsOf: [red, green, blue, 1])
            }
        }
        guard dimension > 0, values.count == dimension * dimension * dimension * 4 else { return nil }
        return Cube(dimension: dimension, data: values.withUnsafeBytes { Data($0) })
    }
}
