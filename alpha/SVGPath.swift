import SwiftUI

/// Parses an SVG path `d` attribute string into a SwiftUI `Path`.
///
/// Supports the subset of the SVG path grammar actually used by the ported
/// anatomical muscle data: M/m, L/l, C/c, Q/q, A/a, Z/z (absolute and
/// relative), implicit command repetition (extra coordinate groups after a
/// command letter reuse that command), and elliptical arcs (converted to
/// cubic Béziers via the standard endpoint-to-center parameterization).
enum SVGPath {
    static func parse(_ d: String) -> Path {
        var path = Path()
        var tokens = Tokenizer(d)

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastCommand: Character?
        // Reflected control point for smooth curve continuation; unused by
        // this data set (no S/T commands appear) but kept for correctness.
        var lastControl: CGPoint?

        while let command = tokens.nextCommand(afterRepeatOf: lastCommand) {
            let isRelative = command.isLowercase
            func point() -> CGPoint {
                let x = tokens.nextNumber()
                let y = tokens.nextNumber()
                return isRelative
                    ? CGPoint(x: current.x + x, y: current.y + y)
                    : CGPoint(x: x, y: y)
            }

            switch command {
            case "M", "m":
                let p = point()
                path.move(to: p)
                current = p
                subpathStart = p
                lastControl = nil

            case "L", "l":
                let p = point()
                path.addLine(to: p)
                current = p
                lastControl = nil

            case "H", "h":
                let x = tokens.nextNumber()
                let p = CGPoint(x: isRelative ? current.x + x : x, y: current.y)
                path.addLine(to: p)
                current = p
                lastControl = nil

            case "V", "v":
                let y = tokens.nextNumber()
                let p = CGPoint(x: current.x, y: isRelative ? current.y + y : y)
                path.addLine(to: p)
                current = p
                lastControl = nil

            case "C", "c":
                let c1 = point()
                let c2 = point()
                let end = point()
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastControl = c2

            case "Q", "q":
                let c1 = point()
                let end = point()
                path.addQuadCurve(to: end, control: c1)
                current = end
                lastControl = c1

            case "A", "a":
                let rx = tokens.nextNumber()
                let ry = tokens.nextNumber()
                let rotation = tokens.nextNumber()
                let largeArc = tokens.nextFlag()
                let sweep = tokens.nextFlag()
                let end = point()
                addArc(to: &path, from: current, to: end, rx: rx, ry: ry,
                       rotationDegrees: rotation, largeArc: largeArc, sweep: sweep)
                current = end
                lastControl = nil

            case "Z", "z":
                path.closeSubpath()
                current = subpathStart
                lastControl = nil

            default:
                // Unsupported command in this dataset — stop rather than
                // silently mis-render a muscle shape.
                return path
            }
            lastCommand = command
        }
        _ = lastControl
        return path
    }

    // MARK: - Elliptical arc → cubic Bézier segments

    private static func addArc(
        to path: inout Path, from start: CGPoint, to end: CGPoint,
        rx: CGFloat, ry: CGFloat, rotationDegrees: CGFloat,
        largeArc: Bool, sweep: Bool
    ) {
        if start == end { return }
        var rx = abs(rx), ry = abs(ry)
        if rx == 0 || ry == 0 {
            path.addLine(to: end)
            return
        }
        let phi = rotationDegrees * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)

        // Step 1: compute (x1', y1') — start point in the ellipse's own
        // rotated coordinate frame, centered between start/end.
        let dx2 = (start.x - end.x) / 2
        let dy2 = (start.y - end.y) / 2
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        // Step 2: correct out-of-range radii.
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 {
            let scale = sqrt(lambda)
            rx *= scale
            ry *= scale
        }

        // Step 3: compute (cx', cy') — center in the ellipse's rotated frame.
        let sign: CGFloat = (largeArc != sweep) ? 1 : -1
        let rxSq = rx * rx, rySq = ry * ry
        let x1pSq = x1p * x1p, y1pSq = y1p * y1p
        let num = max(0, rxSq * rySq - rxSq * y1pSq - rySq * x1pSq)
        let den = rxSq * y1pSq + rySq * x1pSq
        let coef = den == 0 ? 0 : sign * sqrt(num / den)
        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * -(ry * x1p / rx)

        // Step 4: transform center back to the original coordinate space.
        let cx = cosPhi * cxp - sinPhi * cyp + (start.x + end.x) / 2
        let cy = sinPhi * cxp + cosPhi * cyp + (start.y + end.y) / 2

        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let len = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
            var a = acos(max(-1, min(1, dot / max(len, .leastNonzeroMagnitude))))
            if ux * vy - uy * vx < 0 { a = -a }
            return a
        }

        let theta1 = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
        var deltaTheta = angle((x1p - cxp) / rx, (y1p - cyp) / ry,
                               (-x1p - cxp) / rx, (-y1p - cyp) / ry)
        if !sweep && deltaTheta > 0 { deltaTheta -= 2 * .pi }
        if sweep && deltaTheta < 0 { deltaTheta += 2 * .pi }

        // Split into ≤90° segments and emit each as a cubic Bézier.
        let segmentCount = max(1, Int(ceil(abs(deltaTheta) / (.pi / 2))))
        let segmentAngle = deltaTheta / CGFloat(segmentCount)
        let k = 4.0 / 3.0 * tan(segmentAngle / 4)

        var theta = theta1
        for _ in 0..<segmentCount {
            let thetaNext = theta + segmentAngle
            let cosT = cos(theta), sinT = sin(theta)
            let cosTN = cos(thetaNext), sinTN = sin(thetaNext)

            func ellipsePoint(_ c: CGFloat, _ s: CGFloat) -> CGPoint {
                CGPoint(x: cx + rx * c * cosPhi - ry * s * sinPhi,
                        y: cy + rx * c * sinPhi + ry * s * cosPhi)
            }
            func ellipseDerivative(_ c: CGFloat, _ s: CGFloat) -> CGPoint {
                CGPoint(x: -rx * s * cosPhi - ry * c * sinPhi,
                        y: -rx * s * sinPhi + ry * c * cosPhi)
            }

            let p1 = ellipsePoint(cosT, sinT)
            let p2 = ellipsePoint(cosTN, sinTN)
            let d1 = ellipseDerivative(cosT, sinT)
            let d2 = ellipseDerivative(cosTN, sinTN)

            let c1 = CGPoint(x: p1.x + k * d1.x, y: p1.y + k * d1.y)
            let c2 = CGPoint(x: p2.x - k * d2.x, y: p2.y - k * d2.y)
            path.addCurve(to: p2, control1: c1, control2: c2)

            theta = thetaNext
        }
    }

    // MARK: - Tokenizer

    private struct Tokenizer {
        private let chars: [Character]
        private var index = 0

        init(_ s: String) { chars = Array(s) }

        private mutating func skipSeparators() {
            while index < chars.count, chars[index] == " " || chars[index] == ","
                  || chars[index] == "\n" || chars[index] == "\t" {
                index += 1
            }
        }

        private func isCommandLetter(_ c: Character) -> Bool {
            "MmLlHhVvCcSsQqTtAaZz".contains(c)
        }

        /// Returns the next command letter, or — if the next token is a
        /// number rather than a letter — repeats the given command (SVG's
        /// implicit-repetition shorthand). Returns nil at end of input.
        mutating func nextCommand(afterRepeatOf last: Character?) -> Character? {
            skipSeparators()
            guard index < chars.count else { return nil }
            if isCommandLetter(chars[index]) {
                let c = chars[index]
                index += 1
                return c
            }
            // Not a letter — implicit repeat. Z never repeats implicitly
            // (it takes no arguments), so this only applies to the rest.
            if let last, last != "Z", last != "z" {
                return last == "M" ? "L" : (last == "m" ? "l" : last)
            }
            return nil
        }

        mutating func nextNumber() -> CGFloat {
            skipSeparators()
            var s = ""
            var sawDot = false
            var sawDigit = false
            if index < chars.count, chars[index] == "-" || chars[index] == "+" {
                s.append(chars[index]); index += 1
            }
            while index < chars.count {
                let c = chars[index]
                if c.isNumber {
                    s.append(c); index += 1; sawDigit = true
                } else if c == "." && !sawDot {
                    s.append(c); index += 1; sawDot = true
                } else if (c == "e" || c == "E") && sawDigit {
                    s.append(c); index += 1
                    if index < chars.count, chars[index] == "-" || chars[index] == "+" {
                        s.append(chars[index]); index += 1
                    }
                } else {
                    break
                }
            }
            return CGFloat(Double(s) ?? 0)
        }

        /// Arc flags are single 0/1 digits, sometimes packed with no
        /// separator before the following number (e.g. "01-2.6-.68").
        mutating func nextFlag() -> Bool {
            skipSeparators()
            guard index < chars.count else { return false }
            let c = chars[index]
            index += 1
            return c == "1"
        }
    }
}
