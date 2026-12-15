import Foundation

/// A point of a G-code toolpath, in millimetres.
public struct GCodePoint: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double = 0, y: Double = 0, z: Double = 0) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// One straight piece of a toolpath. Arcs (G2/G3) are tessellated into several `.arc` segments.
public struct GCodeSegment: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        /// G0: positioning without cutting or extruding.
        case rapid
        /// G1: a feed move.
        case linear
        /// G2 / G3: part of a circular move.
        case arc
    }

    public var kind: Kind
    public var start: GCodePoint
    public var end: GCodePoint
    /// 0-based source line.
    public var line: Int
    /// Index into `GCodeToolpath.layers`.
    public var layer: Int
    /// True when the move extrudes (3D printing: positive `E` increase) or, without any `E` word, is a feed move.
    public var isCutting: Bool

    public init(kind: Kind, start: GCodePoint, end: GCodePoint, line: Int, layer: Int, isCutting: Bool) {
        self.kind = kind
        self.start = start
        self.end = end
        self.line = line
        self.layer = layer
        self.isCutting = isCutting
    }

    public var length: Double {
        let dx = end.x - start.x, dy = end.y - start.y, dz = end.z - start.z
        return (dx * dx + dy * dy + dz * dz).squareRoot()
    }
}

/// A group of segments at one Z height.
public struct GCodeLayer: Sendable, Equatable {
    public var z: Double
    public var segmentRange: Range<Int>

    public init(z: Double, segmentRange: Range<Int>) {
        self.z = z
        self.segmentRange = segmentRange
    }
}

/// The parsed motion of a G-code program.
public struct GCodeToolpath: Sendable, Equatable {
    public var segments: [GCodeSegment] = []
    public var layers: [GCodeLayer] = []
    public var minimum = GCodePoint()
    public var maximum = GCodePoint()
    /// Total length of cutting moves / rapid moves in mm.
    public var cuttingLength = 0.0
    public var rapidLength = 0.0
    /// True when the program switched to inches (G20).
    public var usesInches = false
    /// Words the parser did not understand (0-based line, text); only the first few are kept.
    public var warnings: [GCodeWarning] = []

    public init() {}
}

public struct GCodeWarning: Sendable, Equatable {
    public var line: Int
    public var message: String

    public init(line: Int, message: String) {
        self.line = line
        self.message = message
    }
}

/// Parses G-code (G0/G1/G2/G3, G20/G21, G90/G91, G92, comments) into a 2D/3D toolpath.
public enum GCodeParser {
    /// Maximum angle of one tessellated arc piece, in radians (5 degrees).
    static let arcStep = Double.pi / 36

    public static func parse(_ text: String) -> GCodeToolpath {
        var path = GCodeToolpath()
        var position = GCodePoint()
        var inches = false
        var relative = false
        var relativeExtrusion = false
        var motion = 0
        var lastE = 0.0
        var hasExtrusion = false
        var layerZ: Double?
        var layerStart = 0
        var seenFirst = false

        func closeLayer() {
            if let z = layerZ, path.segments.count > layerStart {
                path.layers.append(GCodeLayer(z: z, segmentRange: layerStart..<path.segments.count))
            }
        }

        func include(_ p: GCodePoint) {
            if !seenFirst {
                path.minimum = p
                path.maximum = p
                seenFirst = true
            } else {
                path.minimum = GCodePoint(x: min(path.minimum.x, p.x), y: min(path.minimum.y, p.y),
                                          z: min(path.minimum.z, p.z))
                path.maximum = GCodePoint(x: max(path.maximum.x, p.x), y: max(path.maximum.y, p.y),
                                          z: max(path.maximum.z, p.z))
            }
        }

        func add(_ kind: GCodeSegment.Kind, to end: GCodePoint, line: Int, cutting: Bool) {
            if let z = layerZ, abs(z - end.z) > 1e-6, cutting {
                closeLayer()
                layerStart = path.segments.count
                layerZ = end.z
            } else if layerZ == nil {
                layerZ = end.z
                layerStart = path.segments.count
            }
            let segment = GCodeSegment(kind: kind, start: position, end: end, line: line,
                                       layer: path.layers.count, isCutting: cutting)
            if cutting { path.cuttingLength += segment.length } else { path.rapidLength += segment.length }
            if path.segments.isEmpty { include(position) }
            include(end)
            path.segments.append(segment)
            position = end
        }

        let lines = text.components(separatedBy: "\n")
        for (index, rawLine) in lines.enumerated() {
            let words = tokenize(rawLine)
            var values: [Character: Double] = [:]
            var gCodes: [Double] = []
            var mCodes: [Double] = []
            for word in words {
                guard let letter = word.first, let number = Double(word.dropFirst()) else { continue }
                switch letter {
                case "G": gCodes.append(number)
                case "M": mCodes.append(number)
                case "N": break
                default: values[letter] = number
                }
            }
            for m in mCodes {
                if m == 82 { relativeExtrusion = false }
                if m == 83 { relativeExtrusion = true }
            }
            var homing = false
            for g in gCodes {
                switch g {
                case 0, 1, 2, 3: motion = Int(g)
                case 20: inches = true; path.usesInches = true
                case 21: inches = false
                case 90: relative = false; if !mCodes.contains(83) { relativeExtrusion = false }
                case 91: relative = true; relativeExtrusion = true
                case 28: homing = true
                case 92:
                    let scale = inches ? 25.4 : 1
                    if let x = values["X"] { position.x = x * scale }
                    if let y = values["Y"] { position.y = y * scale }
                    if let z = values["Z"] { position.z = z * scale }
                    if let e = values["E"] { lastE = e }
                    values = [:]
                case 4, 17, 18, 19, 40, 41, 42, 43, 49, 54, 55, 56, 57, 58, 59, 61, 64, 80, 93, 94, 95, 98, 99: break
                default:
                    if path.warnings.count < 20 {
                        path.warnings.append(GCodeWarning(line: index, message: "Unsupported G\(formatted(g))"))
                    }
                }
            }
            if homing {
                if path.segments.isEmpty { position = GCodePoint() }
                continue
            }
            let hasAxis = ["X", "Y", "Z"].contains { values[Character($0)] != nil }
            guard hasAxis, !gCodes.contains(where: { $0 == 92 }) else { continue }

            let scale = inches ? 25.4 : 1
            func target(_ key: Character, _ current: Double) -> Double {
                guard let v = values[key] else { return current }
                return relative ? current + v * scale : v * scale
            }
            let end = GCodePoint(x: target("X", position.x), y: target("Y", position.y), z: target("Z", position.z))

            var extruding = false
            if let e = values["E"] {
                hasExtrusion = true
                let delta = relativeExtrusion ? e : e - lastE
                extruding = delta > 0
                lastE = relativeExtrusion ? lastE + e : e
            }
            let cutting = hasExtrusion || values["E"] != nil ? extruding : motion != 0

            switch motion {
            case 0:
                add(.rapid, to: end, line: index, cutting: false)
            case 1:
                add(.linear, to: end, line: index, cutting: cutting)
            default:
                let points = arcPoints(from: position, to: end, clockwise: motion == 2,
                                       i: values["I"].map { $0 * scale }, j: values["J"].map { $0 * scale },
                                       r: values["R"].map { $0 * scale })
                for point in points { add(.arc, to: point, line: index, cutting: cutting) }
            }
        }
        closeLayer()
        return path
    }

    /// Splits a line into words ("G1", "X10.5"), dropping `;` and `(…)` comments and whitespace.
    static func tokenize(_ line: String) -> [String] {
        var words: [String] = []
        var current = ""
        var depth = 0
        func flush() {
            if !current.isEmpty { words.append(current.uppercased()); current = "" }
        }
        for char in line {
            if depth > 0 {
                if char == ")" { depth -= 1 }
                continue
            }
            if char == "(" { flush(); depth += 1; continue }
            if char == ";" { break }
            if char == "%" { continue }
            if char.isLetter {
                flush()
                current.append(char)
            } else if char == " " || char == "\t" || char == "\r" {
                continue
            } else {
                current.append(char)
            }
        }
        flush()
        return words
    }

    /// The points of an arc after `start` up to and including `end` (center from I/J offsets or the R radius).
    static func arcPoints(from start: GCodePoint, to end: GCodePoint, clockwise: Bool,
                          i: Double?, j: Double?, r: Double?) -> [GCodePoint] {
        var cx = 0.0, cy = 0.0
        if i != nil || j != nil {
            cx = start.x + (i ?? 0)
            cy = start.y + (j ?? 0)
        } else if let r {
            let dx = end.x - start.x, dy = end.y - start.y
            let chord = (dx * dx + dy * dy).squareRoot()
            guard chord > 1e-9, abs(r) >= chord / 2 else { return [end] }
            let h = (r * r - chord * chord / 4).squareRoot()
            // The center lies on the chord's bisector; R > 0 picks the minor arc.
            let sign: Double = (clockwise == (r > 0)) ? -1 : 1
            cx = start.x + dx / 2 + sign * h * (-dy / chord)
            cy = start.y + dy / 2 + sign * h * (dx / chord)
        } else {
            return [end]
        }
        let radius = ((start.x - cx) * (start.x - cx) + (start.y - cy) * (start.y - cy)).squareRoot()
        guard radius > 1e-9 else { return [end] }
        let a0 = atan2(start.y - cy, start.x - cx)
        var a1 = atan2(end.y - cy, end.x - cx)
        if clockwise {
            if a1 >= a0 - 1e-9 { a1 -= 2 * Double.pi }
        } else {
            if a1 <= a0 + 1e-9 { a1 += 2 * Double.pi }
        }
        let steps = max(2, Int((abs(a1 - a0) / arcStep).rounded(.up)))
        var points: [GCodePoint] = []
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let angle = a0 + (a1 - a0) * t
            points.append(step == steps ? end : GCodePoint(x: cx + radius * cos(angle),
                                                           y: cy + radius * sin(angle),
                                                           z: start.z + (end.z - start.z) * t))
        }
        return points
    }

    private static func formatted(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }
}
