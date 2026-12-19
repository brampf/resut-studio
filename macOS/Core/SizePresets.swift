public struct SizePreset: Identifiable {
    public let ratio: String
    public let name: String
    public let width: Int
    public let height: Int

    public var id: String { "\(width)x\(height)" }
    public var label: String { "\(name) · \(width) × \(height)" }

    public static let likelyRefusal = "The Engine is likely to refuse this size at its current budget."

    public static func selectingRatio(_ ratio: String, from presets: [Self], width: Int?, height: Int?) -> Self? {
        let available = presets.filter { $0.ratio == ratio }
        if let current = presets.first(where: { $0.width == width && $0.height == height }),
           let sameStep = available.first(where: { $0.name == current.name }) {
            return sameStep
        }
        // Use the typed area even if the dimensions miss the model’s grid.
        // An empty or nonpositive dimension falls back to the smallest step.
        let area = Double(max(0, width ?? 0)) * Double(max(0, height ?? 0))
        return available.min {
            abs(Double($0.width) * Double($0.height) - area) < abs(Double($1.width) * Double($1.height) - area)
        }
    }

    public static func choices(for model: ModelCapability? = nil) -> [Self] {
        // Start from familiar resolutions, transpose them for portrait, and round each axis
        // to the nearest dimension the model accepts. Halfway values round up (1080 to 1088
        // on a 16-pixel grid). When limits collapse sizes, show each resolution once.
        let standardGrid = ModelCapability.Dimension(min: 16, max: 4096, multipleOf: 16)
        let widthLimit = model?.width ?? standardGrid
        let heightLimit = model?.height ?? standardGrid
        let names = ["Small", "Medium", "Large", "Extra large"]
        let square = [(512, 512), (768, 768), (1024, 1024), (1536, 1536)]
        let fourThree = [(640, 480), (1024, 768), (1280, 960), (1600, 1200)]
        let threeTwo = [(768, 512), (1152, 768), (1536, 1024), (1920, 1280)]
        let sixteenNine = [(640, 360), (1280, 720), (1536, 864), (1920, 1080)]
        let ratios = [
            ("1:1", square), ("4:3", fourThree), ("3:4", fourThree.map { ($0.1, $0.0) }),
            ("3:2", threeTwo), ("2:3", threeTwo.map { ($0.1, $0.0) }),
            ("16:9", sixteenNine), ("9:16", sixteenNine.map { ($0.1, $0.0) })
        ]
        var seen = Set<String>()
        return ratios.flatMap { ratio, dimensions in
            zip(names, dimensions).compactMap { name, size in
                guard let width = widthLimit.nearest(to: size.0),
                      let height = heightLimit.nearest(to: size.1) else { return nil }
                let preset = SizePreset(ratio: ratio, name: name, width: width, height: height)
                return seen.insert(preset.id).inserted ? preset : nil
            }
        }
    }
}

extension ModelCapability.Dimension {
    public func nearest(to value: Int) -> Int? {
        let minimum = Swift.max(min, 1)
        guard multipleOf > 0, max >= minimum else { return nil }
        let lower = (minimum - 1) / multipleOf + 1
        let upper = max / multipleOf
        guard lower <= upper else { return nil }
        let bounded = Swift.min(Swift.max(value, lower * multipleOf), upper * multipleOf)
        let quotient = bounded / multipleOf
        let remainder = bounded % multipleOf
        return (quotient + (remainder >= multipleOf - remainder ? 1 : 0)) * multipleOf
    }
}
