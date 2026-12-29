public struct SizePreset: Identifiable {
    public let ratio: String
    public let name: String
    public let width: Int
    public let height: Int

    public var id: String { "\(width)x\(height)" }
    public var label: String { "\(name) · \(width) × \(height)" }

    public static let likelyRefusal = "The Engine is likely to refuse this size at its current budget."

    /// The square describes an area budget, not a limit on the longer side.
    /// Use the selected version's own estimate. The model-level estimate is
    /// valid only for the primary version.
    public static func largestFitting(_ model: ModelCapability, precision: String? = nil) -> Self? {
        guard model.canGenerate, let version = model.conversion(precision: precision),
              let side = version.admissibleMaxSquare ??
                (model.precision.first == version.precision ? model.admissibleMaxSquare : nil),
              side > 0 else { return nil }
        // choices already enforces the grid, both axes and any advertised pixel cap.
        let area = Double(side) * Double(side)
        return choices(for: model)
            .filter { Double($0.width) * Double($0.height) <= area }
            .max { $0.width * $0.height < $1.width * $1.height }
    }

    public static func qualityNote(for model: ModelCapability, width: Int, height: Int) -> String? {
        guard model.model == "Tongyi-MAI/Z-Image-Turbo" else { return nil }
        switch (width, height) {
        case (2560, 1440): return "Detail can break down towards the right edge at this size."
        case (1440, 2560): return "Detail can break down towards the bottom edge at this size."
        default: return nil
        }
    }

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
        // to the nearest grid point. Halfway values round up (1080 to 1088 on a
        // 16-pixel grid). Omit presets outside the limits and show each resolution once.
        let standardGrid = ModelCapability.Dimension(min: 16, max: 4096, multipleOf: 16)
        let widthLimit = model?.width ?? standardGrid
        let heightLimit = model?.height ?? standardGrid
        let names = ["Small", "Medium", "Large", "Extra large", "QHD"]
        let square = [(512, 512), (768, 768), (1024, 1024), (1536, 1536)]
        let fourThree = [(640, 480), (1024, 768), (1280, 960), (1600, 1200)]
        let threeTwo = [(768, 512), (1152, 768), (1536, 1024), (1920, 1280)]
        let sixteenNine = [(640, 360), (1280, 720), (1536, 864), (1920, 1080), (2560, 1440)]
        let ratios = [
            ("1:1", square), ("4:3", fourThree), ("3:4", fourThree.map { ($0.1, $0.0) }),
            ("3:2", threeTwo), ("2:3", threeTwo.map { ($0.1, $0.0) }),
            ("16:9", sixteenNine), ("9:16", sixteenNine.map { ($0.1, $0.0) })
        ]
        var seen = Set<String>()
        return ratios.flatMap { ratio, dimensions in
            zip(names, dimensions).compactMap { name, size in
                guard let width = widthLimit.roundedPreset(size.0),
                      let height = heightLimit.roundedPreset(size.1),
                      model?.allowsSize(width: width, height: height) != false else { return nil }
                let preset = SizePreset(ratio: ratio, name: name, width: width, height: height)
                return seen.insert(preset.id).inserted ? preset : nil
            }
        }
    }
}

extension ModelCapability {
    /// Round each axis independently, preserving orientation near the area cap.
    /// A valid original always survives unchanged.
    public func fittedSize(width x: Int, height y: Int) -> (width: Int, height: Int)? {
        guard x > 0, y > 0, let w = width.nearest(to: x), let h = height.nearest(to: y) else { return nil }
        if allowsSize(width: w, height: h) { return (w, h) }
        guard let cap = maxImageArea else { return nil }
        // A tie rounded up on the new grid may just cross the pixel cap.
        // Keep one axis when a single grid step suffices.
        let candidates = [(w - width.multipleOf, h), (w, h - height.multipleOf)]
        if let pair = candidates.filter({ allowsSize(width: $0.0, height: $0.1) }).min(by: {
            abs(Double($0.0) - Double(x)) + abs(Double($0.1) - Double(y)) <
            abs(Double($1.0) - Double(x)) + abs(Double($1.1) - Double(y))
        }) { return pair }
        let scale = (Double(cap) / Double(w) / Double(h)).squareRoot()
        let scaledWidth = Int(Double(w) * scale) / width.multipleOf * width.multipleOf
        let scaledHeight = Int(Double(h) * scale) / height.multipleOf * height.multipleOf
        guard allowsSize(width: scaledWidth, height: scaledHeight) else { return nil }
        return (scaledWidth, scaledHeight)
    }
}

extension ModelCapability.Dimension {
    fileprivate func roundedPreset(_ value: Int) -> Int? {
        guard value >= min, value <= max, multipleOf > 0 else { return nil }
        let rounded = roundedToGrid(value)
        return contains(rounded) ? rounded : nil
    }

    public func nearest(to value: Int) -> Int? {
        let minimum = Swift.max(min, 1)
        guard multipleOf > 0, max >= minimum else { return nil }
        let lower = (minimum - 1) / multipleOf + 1
        let upper = max / multipleOf
        guard lower <= upper else { return nil }
        let bounded = Swift.min(Swift.max(value, lower * multipleOf), upper * multipleOf)
        return roundedToGrid(bounded)
    }

    private func roundedToGrid(_ value: Int) -> Int {
        let quotient = value / multipleOf
        let remainder = value % multipleOf
        return (quotient + (remainder >= multipleOf - remainder ? 1 : 0)) * multipleOf
    }
}
