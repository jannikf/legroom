import CoreGraphics

/// Rectangles whose areas match the values, kept as square as possible (squarified treemap).
public enum Treemap {
    /// `values` must be sorted, largest first.
    public static func layout(_ values: [Double], in bounds: CGRect) -> [CGRect] {
        let total = values.reduce(0, +)
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return values.map { _ in .zero } }
        let scale = bounds.width * bounds.height / total
        var result: [CGRect] = [], free = bounds, index = 0
        while index < values.count {
            let side = min(free.width, free.height)
            var row: [Double] = [], sum = 0.0, worst = Double.infinity
            while index + row.count < values.count {
                let next = values[index + row.count] * scale
                let newSum = sum + next, thickness = newSum / side
                let ratio = (row + [next]).map { max(thickness * thickness / max($0, .leastNonzeroMagnitude), $0 / (thickness * thickness)) }.max()!
                if ratio > worst { break }
                row.append(next)
                sum = newSum
                worst = ratio
            }
            let thickness = side > 0 ? sum / side : 0
            var offset = 0.0
            for area in row {
                let length = thickness > 0 ? area / thickness : 0
                result.append(free.width >= free.height
                    ? CGRect(x: free.minX, y: free.minY + offset, width: thickness, height: length)
                    : CGRect(x: free.minX + offset, y: free.minY, width: length, height: thickness))
                offset += length
            }
            free = free.width >= free.height
                ? CGRect(x: free.minX + thickness, y: free.minY, width: max(0, free.width - thickness), height: free.height)
                : CGRect(x: free.minX, y: free.minY + thickness, width: free.width, height: max(0, free.height - thickness))
            index += row.count
        }
        return result
    }
}
