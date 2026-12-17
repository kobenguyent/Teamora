import CoreGraphics
import CoreImage
import Foundation
import TeamoraCore

/// Renders resolution-independent, multi-layer procedural designer virtual backgrounds
/// using CoreGraphics + Metal-backed CoreImage optical depth-of-field compositing.
enum VideoBackgroundSceneRenderer {

    private struct SeededRNG {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
        }

        mutating func nextUInt64() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        mutating func nextUnit() -> CGFloat {
            CGFloat(nextUInt64() & 0xFFFFFF) / CGFloat(0x1000000)
        }

        mutating func nextRange(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
            low + (high - low) * nextUnit()
        }
    }

    static func render(
        preset: VideoBackgroundPreset,
        width: Int,
        height: Int,
        ciContext: CIContext
    ) -> CGImage? {
        let w = CGFloat(width)
        let h = CGFloat(height)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let scale = w / 1280.0
        let cs = CGColorSpaceCreateDeviceRGB()

        func makeContext() -> CGContext? {
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }

        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
            CGColor(colorSpace: cs, components: [r, g, b, a])!
        }

        func drawLinear(
            _ ctx: CGContext,
            _ colors: [CGColor],
            locations: [CGFloat]? = nil,
            start: CGPoint,
            end: CGPoint
        ) {
            let grad: CGGradient?
            if let locations {
                grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locations)
            } else {
                grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)
            }
            guard let grad else { return }
            ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        func drawRadial(
            _ ctx: CGContext,
            center: CGPoint,
            radius: CGFloat,
            inner: CGColor,
            outer: CGColor,
            blend: CGBlendMode = .normal
        ) {
            guard radius > 0,
                  let grad = CGGradient(colorsSpace: cs, colors: [inner, outer] as CFArray, locations: [0, 1]) else { return }
            ctx.saveGState()
            ctx.setBlendMode(blend)
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: radius,
                options: [.drawsAfterEndLocation]
            )
            ctx.restoreGState()
        }

        func drawBokehGlow(
            _ ctx: CGContext,
            cx: CGFloat,
            cy: CGFloat,
            r: CGFloat,
            tint: CGColor,
            blend: CGBlendMode = .normal
        ) {
            drawRadial(
                ctx,
                center: CGPoint(x: w * cx, y: h * cy),
                radius: min(w, h) * r,
                inner: tint,
                outer: color(0, 0, 0, 0),
                blend: blend
            )
        }

        /// Creamy photographic DSLR bokeh disc (soft filled core + gentle warm-tinted edge falloff).
        func drawOpticalBokehDisc(
            _ ctx: CGContext,
            cx: CGFloat,
            cy: CGFloat,
            r: CGFloat,
            red: CGFloat,
            green: CGFloat,
            blue: CGFloat,
            opacity: CGFloat,
            blend: CGBlendMode = .plusLighter
        ) {
            let center = CGPoint(x: w * cx, y: h * cy)
            let radius = min(w, h) * r
            guard radius > 0.5 else { return }
            ctx.saveGState()
            ctx.setBlendMode(blend)
            let core = color(min(1, red * 1.05), min(1, green * 1.05), min(1, blue * 1.05), opacity * 0.85)
            let mid = color(red, green, blue, opacity * 0.78)
            let rim = color(min(1, red * 1.12), min(1, green * 1.12), min(1, blue * 1.12), opacity * 0.96)
            let edge = color(red, green, blue, 0)
            if let grad = CGGradient(
                colorsSpace: cs,
                colors: [core, mid, rim, edge] as CFArray,
                locations: [0.0, 0.70, 0.86, 1.0]
            ) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: center,
                    startRadius: 0,
                    endCenter: center,
                    endRadius: radius,
                    options: []
                )
            }
            ctx.restoreGState()
        }

        func drawStarfield(
            _ ctx: CGContext,
            seed: UInt64,
            count: Int,
            yMin: CGFloat = 0.0,
            yMax: CGFloat = 1.0,
            maxRadius: CGFloat = 2.0,
            glintCount: Int = 10
        ) {
            var rng = SeededRNG(seed: seed)
            ctx.saveGState()
            ctx.setBlendMode(.plusLighter)
            for i in 0..<count {
                let x = rng.nextUnit() * w
                let y = rng.nextRange(yMin, yMax) * h
                let rad = rng.nextRange(0.50, maxRadius) * scale
                let alpha = rng.nextRange(0.26, 0.94)
                let tintPick = rng.nextUnit()
                let starColor: CGColor
                if tintPick < 0.25 {
                    starColor = color(0.75, 0.88, 1.0, alpha)
                } else if tintPick < 0.45 {
                    starColor = color(1.0, 0.92, 0.78, alpha)
                } else {
                    starColor = color(0.96, 0.98, 1.0, alpha)
                }
                ctx.setFillColor(starColor)
                ctx.fillEllipse(in: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2))

                if i < glintCount {
                    let glowR = rad * 7.5
                    drawRadial(
                        ctx,
                        center: CGPoint(x: x, y: y),
                        radius: glowR,
                        inner: color(0.95, 0.97, 1.0, alpha * 0.50),
                        outer: color(0, 0, 0, 0),
                        blend: .plusLighter
                    )
                    let arm = rad * 8.0
                    ctx.setStrokeColor(color(1, 1, 1, alpha * 0.58))
                    ctx.setLineWidth(max(0.55, 0.85 * scale))
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: x - arm, y: y))
                    ctx.addLine(to: CGPoint(x: x + arm, y: y))
                    ctx.move(to: CGPoint(x: x, y: y - arm))
                    ctx.addLine(to: CGPoint(x: x, y: y + arm))
                    ctx.strokePath()
                }
            }
            ctx.restoreGState()
        }

        func drawGlowingTube(
            _ ctx: CGContext,
            from p1: CGPoint,
            to p2: CGPoint,
            coreWidth: CGFloat,
            r: CGFloat,
            g: CGFloat,
            b: CGFloat
        ) {
            ctx.saveGState()
            ctx.setLineCap(.round)
            ctx.setBlendMode(.plusLighter)

            let layers: [(mult: CGFloat, alpha: CGFloat, whiteMix: CGFloat)] = [
                (16.0, 0.09, 0.0),
                (9.0,  0.17, 0.0),
                (4.4,  0.34, 0.14),
                (2.0,  0.64, 0.45),
                (1.0,  0.96, 0.84)
            ]
            for layer in layers {
                let cr = r + (1 - r) * layer.whiteMix
                let cg = g + (1 - g) * layer.whiteMix
                let cb = b + (1 - b) * layer.whiteMix
                ctx.setStrokeColor(color(cr, cg, cb, layer.alpha))
                ctx.setLineWidth(coreWidth * layer.mult * scale)
                ctx.beginPath()
                ctx.move(to: p1)
                ctx.addLine(to: p2)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }

        /// Draws a smooth, sculptural filled silk wave ribbon between two parallel bezier edges.
        func drawSculptedRibbon(
            _ ctx: CGContext,
            topP0: CGPoint, topC1: CGPoint, topC2: CGPoint, topP3: CGPoint,
            botP0: CGPoint, botC1: CGPoint, botC2: CGPoint, botP3: CGPoint,
            gradientColors: [CGColor],
            locations: [CGFloat]? = nil,
            gradStart: CGPoint,
            gradEnd: CGPoint,
            edgeHighlight: CGColor? = nil,
            blend: CGBlendMode = .normal
        ) {
            let path = CGMutablePath()
            path.move(to: topP0)
            path.addCurve(to: topP3, control1: topC1, control2: topC2)
            path.addLine(to: botP3)
            path.addCurve(to: botP0, control1: botC2, control2: botC1)
            path.closeSubpath()

            ctx.saveGState()
            ctx.setBlendMode(blend)
            ctx.addPath(path)
            ctx.clip()
            drawLinear(ctx, gradientColors, locations: locations, start: gradStart, end: gradEnd)
            ctx.restoreGState()

            if let edgeHighlight {
                ctx.saveGState()
                ctx.setBlendMode(.plusLighter)
                ctx.setStrokeColor(edgeHighlight)
                ctx.setLineWidth(3.0 * scale)
                ctx.beginPath()
                ctx.move(to: topP0)
                ctx.addCurve(to: topP3, control1: topC1, control2: topC2)
                ctx.strokePath()
                ctx.restoreGState()
            }
        }

        func blur(_ image: CIImage, sigma: Double) -> CIImage {
            let scaledSigma = sigma * Double(scale)
            guard scaledSigma > 0.2 else { return image }
            return image
                .clampedToExtent()
                .applyingGaussianBlur(sigma: scaledSigma)
                .cropped(to: rect)
        }

        func renderLayer(draw: (CGContext) -> Void) -> CIImage? {
            guard let ctx = makeContext() else { return nil }
            draw(ctx)
            guard let cg = ctx.makeImage() else { return nil }
            return CIImage(cgImage: cg)
        }

        func finish(_ image: CIImage?, vignetteIntensity: Double = 0.28) -> CGImage? {
            guard let image else { return nil }
            if vignetteIntensity <= 0.01 {
                return ciContext.createCGImage(image, from: rect)
            }
            let vig = CIFilter(name: "CIVignette")
            vig?.setValue(image, forKey: kCIInputImageKey)
            vig?.setValue(vignetteIntensity, forKey: kCIInputIntensityKey)
            vig?.setValue(1.75, forKey: kCIInputRadiusKey)
            let out = (vig?.outputImage ?? image).cropped(to: rect)
            return ciContext.createCGImage(out, from: rect)
        }

        // MARK: - Scene Implementations

        switch preset {

        // =========================================================================
        // 1. WALNUT SLAT STUDIO — Architectural fluted oak slats & warm LED cove
        // =========================================================================
        case .walnutAcoustic:
            let base = renderLayer { ctx in
                // Recessed matte acoustic felt backing
                drawLinear(
                    ctx,
                    [color(0.075, 0.058, 0.048), color(0.045, 0.036, 0.032)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )

                // Vertical fluted walnut wood slats
                let slatCount = 38
                let pitch = w / CGFloat(slatCount)
                let slatW = pitch * 0.65
                var rng = SeededRNG(seed: 4201)
                for i in 0..<slatCount {
                    let x = CGFloat(i) * pitch + pitch * 0.175
                    let tone = rng.nextRange(-0.045, 0.045)
                    let slatRect = CGRect(x: x, y: 0, width: slatW, height: h)
                    ctx.saveGState()
                    ctx.clip(to: slatRect)
                    drawLinear(
                        ctx,
                        [
                            color(0.47 + tone, 0.30 + tone * 0.8, 0.19 + tone * 0.6),
                            color(0.35 + tone, 0.22 + tone * 0.8, 0.13 + tone * 0.6),
                            color(0.21 + tone, 0.13 + tone * 0.7, 0.08 + tone * 0.5)
                        ],
                        locations: [0.0, 0.60, 1.0],
                        start: CGPoint(x: x, y: h * 0.5),
                        end: CGPoint(x: x + slatW, y: h * 0.5)
                    )
                    ctx.setStrokeColor(color(0.64, 0.44, 0.28, 0.15))
                    ctx.setLineWidth(max(0.6, 1.0 * scale))
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: x + slatW * 0.16, y: 0))
                    ctx.addLine(to: CGPoint(x: x + slatW * 0.16, y: h))
                    ctx.strokePath()
                    ctx.restoreGState()
                }

                // Warm amber LED cove backlighting around central architectural panel
                let panelRect = CGRect(x: w * 0.22, y: h * 0.11, width: w * 0.56, height: h * 0.78)
                drawRadial(ctx, center: CGPoint(x: panelRect.minX, y: h * 0.52), radius: h * 0.52,
                           inner: color(1.0, 0.70, 0.30, 0.68), outer: color(1.0, 0.52, 0.16, 0.0), blend: .plusLighter)
                drawRadial(ctx, center: CGPoint(x: panelRect.maxX, y: h * 0.52), radius: h * 0.52,
                           inner: color(1.0, 0.70, 0.30, 0.68), outer: color(1.0, 0.52, 0.16, 0.0), blend: .plusLighter)
                drawRadial(ctx, center: CGPoint(x: w * 0.50, y: panelRect.maxY), radius: w * 0.36,
                           inner: color(1.0, 0.78, 0.42, 0.50), outer: color(1.0, 0.60, 0.22, 0.0), blend: .plusLighter)

                // Flanking linear brass architectural wall sconces (vertical warm light bars)
                for sx in [w * 0.105, w * 0.895] {
                    drawRadial(ctx, center: CGPoint(x: sx, y: h * 0.58), radius: h * 0.34,
                               inner: color(1.0, 0.76, 0.40, 0.45), outer: color(1.0, 0.62, 0.24, 0.0), blend: .plusLighter)
                    drawGlowingTube(
                        ctx,
                        from: CGPoint(x: sx, y: h * 0.38),
                        to: CGPoint(x: sx, y: h * 0.78),
                        coreWidth: 2.6,
                        r: 1.0, g: 0.78, b: 0.42
                    )
                }

                // Matte floating architectural studio panel in center
                let panelPath = CGPath(roundedRect: panelRect, cornerWidth: 16 * scale, cornerHeight: 16 * scale, transform: nil)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -8 * scale), blur: 34 * scale, color: color(0, 0, 0, 0.66))
                ctx.addPath(panelPath)
                ctx.setFillColor(color(0.13, 0.125, 0.125, 1.0))
                ctx.fillPath()
                ctx.restoreGState()

                ctx.saveGState()
                ctx.addPath(panelPath)
                ctx.clip()
                drawLinear(
                    ctx,
                    [color(0.21, 0.195, 0.185), color(0.135, 0.125, 0.125), color(0.095, 0.09, 0.09)],
                    start: CGPoint(x: w * 0.5, y: panelRect.maxY),
                    end: CGPoint(x: w * 0.5, y: panelRect.minY)
                )
                drawBokehGlow(ctx, cx: 0.50, cy: 0.60, r: 0.46, tint: color(0.95, 0.80, 0.62, 0.17), blend: .plusLighter)
                ctx.restoreGState()

                // Warm LED cove edge rim
                ctx.saveGState()
                ctx.setBlendMode(.plusLighter)
                ctx.addPath(panelPath)
                ctx.setStrokeColor(color(1.0, 0.78, 0.44, 0.62))
                ctx.setLineWidth(2.4 * scale)
                ctx.strokePath()
                ctx.restoreGState()
            }
            return finish(base.map { blur($0, sigma: 4.5) })

        // =========================================================================
        // 2. CREATOR NEON STUDIO — Moody studio with dual RGB light tubes & acoustic depth
        // =========================================================================
        case .podcastNeonStudio:
            let far = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.055, 0.06, 0.115), color(0.085, 0.075, 0.15), color(0.04, 0.045, 0.09)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )

                // Architectural acoustic ribs
                for i in 0..<32 {
                    let x = CGFloat(i) * (w / 32.0)
                    ctx.setFillColor(color(1, 1, 1, i % 2 == 0 ? 0.026 : 0.008))
                    ctx.fill(CGRect(x: x, y: 0, width: w / 64.0, height: h))
                }

                // Studio wall RGB wash lighting
                drawBokehGlow(ctx, cx: 0.13, cy: 0.56, r: 0.70, tint: color(0.04, 0.78, 0.98, 0.50), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.87, cy: 0.56, r: 0.70, tint: color(0.98, 0.18, 0.62, 0.48), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.50, cy: 0.18, r: 0.56, tint: color(0.42, 0.24, 0.96, 0.34), blend: .plusLighter)

                // Dark floating acoustic diffuser shelf across bottom
                drawLinear(
                    ctx,
                    [color(0.03, 0.03, 0.06, 0.88), color(0.03, 0.03, 0.06, 0.0)],
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: 0, y: h * 0.20)
                )
            }

            let tubes = renderLayer { ctx in
                // Dual parallel electric cyan PavoTube bars on left
                drawGlowingTube(
                    ctx,
                    from: CGPoint(x: w * 0.06, y: h * 0.18),
                    to: CGPoint(x: w * 0.21, y: h * 0.90),
                    coreWidth: 5.5,
                    r: 0.06, g: 0.88, b: 1.0
                )
                drawGlowingTube(
                    ctx,
                    from: CGPoint(x: w * 0.14, y: h * 0.14),
                    to: CGPoint(x: w * 0.25, y: h * 0.66),
                    coreWidth: 3.2,
                    r: 0.24, g: 0.58, b: 1.0
                )

                // Dual parallel hot magenta-coral PavoTube bars on right
                drawGlowingTube(
                    ctx,
                    from: CGPoint(x: w * 0.94, y: h * 0.18),
                    to: CGPoint(x: w * 0.79, y: h * 0.90),
                    coreWidth: 5.5,
                    r: 1.0, g: 0.18, b: 0.62
                )
                drawGlowingTube(
                    ctx,
                    from: CGPoint(x: w * 0.86, y: h * 0.14),
                    to: CGPoint(x: w * 0.75, y: h * 0.66),
                    coreWidth: 3.2,
                    r: 0.72, g: 0.28, b: 1.0
                )

                // Subtle low under-shelf purple LED strip
                drawGlowingTube(
                    ctx,
                    from: CGPoint(x: w * 0.28, y: h * 0.10),
                    to: CGPoint(x: w * 0.72, y: h * 0.10),
                    coreWidth: 2.2,
                    r: 0.54, g: 0.36, b: 1.0
                )

                // Soft ambient studio light reflections
                drawBokehGlow(ctx, cx: 0.22, cy: 0.34, r: 0.16, tint: color(0.10, 0.86, 1.0, 0.22), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.78, cy: 0.34, r: 0.16, tint: color(1.0, 0.24, 0.66, 0.22), blend: .plusLighter)
            }

            guard let far, let tubes else { return nil }
            let combined = blur(tubes, sigma: 2.6).composited(over: blur(far, sigma: 8.5))
            return finish(combined)

        // =========================================================================
        // 3. MARBLE & BRASS ATELIER — Warm travertine arches & brushed gold inlays
        // =========================================================================
        case .marbleGallery:
            let base = renderLayer { ctx in
                // Warm sand-ivory architectural travertine stone wall
                drawLinear(
                    ctx,
                    [color(0.91, 0.87, 0.80), color(0.84, 0.78, 0.70), color(0.74, 0.67, 0.58)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )

                // Delicate organic travertine / Carrara marble veins
                var rng = SeededRNG(seed: 7711)
                for _ in 0..<24 {
                    let yStart = rng.nextRange(0.02, 0.98) * h
                    let yEnd = yStart + rng.nextRange(-0.26, 0.26) * h
                    ctx.setStrokeColor(color(0.58, 0.50, 0.41, rng.nextRange(0.08, 0.20)))
                    ctx.setLineWidth(rng.nextRange(1.0, 3.6) * scale)
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: -w * 0.05, y: yStart))
                    ctx.addCurve(
                        to: CGPoint(x: w * 1.05, y: yEnd),
                        control1: CGPoint(x: w * 0.33, y: yStart + rng.nextRange(-0.18, 0.18) * h),
                        control2: CGPoint(x: w * 0.66, y: yEnd + rng.nextRange(-0.18, 0.18) * h)
                    )
                    ctx.strokePath()
                }

                // Sculpted architectural recessed gallery arches with warm shadows & champagne brass trim
                func drawArch(x: CGFloat, archW: CGFloat, archH: CGFloat, depth: CGFloat) {
                    let r = archW * 0.5
                    let path = CGMutablePath()
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: archH - r))
                    path.addArc(
                        center: CGPoint(x: x + r, y: archH - r),
                        radius: r,
                        startAngle: .pi,
                        endAngle: 0,
                        clockwise: true
                    )
                    path.addLine(to: CGPoint(x: x + archW, y: 0))
                    path.closeSubpath()

                    // Soft recessed interior shading (darker warm taupe on left, sunlit cream on right)
                    ctx.saveGState()
                    ctx.addPath(path)
                    ctx.clip()
                    drawLinear(
                        ctx,
                        [
                            color(0.60, 0.53, 0.45, depth),
                            color(0.76, 0.70, 0.62, depth * 0.62),
                            color(0.90, 0.86, 0.79, depth * 0.35)
                        ],
                        locations: [0.0, 0.45, 1.0],
                        start: CGPoint(x: x, y: archH * 0.85),
                        end: CGPoint(x: x + archW, y: archH * 0.18)
                    )
                    // Subtle warm overhead gallery downlight (tasteful, never clipped white)
                    drawRadial(
                        ctx,
                        center: CGPoint(x: x + r, y: archH * 0.82),
                        radius: archW * 0.72,
                        inner: color(1.0, 0.94, 0.80, 0.26),
                        outer: color(1.0, 0.92, 0.78, 0.0),
                        blend: .plusLighter
                    )
                    ctx.restoreGState()

                    // Brushed champagne-gold architectural inlay border
                    ctx.saveGState()
                    ctx.addPath(path)
                    ctx.setStrokeColor(color(0.72, 0.56, 0.28, 0.88))
                    ctx.setLineWidth(3.2 * scale)
                    ctx.strokePath()
                    ctx.restoreGState()

                    // Inner parallel thin brass accent line
                    let inset = 12 * scale
                    if archW > inset * 2.5 {
                        let ir = (archW - inset * 2) * 0.5
                        let innerPath = CGMutablePath()
                        innerPath.move(to: CGPoint(x: x + inset, y: 0))
                        innerPath.addLine(to: CGPoint(x: x + inset, y: archH - r))
                        innerPath.addArc(
                            center: CGPoint(x: x + r, y: archH - r),
                            radius: ir,
                            startAngle: .pi,
                            endAngle: 0,
                            clockwise: true
                        )
                        innerPath.addLine(to: CGPoint(x: x + archW - inset, y: 0))
                        ctx.saveGState()
                        ctx.addPath(innerPath)
                        ctx.setStrokeColor(color(0.82, 0.68, 0.38, 0.50))
                        ctx.setLineWidth(1.3 * scale)
                        ctx.strokePath()
                        ctx.restoreGState()
                    }
                }

                drawArch(x: -w * 0.03, archW: w * 0.26, archH: h * 0.82, depth: 0.74)
                drawArch(x: w * 0.27, archW: w * 0.46, archH: h * 0.91, depth: 0.62)
                drawArch(x: w * 0.77, archW: w * 0.26, archH: h * 0.82, depth: 0.74)

                // Warm sunlight shaft sweeping gently across upper-left
                ctx.saveGState()
                ctx.translateBy(x: w * 0.08, y: h)
                ctx.rotate(by: -0.36)
                ctx.clip(to: CGRect(x: 0, y: -h * 1.4, width: w * 0.44, height: h * 1.6))
                drawLinear(
                    ctx,
                    [color(1.0, 0.96, 0.84, 0.22), color(1.0, 0.95, 0.82, 0.0)],
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: w * 0.44, y: 0)
                )
                ctx.restoreGState()
            }
            return finish(base.map { blur($0, sigma: 3.4) }, vignetteIntensity: 0.20)

        // =========================================================================
        // 4. SKYLINE PENTHOUSE — Twilight floor-to-ceiling glass & city bokeh lights
        // =========================================================================
        case .manhattanPenthouse:
            let skyline = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [
                        color(0.04, 0.07, 0.18),
                        color(0.09, 0.13, 0.29),
                        color(0.26, 0.20, 0.38),
                        color(0.62, 0.35, 0.32),
                        color(0.22, 0.16, 0.26)
                    ],
                    locations: [0.0, 0.34, 0.60, 0.78, 1.0],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: 0, y: 0)
                )

                drawStarfield(ctx, seed: 8821, count: 44, yMin: 0.64, yMax: 0.98, maxRadius: 1.4, glintCount: 3)
                drawBokehGlow(ctx, cx: 0.50, cy: 0.28, r: 0.66, tint: color(1.0, 0.64, 0.36, 0.38), blend: .plusLighter)

                // Layered twilight skyscrapers with glowing window grids
                var rng = SeededRNG(seed: 3109)
                let towerCount = 26
                for i in 0..<towerCount {
                    let bw = rng.nextRange(0.032, 0.078) * w
                    let bx = (CGFloat(i) / CGFloat(towerCount)) * w - bw * 0.25 + rng.nextRange(-0.01, 0.01) * w
                    let distFactor = rng.nextUnit()
                    let bh = rng.nextRange(0.22, 0.68) * h
                    let shade = 0.05 + distFactor * 0.07

                    ctx.setFillColor(color(shade * 0.85, shade * 0.95, shade * 1.45, 0.95))
                    ctx.fill(CGRect(x: bx, y: 0, width: bw, height: bh))

                    if bh > h * 0.50 && rng.nextUnit() > 0.45 {
                        ctx.fill(CGRect(x: bx + bw * 0.46, y: bh, width: max(1.5, 2.2 * scale), height: h * 0.11))
                        drawRadial(
                            ctx,
                            center: CGPoint(x: bx + bw * 0.46, y: bh + h * 0.11),
                            radius: 10 * scale,
                            inner: color(1.0, 0.24, 0.24, 0.9),
                            outer: color(1.0, 0.2, 0.2, 0),
                            blend: .plusLighter
                        )
                    }

                    let cols = max(2, Int(bw / (10 * scale)))
                    let rows = max(4, Int(bh / (12 * scale)))
                    let padX = bw / CGFloat(cols + 1)
                    let padY = bh / CGFloat(rows + 1)
                    for rIdx in 1..<rows {
                        for cIdx in 1..<cols {
                            if rng.nextUnit() > 0.52 {
                                let wx = bx + CGFloat(cIdx) * padX
                                let wy = CGFloat(rIdx) * padY
                                let warm = rng.nextUnit() > 0.30
                                let wc = warm
                                    ? color(1.0, rng.nextRange(0.76, 0.92), rng.nextRange(0.42, 0.68), rng.nextRange(0.48, 0.94))
                                    : color(0.72, 0.88, 1.0, rng.nextRange(0.40, 0.82))
                                ctx.setFillColor(wc)
                                ctx.fill(CGRect(x: wx, y: wy, width: max(2.2 * scale, padX * 0.46), height: max(2.0 * scale, padY * 0.36)))
                            }
                        }
                    }
                }
            }

            let bokehLayer = renderLayer { ctx in
                var rng = SeededRNG(seed: 5512)
                for _ in 0..<46 {
                    let cx = rng.nextRange(0.03, 0.97)
                    let cy = rng.nextRange(0.05, 0.52)
                    let r = rng.nextRange(0.015, 0.052)
                    let pick = rng.nextUnit()
                    if pick < 0.58 {
                        drawOpticalBokehDisc(ctx, cx: cx, cy: cy, r: r, red: 1.0, green: 0.78, blue: 0.42, opacity: rng.nextRange(0.16, 0.38))
                    } else if pick < 0.84 {
                        drawOpticalBokehDisc(ctx, cx: cx, cy: cy, r: r, red: 0.58, green: 0.82, blue: 1.0, opacity: rng.nextRange(0.14, 0.32))
                    } else {
                        drawOpticalBokehDisc(ctx, cx: cx, cy: cy, r: r, red: 1.0, green: 0.48, blue: 0.54, opacity: rng.nextRange(0.14, 0.28))
                    }
                }
            }

            let glassFrame = renderLayer { ctx in
                // Subtle soft gradient glass sheen across upper-left window pane
                ctx.saveGState()
                ctx.setBlendMode(.plusLighter)
                drawLinear(
                    ctx,
                    [color(0.85, 0.92, 1.0, 0.075), color(0.85, 0.92, 1.0, 0.0)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w * 0.42, y: h * 0.25)
                )
                ctx.restoreGState()

                // Sleek dark architectural floor-to-ceiling window mullions
                let mullionW = 13 * scale
                ctx.setFillColor(color(0.035, 0.045, 0.075, 0.88))
                ctx.fill(CGRect(x: w * 0.24, y: 0, width: mullionW, height: h))
                ctx.fill(CGRect(x: w * 0.76 - mullionW, y: 0, width: mullionW, height: h))
                ctx.fill(CGRect(x: 0, y: h * 0.85, width: w, height: 10 * scale))
            }

            guard let skyline, let bokehLayer, let glassFrame else { return nil }
            let combined = blur(glassFrame, sigma: 2.0)
                .composited(over: blur(bokehLayer, sigma: 4.0)
                .composited(over: blur(skyline, sigma: 8.5)))
            return finish(combined)

        // =========================================================================
        // 5. TOKYO AFTER RAIN — Electric neon bokeh, cyan mist & midnight magenta
        // =========================================================================
        case .tokyoCyberNeon:
            let far = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.035, 0.025, 0.105), color(0.085, 0.04, 0.18), color(0.03, 0.055, 0.14)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )

                // Distant blurred neon street signage columns framing left & right
                let signs: [(x: CGFloat, y: CGFloat, sw: CGFloat, sh: CGFloat, r: CGFloat, g: CGFloat, b: CGFloat)] = [
                    (0.03, 0.40, 0.058, 0.46, 1.0, 0.14, 0.56),
                    (0.105, 0.52, 0.048, 0.36, 0.05, 0.90, 1.0),
                    (0.17, 0.30, 0.062, 0.26, 1.0, 0.64, 0.14),
                    (0.76, 0.34, 0.060, 0.30, 0.68, 0.24, 1.0),
                    (0.84, 0.46, 0.048, 0.42, 0.05, 0.92, 0.98),
                    (0.91, 0.28, 0.056, 0.48, 1.0, 0.16, 0.52)
                ]
                ctx.saveGState()
                ctx.setBlendMode(.plusLighter)
                for s in signs {
                    let signRect = CGRect(x: w * s.x, y: h * s.y, width: w * s.sw, height: h * s.sh)
                    let path = CGPath(roundedRect: signRect, cornerWidth: 10 * scale, cornerHeight: 10 * scale, transform: nil)
                    ctx.addPath(path)
                    ctx.setFillColor(color(s.r, s.g, s.b, 0.65))
                    ctx.fillPath()
                    drawRadial(
                        ctx,
                        center: CGPoint(x: signRect.midX, y: signRect.midY),
                        radius: max(signRect.width, signRect.height) * 1.15,
                        inner: color(s.r, s.g, s.b, 0.45),
                        outer: color(0, 0, 0, 0),
                        blend: .plusLighter
                    )
                }
                ctx.restoreGState()

                // Wet street neon reflection mist at bottom
                drawBokehGlow(ctx, cx: 0.20, cy: 0.08, r: 0.45, tint: color(0.05, 0.85, 1.0, 0.42), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.80, cy: 0.08, r: 0.46, tint: color(1.0, 0.16, 0.58, 0.44), blend: .plusLighter)
            }

            let foreground = renderLayer { ctx in
                // Creamy f/1.2 neon street bokeh discs (varied sizes, framing the speaker cleanly)
                var rng = SeededRNG(seed: 9044)
                let palette: [(CGFloat, CGFloat, CGFloat)] = [
                    (0.08, 0.92, 1.0),
                    (1.0, 0.18, 0.62),
                    (1.0, 0.72, 0.20),
                    (0.66, 0.36, 1.0),
                    (0.24, 1.0, 0.80)
                ]
                for _ in 0..<52 {
                    let cx = rng.nextRange(0.02, 0.98)
                    let cy = rng.nextRange(0.04, 0.94)
                    let centerDist = hypot(cx - 0.5, cy - 0.48)
                    let r = rng.nextRange(0.016, centerDist < 0.24 ? 0.042 : 0.088)
                    let col = palette[Int(rng.nextUInt64() % UInt64(palette.count))]
                    let opacity = rng.nextRange(0.14, centerDist < 0.24 ? 0.24 : 0.44)
                    drawOpticalBokehDisc(ctx, cx: cx, cy: cy, r: r, red: col.0, green: col.1, blue: col.2, opacity: opacity)
                }

                // Delicate diagonal raindrop glints
                ctx.saveGState()
                ctx.setBlendMode(.plusLighter)
                for _ in 0..<28 {
                    let x = rng.nextUnit() * w
                    let y = rng.nextUnit() * h
                    let len = rng.nextRange(20, 58) * scale
                    ctx.setStrokeColor(color(0.75, 0.94, 1.0, rng.nextRange(0.05, 0.15)))
                    ctx.setLineWidth(rng.nextRange(0.8, 1.5) * scale)
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: x, y: y))
                    ctx.addLine(to: CGPoint(x: x - len * 0.22, y: y - len))
                    ctx.strokePath()
                }
                ctx.restoreGState()
            }

            guard let far, let foreground else { return nil }
            let combined = blur(foreground, sigma: 4.5).composited(over: blur(far, sigma: 16.0))
            return finish(combined)

        // =========================================================================
        // 6. GOLDEN TERRACE — Sun-drenched amber sunset, warm haze & lens flare
        // =========================================================================
        case .parisGoldenHour:
            let far = renderLayer { ctx in
                // Rich late-afternoon lavender -> rose-coral -> apricot -> molten honey sky
                drawLinear(
                    ctx,
                    [
                        color(0.28, 0.22, 0.42),
                        color(0.66, 0.34, 0.40),
                        color(0.94, 0.54, 0.32),
                        color(0.99, 0.78, 0.44)
                    ],
                    locations: [0.0, 0.34, 0.68, 1.0],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w * 0.15, y: 0)
                )

                // Sunlit drifting warm sunset clouds
                drawBokehGlow(ctx, cx: 0.74, cy: 0.76, r: 0.48, tint: color(1.0, 0.62, 0.44, 0.44), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.48, cy: 0.60, r: 0.44, tint: color(1.0, 0.80, 0.54, 0.36), blend: .plusLighter)

                // Radiant low golden sun at upper-left
                drawBokehGlow(ctx, cx: 0.18, cy: 0.72, r: 0.58, tint: color(1.0, 0.88, 0.58, 0.74), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.18, cy: 0.72, r: 0.18, tint: color(1.0, 0.98, 0.86, 0.92), blend: .plusLighter)

                // Diagonal warm golden sunbeam shafts (properly clipped per ray!)
                ctx.saveGState()
                ctx.setBlendMode(.plusLighter)
                ctx.translateBy(x: w * 0.18, y: h * 0.72)
                for idx in 0..<5 {
                    ctx.saveGState()
                    ctx.rotate(by: -0.14 - CGFloat(idx) * 0.18)
                    let rayRect = CGRect(x: 0, y: -h * 0.032, width: w * 0.92, height: h * 0.064)
                    ctx.clip(to: rayRect)
                    drawLinear(
                        ctx,
                        [color(1.0, 0.94, 0.72, 0.24), color(1.0, 0.82, 0.48, 0.0)],
                        start: CGPoint(x: 0, y: 0),
                        end: CGPoint(x: w * 0.92, y: 0)
                    )
                    ctx.restoreGState()
                }
                ctx.restoreGState()

                // Soft silhouetted rooftop/terrace parapet along lower 16%
                drawLinear(
                    ctx,
                    [color(0.24, 0.14, 0.18, 0.78), color(0.32, 0.18, 0.22, 0.30), color(0.32, 0.18, 0.22, 0.0)],
                    locations: [0.0, 0.65, 1.0],
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: 0, y: h * 0.22)
                )
            }

            let flare = renderLayer { ctx in
                // Crisp cinematic horizontal anamorphic lens flare (strictly clipped to thin band!)
                ctx.saveGState()
                ctx.clip(to: CGRect(x: 0, y: h * 0.708, width: w, height: h * 0.024))
                ctx.setBlendMode(.plusLighter)
                drawLinear(
                    ctx,
                    [
                        color(1.0, 0.86, 0.54, 0.0),
                        color(1.0, 0.97, 0.82, 0.72),
                        color(1.0, 0.84, 0.52, 0.28),
                        color(1.0, 0.74, 0.44, 0.0)
                    ],
                    locations: [0.0, 0.18, 0.55, 1.0],
                    start: CGPoint(x: 0, y: h * 0.72),
                    end: CGPoint(x: w, y: h * 0.72)
                )
                ctx.restoreGState()

                // Creamy golden-hour lens flare & warm terrace bokeh orbs
                drawOpticalBokehDisc(ctx, cx: 0.42, cy: 0.58, r: 0.065, red: 1.0, green: 0.86, blue: 0.54, opacity: 0.34)
                drawOpticalBokehDisc(ctx, cx: 0.60, cy: 0.46, r: 0.095, red: 1.0, green: 0.72, blue: 0.44, opacity: 0.30)
                drawOpticalBokehDisc(ctx, cx: 0.79, cy: 0.34, r: 0.120, red: 1.0, green: 0.62, blue: 0.46, opacity: 0.32)
                drawOpticalBokehDisc(ctx, cx: 0.88, cy: 0.68, r: 0.058, red: 1.0, green: 0.88, blue: 0.62, opacity: 0.28)
                drawOpticalBokehDisc(ctx, cx: 0.70, cy: 0.20, r: 0.052, red: 1.0, green: 0.80, blue: 0.48, opacity: 0.26)
            }

            guard let far, let flare else { return nil }
            let combined = blur(flare, sigma: 4.0).composited(over: blur(far, sigma: 9.0))
            return finish(combined)

        // =========================================================================
        // 7. NORTHERN LIGHTS — Emerald & violet aurora curtains over alpine peaks
        // =========================================================================
        case .solarAurora:
            let skyAndAurora = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.02, 0.04, 0.09), color(0.03, 0.08, 0.15), color(0.04, 0.14, 0.18)],
                    locations: [0.0, 0.62, 1.0],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: 0, y: 0)
                )

                func drawAuroraCurtain(
                    yBase: CGFloat,
                    amplitude: CGFloat,
                    phase: CGFloat,
                    freq: CGFloat,
                    curtainHeight: CGFloat,
                    bottomRGB: (CGFloat, CGFloat, CGFloat),
                    topRGB: (CGFloat, CGFloat, CGFloat),
                    intensity: CGFloat
                ) {
                    let steps = 120
                    ctx.saveGState()
                    ctx.setBlendMode(.plusLighter)
                    for i in 0...steps {
                        let t = CGFloat(i) / CGFloat(steps)
                        let x = t * w
                        let wave = sin(t * .pi * freq + phase) * amplitude + cos(t * .pi * (freq * 1.7) - phase) * (amplitude * 0.42)
                        let y0 = (yBase + wave) * h
                        let rayH = curtainHeight * h * (0.72 + 0.28 * sin(t * .pi * 3.2 + phase))
                        let edgeFade = sin(t * .pi)
                        let shimmer = 0.55 + 0.45 * sin(CGFloat(i) * 0.65 + phase)
                        let alpha = intensity * edgeFade * shimmer
                        guard alpha > 0.004 else { continue }

                        let rayW = (w / CGFloat(steps)) * 2.4
                        let rayRect = CGRect(x: x - rayW * 0.5, y: y0, width: rayW, height: rayH)
                        ctx.saveGState()
                        ctx.clip(to: rayRect)
                        drawLinear(
                            ctx,
                            [
                                color(bottomRGB.0, bottomRGB.1, bottomRGB.2, 0.0),
                                color(bottomRGB.0, bottomRGB.1, bottomRGB.2, alpha),
                                color(topRGB.0, topRGB.1, topRGB.2, alpha * 0.55),
                                color(topRGB.0, topRGB.1, topRGB.2, 0.0)
                            ],
                            locations: [0.0, 0.16, 0.58, 1.0],
                            start: CGPoint(x: x, y: y0),
                            end: CGPoint(x: x, y: y0 + rayH)
                        )
                        ctx.restoreGState()
                    }
                    ctx.restoreGState()
                }

                drawAuroraCurtain(
                    yBase: 0.44, amplitude: 0.10, phase: 0.4, freq: 2.1, curtainHeight: 0.48,
                    bottomRGB: (0.08, 0.96, 0.64),
                    topRGB: (0.14, 0.62, 0.96),
                    intensity: 0.26
                )
                drawAuroraCurtain(
                    yBase: 0.56, amplitude: 0.09, phase: 2.3, freq: 1.8, curtainHeight: 0.42,
                    bottomRGB: (0.20, 0.88, 0.72),
                    topRGB: (0.68, 0.24, 0.96),
                    intensity: 0.22
                )
                drawAuroraCurtain(
                    yBase: 0.38, amplitude: 0.06, phase: 4.1, freq: 2.6, curtainHeight: 0.34,
                    bottomRGB: (0.10, 0.84, 0.92),
                    topRGB: (0.42, 0.32, 0.98),
                    intensity: 0.18
                )
            }

            let starsAndMountains = renderLayer { ctx in
                drawStarfield(ctx, seed: 1994, count: 145, yMin: 0.30, yMax: 0.99, maxRadius: 1.8, glintCount: 12)

                let farRidge = CGMutablePath()
                farRidge.move(to: CGPoint(x: 0, y: 0))
                farRidge.addLine(to: CGPoint(x: 0, y: h * 0.22))
                farRidge.addLine(to: CGPoint(x: w * 0.14, y: h * 0.34))
                farRidge.addLine(to: CGPoint(x: w * 0.26, y: h * 0.24))
                farRidge.addLine(to: CGPoint(x: w * 0.40, y: h * 0.31))
                farRidge.addLine(to: CGPoint(x: w * 0.55, y: h * 0.21))
                farRidge.addLine(to: CGPoint(x: w * 0.72, y: h * 0.36))
                farRidge.addLine(to: CGPoint(x: w * 0.86, y: h * 0.26))
                farRidge.addLine(to: CGPoint(x: w, y: h * 0.33))
                farRidge.addLine(to: CGPoint(x: w, y: 0))
                farRidge.closeSubpath()
                ctx.addPath(farRidge)
                ctx.setFillColor(color(0.03, 0.06, 0.11, 0.92))
                ctx.fillPath()

                let nearRidge = CGMutablePath()
                nearRidge.move(to: CGPoint(x: 0, y: 0))
                nearRidge.addLine(to: CGPoint(x: 0, y: h * 0.28))
                nearRidge.addLine(to: CGPoint(x: w * 0.18, y: h * 0.19))
                nearRidge.addLine(to: CGPoint(x: w * 0.34, y: h * 0.13))
                nearRidge.addLine(to: CGPoint(x: w * 0.66, y: h * 0.13))
                nearRidge.addLine(to: CGPoint(x: w * 0.84, y: h * 0.21))
                nearRidge.addLine(to: CGPoint(x: w, y: h * 0.29))
                nearRidge.addLine(to: CGPoint(x: w, y: 0))
                nearRidge.closeSubpath()
                ctx.addPath(nearRidge)
                ctx.setFillColor(color(0.015, 0.028, 0.055, 1.0))
                ctx.fillPath()

                drawBokehGlow(ctx, cx: 0.50, cy: 0.05, r: 0.42, tint: color(0.10, 0.85, 0.62, 0.22), blend: .plusLighter)
            }

            guard let skyAndAurora, let starsAndMountains else { return nil }
            let combined = blur(starsAndMountains, sigma: 1.4).composited(over: blur(skyAndAurora, sigma: 11.0))
            return finish(combined)

        // =========================================================================
        // 8. COSMIC NEBULA — Organic James Webb-inspired sapphire, coral & gold clouds
        // =========================================================================
        case .deepSpaceNebula:
            let nebula = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.018, 0.02, 0.058), color(0.045, 0.025, 0.098), color(0.015, 0.022, 0.068)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )

                // Organic multi-cluster cosmic cloud puffs following a sweeping galactic S-curve
                var rng = SeededRNG(seed: 4419)
                let cloudNodes: [(x: CGFloat, y: CGFloat, r: CGFloat, rgb: (CGFloat, CGFloat, CGFloat), a: CGFloat)] = [
                    (0.12, 0.24, 0.48, (0.08, 0.36, 0.96), 0.54),
                    (0.24, 0.38, 0.42, (0.10, 0.68, 0.94), 0.46),
                    (0.38, 0.44, 0.46, (0.50, 0.18, 0.92), 0.50),
                    (0.56, 0.54, 0.44, (0.86, 0.22, 0.58), 0.48),
                    (0.74, 0.68, 0.46, (1.00, 0.48, 0.30), 0.48),
                    (0.86, 0.78, 0.38, (1.00, 0.78, 0.42), 0.44),
                    (0.18, 0.78, 0.42, (0.14, 0.44, 0.90), 0.34),
                    (0.82, 0.22, 0.44, (0.34, 0.16, 0.78), 0.38)
                ]
                for node in cloudNodes {
                    drawBokehGlow(ctx, cx: node.x, cy: node.y, r: node.r,
                                  tint: color(node.rgb.0, node.rgb.1, node.rgb.2, node.a), blend: .plusLighter)
                    // Organic billowy sub-clouds around each core
                    for _ in 0..<6 {
                        let ox = node.x + rng.nextRange(-0.12, 0.12)
                        let oy = node.y + rng.nextRange(-0.12, 0.12)
                        let rr = node.r * rng.nextRange(0.28, 0.58)
                        drawBokehGlow(ctx, cx: ox, cy: oy, r: rr,
                                      tint: color(node.rgb.0, node.rgb.1, node.rgb.2, node.a * 0.45), blend: .plusLighter)
                    }
                }

                // Luminous hot ionization wisps (subtle bright gold & ice-cyan star nursery edges)
                drawBokehGlow(ctx, cx: 0.76, cy: 0.66, r: 0.22, tint: color(1.0, 0.90, 0.68, 0.48), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.22, cy: 0.34, r: 0.20, tint: color(0.62, 0.94, 1.0, 0.42), blend: .plusLighter)

                // Dark cosmic dust lane carving dramatic depth across the lower-center nebula
                drawBokehGlow(ctx, cx: 0.50, cy: 0.40, r: 0.34, tint: color(0.015, 0.012, 0.038, 0.65), blend: .normal)
                drawBokehGlow(ctx, cx: 0.62, cy: 0.46, r: 0.24, tint: color(0.02, 0.012, 0.045, 0.52), blend: .normal)
            }

            let stars = renderLayer { ctx in
                drawStarfield(ctx, seed: 2049, count: 270, yMin: 0.0, yMax: 1.0, maxRadius: 2.0, glintCount: 18)
            }

            guard let nebula, let stars else { return nil }
            let combined = blur(stars, sigma: 0.8).composited(over: blur(nebula, sigma: 22.0))
            return finish(combined)

        // =========================================================================
        // 9. TROPICAL SUNSET — Coral-tangerine twilight over shimmering calm water
        // =========================================================================
        case .sunsetLagoon:
            let horizonY = h * 0.36
            let far = renderLayer { ctx in
                ctx.saveGState()
                ctx.clip(to: CGRect(x: 0, y: horizonY, width: w, height: h - horizonY))
                drawLinear(
                    ctx,
                    [
                        color(0.15, 0.11, 0.34),
                        color(0.52, 0.19, 0.44),
                        color(0.92, 0.36, 0.38),
                        color(0.99, 0.64, 0.32),
                        color(1.0, 0.86, 0.54)
                    ],
                    locations: [0.0, 0.28, 0.56, 0.82, 1.0],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: 0, y: horizonY)
                )

                let sunCenter = CGPoint(x: w * 0.74, y: horizonY + h * 0.07)
                drawRadial(
                    ctx,
                    center: sunCenter,
                    radius: h * 0.46,
                    inner: color(1.0, 0.92, 0.66, 0.82),
                    outer: color(1.0, 0.52, 0.26, 0.0),
                    blend: .plusLighter
                )
                ctx.setFillColor(color(1.0, 0.96, 0.82, 0.95))
                let sunR = h * 0.092
                ctx.fillEllipse(in: CGRect(x: sunCenter.x - sunR, y: sunCenter.y - sunR, width: sunR * 2, height: sunR * 2))

                // Soft organic radial sunset clouds (no hard-edged ovals)
                drawBokehGlow(ctx, cx: 0.26, cy: 0.72, r: 0.34, tint: color(1.0, 0.52, 0.46, 0.30), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.56, cy: 0.78, r: 0.30, tint: color(1.0, 0.66, 0.48, 0.26), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.14, cy: 0.56, r: 0.26, tint: color(1.0, 0.74, 0.46, 0.28), blend: .plusLighter)
                ctx.restoreGState()

                // Calm ocean reflection below horizon
                ctx.saveGState()
                ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: horizonY))
                drawLinear(
                    ctx,
                    [
                        color(0.88, 0.46, 0.36),
                        color(0.42, 0.20, 0.36),
                        color(0.13, 0.11, 0.25)
                    ],
                    locations: [0.0, 0.42, 1.0],
                    start: CGPoint(x: 0, y: horizonY),
                    end: CGPoint(x: 0, y: 0)
                )

                var rng = SeededRNG(seed: 6012)
                ctx.setBlendMode(.plusLighter)
                for i in 0..<28 {
                    let t = CGFloat(i) / 28.0
                    let ry = horizonY * (1.0 - t * 0.94)
                    let spread = (0.08 + t * 0.22) * w
                    let rw = rng.nextRange(0.35, 1.0) * spread
                    let rx = w * 0.74 + rng.nextRange(-0.35, 0.35) * spread - rw * 0.5
                    let rh = max(1.5, (2.2 + t * 4.5) * scale)
                    ctx.setFillColor(color(1.0, 0.84 - t * 0.24, 0.48, (1.0 - t * 0.55) * 0.58))
                    ctx.fill(CGRect(x: rx, y: ry, width: rw, height: rh))
                }
                ctx.restoreGState()
            }

            let palms = renderLayer { ctx in
                func drawFrond(origin: CGPoint, tip: CGPoint, ctrl: CGPoint, leafCount: Int, leafLen: CGFloat) {
                    ctx.setStrokeColor(color(0.08, 0.05, 0.14, 0.82))
                    ctx.setLineWidth(5.5 * scale)
                    ctx.beginPath()
                    ctx.move(to: origin)
                    ctx.addQuadCurve(to: tip, control: ctrl)
                    ctx.strokePath()

                    for i in 2..<leafCount {
                        let t = CGFloat(i) / CGFloat(leafCount)
                        let mt = 1 - t
                        let px = mt * mt * origin.x + 2 * mt * t * ctrl.x + t * t * tip.x
                        let py = mt * mt * origin.y + 2 * mt * t * ctrl.y + t * t * tip.y
                        let len = leafLen * sin(t * .pi) * scale
                        ctx.setLineWidth(max(1.5, 3.2 * scale))
                        ctx.beginPath()
                        ctx.move(to: CGPoint(x: px, y: py))
                        ctx.addQuadCurve(
                            to: CGPoint(x: px + (tip.x > origin.x ? 1 : -1) * len * 0.45, y: py - len),
                            control: CGPoint(x: px + (tip.x > origin.x ? 1 : -1) * len * 0.38, y: py - len * 0.35)
                        )
                        ctx.strokePath()
                    }
                }

                drawFrond(origin: CGPoint(x: -w * 0.04, y: h * 0.88), tip: CGPoint(x: w * 0.24, y: h * 0.68), ctrl: CGPoint(x: w * 0.12, y: h * 0.90), leafCount: 16, leafLen: 95)
                drawFrond(origin: CGPoint(x: -w * 0.02, y: h * 1.02), tip: CGPoint(x: w * 0.28, y: h * 0.84), ctrl: CGPoint(x: w * 0.16, y: h * 1.02), leafCount: 15, leafLen: 82)
                drawFrond(origin: CGPoint(x: w * 1.04, y: h * 0.94), tip: CGPoint(x: w * 0.78, y: h * 0.74), ctrl: CGPoint(x: w * 0.88, y: h * 0.96), leafCount: 16, leafLen: 92)
            }

            guard let far, let palms else { return nil }
            let combined = blur(palms, sigma: 4.2).composited(over: blur(far, sigma: 7.0))
            return finish(combined)

        // =========================================================================
        // 10. KYOTO BLOSSOM — Dreamy pastel sakura petals & soft spring sunlight
        // =========================================================================
        case .sakuraBreeze:
            let far = renderLayer { ctx in
                // Balanced Japanese spring sky: soft cerulean-periwinkle -> blush sakura -> warm cream
                drawLinear(
                    ctx,
                    [
                        color(0.66, 0.79, 0.96),
                        color(0.88, 0.82, 0.92),
                        color(0.98, 0.78, 0.85),
                        color(0.99, 0.89, 0.86)
                    ],
                    locations: [0.0, 0.36, 0.74, 1.0],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w * 0.2, y: 0)
                )

                // Soft warm spring sunlight behind upper-left foliage
                drawBokehGlow(ctx, cx: 0.20, cy: 0.76, r: 0.48, tint: color(1.0, 0.95, 0.86, 0.42), blend: .plusLighter)

                // Lush out-of-focus cherry blossom canopies framing both upper corners
                var rng = SeededRNG(seed: 3829)
                let clusters: [(CGFloat, CGFloat, CGFloat)] = [
                    (0.06, 0.90, 0.16), (0.18, 0.95, 0.15), (0.04, 0.68, 0.13), (0.26, 0.84, 0.11),
                    (0.94, 0.88, 0.16), (0.82, 0.94, 0.15), (0.96, 0.64, 0.13), (0.74, 0.82, 0.11)
                ]
                for c in clusters {
                    for _ in 0..<18 {
                        let px = (c.0 + rng.nextRange(-c.2, c.2)) * w
                        let py = (c.1 + rng.nextRange(-c.2 * 0.8, c.2 * 0.8)) * h
                        let rad = rng.nextRange(20, 52) * scale
                        let pick = rng.nextUnit()
                        let blossomColor = pick < 0.35
                            ? color(0.98, 0.56, 0.72, rng.nextRange(0.36, 0.65))
                            : (pick < 0.75
                                ? color(1.0, 0.74, 0.84, rng.nextRange(0.42, 0.74))
                                : color(1.0, 0.92, 0.95, rng.nextRange(0.45, 0.78)))
                        ctx.setFillColor(blossomColor)
                        ctx.fillEllipse(in: CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2))
                    }
                }
            }

            let petals = renderLayer { ctx in
                // Graceful dark sakura boughs emerging from upper left & right
                ctx.setStrokeColor(color(0.34, 0.20, 0.24, 0.62))
                ctx.setLineCap(.round)
                ctx.setLineWidth(8.5 * scale)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: -w * 0.02, y: h * 0.82))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.30, y: h * 0.90), control: CGPoint(x: w * 0.14, y: h * 0.80))
                ctx.move(to: CGPoint(x: w * 1.02, y: h * 0.78))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.70, y: h * 0.92), control: CGPoint(x: w * 0.86, y: h * 0.78))
                ctx.strokePath()

                // Secondary twigs
                ctx.setLineWidth(4.5 * scale)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: w * 0.12, y: h * 0.84))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.22, y: h * 0.72), control: CGPoint(x: w * 0.19, y: h * 0.80))
                ctx.move(to: CGPoint(x: w * 0.86, y: h * 0.82))
                ctx.addQuadCurve(to: CGPoint(x: w * 0.77, y: h * 0.70), control: CGPoint(x: w * 0.80, y: h * 0.78))
                ctx.strokePath()

                // Larger graceful sculpted sakura petals drifting diagonally in the spring breeze
                var rng = SeededRNG(seed: 6188)
                for _ in 0..<44 {
                    let px = rng.nextRange(0.03, 0.97) * w
                    let py = rng.nextRange(0.06, 0.96) * h
                    let pw = rng.nextRange(15, 32) * scale
                    let ph = pw * rng.nextRange(0.56, 0.74)
                    let angle = rng.nextRange(0, .pi * 2)
                    ctx.saveGState()
                    ctx.translateBy(x: px, y: py)
                    ctx.rotate(by: angle)

                    let petalPath = CGMutablePath()
                    petalPath.move(to: CGPoint(x: -pw * 0.5, y: 0))
                    petalPath.addQuadCurve(to: CGPoint(x: pw * 0.5, y: ph * 0.16), control: CGPoint(x: 0, y: ph * 0.72))
                    petalPath.addLine(to: CGPoint(x: pw * 0.34, y: 0))
                    petalPath.addLine(to: CGPoint(x: pw * 0.5, y: -ph * 0.16))
                    petalPath.addQuadCurve(to: CGPoint(x: -pw * 0.5, y: 0), control: CGPoint(x: 0, y: -ph * 0.72))
                    petalPath.closeSubpath()

                    let tone = rng.nextUnit()
                    ctx.addPath(petalPath)
                    ctx.setFillColor(
                        tone > 0.50
                            ? color(1.0, 0.86, 0.92, rng.nextRange(0.65, 0.92))
                            : color(0.98, 0.62, 0.76, rng.nextRange(0.55, 0.86))
                    )
                    ctx.fillPath()
                    ctx.restoreGState()
                }

                // Soft creamy sunlit bokeh discs
                drawOpticalBokehDisc(ctx, cx: 0.16, cy: 0.58, r: 0.068, red: 1.0, green: 0.90, blue: 0.93, opacity: 0.30)
                drawOpticalBokehDisc(ctx, cx: 0.84, cy: 0.44, r: 0.080, red: 1.0, green: 0.84, blue: 0.88, opacity: 0.28)
                drawOpticalBokehDisc(ctx, cx: 0.26, cy: 0.22, r: 0.056, red: 1.0, green: 0.88, blue: 0.80, opacity: 0.28)
            }

            guard let far, let petals else { return nil }
            let combined = blur(petals, sigma: 2.2).composited(over: blur(far, sigma: 11.0))
            return finish(combined, vignetteIntensity: 0.16)

        // =========================================================================
        // 11. LIQUID PRISM — Glossy sculpted Apple-keynote silk glass waves
        // =========================================================================
        case .liquidIridescent:
            let base = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.03, 0.04, 0.12), color(0.07, 0.05, 0.18), color(0.025, 0.045, 0.11)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )
                drawBokehGlow(ctx, cx: 0.18, cy: 0.78, r: 0.66, tint: color(0.10, 0.46, 1.0, 0.52), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.84, cy: 0.70, r: 0.64, tint: color(0.96, 0.22, 0.62, 0.48), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.52, cy: 0.20, r: 0.58, tint: color(0.08, 0.84, 0.92, 0.38), blend: .plusLighter)
            }

            let silk = renderLayer { ctx in
                // Wide, sweeping 3D sculpted iridescent silk folds (macOS Sonoma/Sequoia style)
                drawSculptedRibbon(
                    ctx,
                    topP0: CGPoint(x: -w * 0.05, y: h * 0.44),
                    topC1: CGPoint(x: w * 0.26, y: h * 0.94),
                    topC2: CGPoint(x: w * 0.66, y: h * 0.26),
                    topP3: CGPoint(x: w * 1.05, y: h * 0.86),
                    botP0: CGPoint(x: -w * 0.05, y: h * 0.14),
                    botC1: CGPoint(x: w * 0.30, y: h * 0.54),
                    botC2: CGPoint(x: w * 0.68, y: -h * 0.04),
                    botP3: CGPoint(x: w * 1.05, y: h * 0.50),
                    gradientColors: [
                        color(0.10, 0.42, 1.0, 0.78),
                        color(0.18, 0.84, 1.0, 0.72),
                        color(0.54, 0.30, 0.98, 0.64)
                    ],
                    gradStart: CGPoint(x: 0, y: h * 0.7),
                    gradEnd: CGPoint(x: w, y: h * 0.2),
                    edgeHighlight: color(0.86, 0.97, 1.0, 0.78),
                    blend: .screen
                )

                drawSculptedRibbon(
                    ctx,
                    topP0: CGPoint(x: -w * 0.05, y: h * 0.84),
                    topC1: CGPoint(x: w * 0.34, y: h * 0.34),
                    topC2: CGPoint(x: w * 0.64, y: h * 1.02),
                    topP3: CGPoint(x: w * 1.05, y: h * 0.42),
                    botP0: CGPoint(x: -w * 0.05, y: h * 0.56),
                    botC1: CGPoint(x: w * 0.32, y: h * 0.06),
                    botC2: CGPoint(x: w * 0.66, y: h * 0.68),
                    botP3: CGPoint(x: w * 1.05, y: h * 0.10),
                    gradientColors: [
                        color(0.66, 0.16, 0.94, 0.74),
                        color(1.0, 0.26, 0.62, 0.78),
                        color(1.0, 0.64, 0.38, 0.68)
                    ],
                    gradStart: CGPoint(x: 0, y: h * 0.3),
                    gradEnd: CGPoint(x: w, y: h * 0.8),
                    edgeHighlight: color(1.0, 0.84, 0.92, 0.78),
                    blend: .screen
                )

                // Pearl-gold translucent accent curl along lower edge
                drawSculptedRibbon(
                    ctx,
                    topP0: CGPoint(x: w * 0.08, y: -h * 0.05),
                    topC1: CGPoint(x: w * 0.42, y: h * 0.42),
                    topC2: CGPoint(x: w * 0.72, y: h * 0.36),
                    topP3: CGPoint(x: w * 1.06, y: h * 0.76),
                    botP0: CGPoint(x: w * 0.26, y: -h * 0.12),
                    botC1: CGPoint(x: w * 0.56, y: h * 0.22),
                    botC2: CGPoint(x: w * 0.80, y: h * 0.18),
                    botP3: CGPoint(x: w * 1.08, y: h * 0.52),
                    gradientColors: [
                        color(0.12, 0.88, 0.94, 0.48),
                        color(0.98, 0.76, 0.56, 0.54),
                        color(1.0, 0.92, 0.82, 0.44)
                    ],
                    gradStart: CGPoint(x: w * 0.1, y: 0),
                    gradEnd: CGPoint(x: w, y: h * 0.7),
                    edgeHighlight: color(1.0, 0.95, 0.88, 0.62),
                    blend: .plusLighter
                )
            }

            guard let base, let silk else { return nil }
            let combined = blur(silk, sigma: 8.5).composited(over: blur(base, sigma: 18.0))
            return finish(combined)

        // =========================================================================
        // 12. FROSTED GLASS — Fluted architectural Liquid Glass & vibrant pastel caustics
        // =========================================================================
        case .frostedGlass:
            let pastelAura = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.84, 0.92, 1.0), color(0.92, 0.87, 0.98), color(0.98, 0.90, 0.92)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )
                // Saturated color pools glowing behind the fluted glass
                drawBokehGlow(ctx, cx: 0.14, cy: 0.74, r: 0.56, tint: color(0.16, 0.68, 1.0, 0.72), blend: .normal)
                drawBokehGlow(ctx, cx: 0.86, cy: 0.74, r: 0.56, tint: color(0.98, 0.42, 0.72, 0.66), blend: .normal)
                drawBokehGlow(ctx, cx: 0.48, cy: 0.24, r: 0.58, tint: color(0.24, 0.88, 0.78, 0.58), blend: .normal)
                drawBokehGlow(ctx, cx: 0.78, cy: 0.22, r: 0.48, tint: color(1.0, 0.74, 0.42, 0.60), blend: .normal)
                drawBokehGlow(ctx, cx: 0.28, cy: 0.30, r: 0.42, tint: color(0.58, 0.48, 0.98, 0.50), blend: .normal)
            }

            let flutedGlass = renderLayer { ctx in
                // Architectural vertical fluted glass ribs (reeding effect) across the entire canvas
                let ribCount = 26
                let ribW = w / CGFloat(ribCount)
                for i in 0..<ribCount {
                    let rx = CGFloat(i) * ribW
                    let ribRect = CGRect(x: rx, y: 0, width: ribW, height: h)
                    ctx.saveGState()
                    ctx.clip(to: ribRect)
                    drawLinear(
                        ctx,
                        [
                            color(1.0, 1.0, 1.0, 0.38),
                            color(0.94, 0.96, 1.0, 0.08),
                            color(0.76, 0.80, 0.90, 0.16),
                            color(1.0, 1.0, 1.0, 0.30)
                        ],
                        locations: [0.0, 0.34, 0.78, 1.0],
                        start: CGPoint(x: rx, y: h * 0.5),
                        end: CGPoint(x: rx + ribW, y: h * 0.5)
                    )
                    ctx.restoreGState()
                }

                // Sweeping curved glossy liquid-glass lens highlight arcs
                drawSculptedRibbon(
                    ctx,
                    topP0: CGPoint(x: -w * 0.06, y: h * 0.88),
                    topC1: CGPoint(x: w * 0.28, y: h * 0.58),
                    topC2: CGPoint(x: w * 0.70, y: h * 0.98),
                    topP3: CGPoint(x: w * 1.06, y: h * 0.64),
                    botP0: CGPoint(x: -w * 0.06, y: h * 0.56),
                    botC1: CGPoint(x: w * 0.30, y: h * 0.28),
                    botC2: CGPoint(x: w * 0.70, y: h * 0.68),
                    botP3: CGPoint(x: w * 1.06, y: h * 0.34),
                    gradientColors: [
                        color(1.0, 1.0, 1.0, 0.36),
                        color(1.0, 1.0, 1.0, 0.08),
                        color(1.0, 1.0, 1.0, 0.28)
                    ],
                    gradStart: CGPoint(x: 0, y: h),
                    gradEnd: CGPoint(x: w, y: 0),
                    edgeHighlight: color(1.0, 1.0, 1.0, 0.82),
                    blend: .screen
                )

                // Soft sunlit prism bokeh orbs
                drawOpticalBokehDisc(ctx, cx: 0.18, cy: 0.78, r: 0.095, red: 0.72, green: 0.95, blue: 1.0, opacity: 0.34)
                drawOpticalBokehDisc(ctx, cx: 0.82, cy: 0.70, r: 0.105, red: 1.0, green: 0.82, blue: 0.92, opacity: 0.34)
            }

            guard let pastelAura, let flutedGlass else { return nil }
            let combined = blur(flutedGlass, sigma: 2.2).composited(over: blur(pastelAura, sigma: 24.0))
            return finish(combined, vignetteIntensity: 0.14)

        // =========================================================================
        // 13. OBSIDIAN & GOLD — Sculpted brushed liquid gold silk on matte obsidian
        // =========================================================================
        case .obsidianGold:
            let base = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.045, 0.045, 0.055), color(0.085, 0.075, 0.068), color(0.035, 0.035, 0.042)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )
                drawBokehGlow(ctx, cx: 0.50, cy: 0.54, r: 0.62, tint: color(0.34, 0.24, 0.12, 0.32), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.14, cy: 0.74, r: 0.48, tint: color(0.86, 0.60, 0.20, 0.30), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.86, cy: 0.26, r: 0.48, tint: color(0.88, 0.62, 0.22, 0.30), blend: .plusLighter)
            }

            let goldSilk = renderLayer { ctx in
                // Wide, sculpted liquid-gold satin ribbons framing left & right
                drawSculptedRibbon(
                    ctx,
                    topP0: CGPoint(x: -w * 0.08, y: h * 0.28),
                    topC1: CGPoint(x: w * 0.14, y: h * 0.74),
                    topC2: CGPoint(x: w * 0.16, y: h * 0.92),
                    topP3: CGPoint(x: w * 0.46, y: h * 1.08),
                    botP0: CGPoint(x: -w * 0.08, y: h * 0.06),
                    botC1: CGPoint(x: w * 0.22, y: h * 0.46),
                    botC2: CGPoint(x: w * 0.24, y: h * 0.78),
                    botP3: CGPoint(x: w * 0.58, y: h * 1.08),
                    gradientColors: [
                        color(0.46, 0.28, 0.06, 0.75),
                        color(0.94, 0.72, 0.28, 0.90),
                        color(1.0, 0.95, 0.74, 0.92),
                        color(0.72, 0.48, 0.14, 0.72)
                    ],
                    locations: [0.0, 0.38, 0.62, 1.0],
                    gradStart: CGPoint(x: 0, y: h * 0.2),
                    gradEnd: CGPoint(x: w * 0.45, y: h),
                    edgeHighlight: color(1.0, 0.97, 0.82, 0.88),
                    blend: .screen
                )

                drawSculptedRibbon(
                    ctx,
                    topP0: CGPoint(x: w * 0.48, y: -h * 0.08),
                    topC1: CGPoint(x: w * 0.78, y: h * 0.18),
                    topC2: CGPoint(x: w * 0.74, y: h * 0.56),
                    topP3: CGPoint(x: w * 1.08, y: h * 0.92),
                    botP0: CGPoint(x: w * 0.64, y: -h * 0.10),
                    botC1: CGPoint(x: w * 0.90, y: h * 0.16),
                    botC2: CGPoint(x: w * 0.86, y: h * 0.44),
                    botP3: CGPoint(x: w * 1.08, y: h * 0.66),
                    gradientColors: [
                        color(0.50, 0.30, 0.08, 0.75),
                        color(0.95, 0.74, 0.30, 0.90),
                        color(1.0, 0.96, 0.76, 0.92),
                        color(0.70, 0.46, 0.12, 0.72)
                    ],
                    locations: [0.0, 0.36, 0.64, 1.0],
                    gradStart: CGPoint(x: w * 0.55, y: 0),
                    gradEnd: CGPoint(x: w, y: h * 0.85),
                    edgeHighlight: color(1.0, 0.97, 0.82, 0.88),
                    blend: .screen
                )

                // Soft golden shimmer dust particles (creamy, not hollow)
                var rng = SeededRNG(seed: 7907)
                for _ in 0..<32 {
                    let cx = rng.nextRange(0.04, 0.96)
                    let cy = rng.nextRange(0.06, 0.94)
                    let r = rng.nextRange(0.008, 0.032)
                    drawOpticalBokehDisc(ctx, cx: cx, cy: cy, r: r, red: 1.0, green: 0.82, blue: 0.40, opacity: rng.nextRange(0.14, 0.36))
                }
            }

            guard let base, let goldSilk else { return nil }
            let combined = blur(goldSilk, sigma: 5.5).composited(over: blur(base, sigma: 14.0))
            return finish(combined)

        // =========================================================================
        // 14. RETRO SYNTHWAVE — Glowing sunset orb, laser horizon & neon grid
        // =========================================================================
        case .retroSynthwave:
            let horizonY = h * 0.35
            let sky = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [
                        color(0.05, 0.02, 0.15),
                        color(0.16, 0.04, 0.30),
                        color(0.46, 0.08, 0.42),
                        color(0.84, 0.18, 0.48)
                    ],
                    locations: [0.0, 0.38, 0.74, 1.0],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: 0, y: horizonY)
                )

                ctx.setFillColor(color(0.04, 0.02, 0.11, 1.0))
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: horizonY))

                let sunCenter = CGPoint(x: w * 0.50, y: horizonY + h * 0.24)
                drawRadial(
                    ctx,
                    center: sunCenter,
                    radius: h * 0.52,
                    inner: color(1.0, 0.34, 0.58, 0.62),
                    outer: color(0.68, 0.10, 0.55, 0.0),
                    blend: .plusLighter
                )
            }

            let graphics = renderLayer { ctx in
                drawStarfield(ctx, seed: 1984, count: 110, yMin: 0.42, yMax: 0.99, maxRadius: 1.6, glintCount: 8)

                let sunR = h * 0.255
                let sunCenter = CGPoint(x: w * 0.50, y: horizonY + h * 0.22)
                let sunRect = CGRect(x: sunCenter.x - sunR, y: sunCenter.y - sunR, width: sunR * 2, height: sunR * 2)
                ctx.saveGState()
                ctx.addEllipse(in: sunRect)
                ctx.clip()
                drawLinear(
                    ctx,
                    [
                        color(1.0, 0.95, 0.44),
                        color(1.0, 0.58, 0.22),
                        color(1.0, 0.18, 0.56),
                        color(0.72, 0.08, 0.54)
                    ],
                    locations: [0.0, 0.40, 0.74, 1.0],
                    start: CGPoint(x: sunCenter.x, y: sunRect.maxY),
                    end: CGPoint(x: sunCenter.x, y: sunRect.minY)
                )
                ctx.setBlendMode(.clear)
                let bands: [(offset: CGFloat, thickness: CGFloat)] = [
                    (0.52, 0.022), (0.62, 0.028), (0.72, 0.036), (0.83, 0.044), (0.93, 0.052)
                ]
                for band in bands {
                    let by = sunRect.maxY - sunRect.height * band.offset
                    ctx.fill(CGRect(x: sunRect.minX, y: by - sunRect.height * band.thickness, width: sunRect.width, height: sunRect.height * band.thickness))
                }
                ctx.restoreGState()

                let peaks = CGMutablePath()
                peaks.move(to: CGPoint(x: 0, y: horizonY))
                peaks.addLine(to: CGPoint(x: w * 0.08, y: horizonY + h * 0.14))
                peaks.addLine(to: CGPoint(x: w * 0.18, y: horizonY + h * 0.06))
                peaks.addLine(to: CGPoint(x: w * 0.28, y: horizonY + h * 0.11))
                peaks.addLine(to: CGPoint(x: w * 0.38, y: horizonY + h * 0.02))
                peaks.addLine(to: CGPoint(x: w * 0.62, y: horizonY + h * 0.02))
                peaks.addLine(to: CGPoint(x: w * 0.73, y: horizonY + h * 0.13))
                peaks.addLine(to: CGPoint(x: w * 0.84, y: horizonY + h * 0.05))
                peaks.addLine(to: CGPoint(x: w * 0.93, y: horizonY + h * 0.15))
                peaks.addLine(to: CGPoint(x: w, y: horizonY + h * 0.04))
                peaks.addLine(to: CGPoint(x: w, y: horizonY))
                peaks.closeSubpath()
                ctx.addPath(peaks)
                ctx.setFillColor(color(0.08, 0.03, 0.18, 0.96))
                ctx.fillPath()
                ctx.addPath(peaks)
                ctx.setStrokeColor(color(1.0, 0.24, 0.72, 0.75))
                ctx.setLineWidth(1.6 * scale)
                ctx.strokePath()

                ctx.saveGState()
                ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: horizonY))
                ctx.setBlendMode(.plusLighter)

                let vanish = CGPoint(x: w * 0.50, y: horizonY)
                for i in -10...10 {
                    let bottomX = w * 0.50 + CGFloat(i) * w * 0.14
                    ctx.setStrokeColor(color(0.08, 0.90, 1.0, 0.52))
                    ctx.setLineWidth(1.8 * scale)
                    ctx.beginPath()
                    ctx.move(to: vanish)
                    ctx.addLine(to: CGPoint(x: bottomX, y: 0))
                    ctx.strokePath()
                }
                for step in 1...11 {
                    let t = CGFloat(step) / 11.0
                    let py = horizonY * (1.0 - pow(t, 2.05))
                    ctx.setStrokeColor(color(0.96, 0.22, 0.86, 0.28 + t * 0.44))
                    ctx.setLineWidth((1.1 + t * 1.4) * scale)
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: 0, y: py))
                    ctx.addLine(to: CGPoint(x: w, y: py))
                    ctx.strokePath()
                }
                ctx.restoreGState()

                drawGlowingTube(
                    ctx,
                    from: CGPoint(x: 0, y: horizonY),
                    to: CGPoint(x: w, y: horizonY),
                    coreWidth: 2.2,
                    r: 0.14, g: 0.94, b: 1.0
                )
            }

            guard let sky, let graphics else { return nil }
            let combined = blur(graphics, sigma: 1.5).composited(over: blur(sky, sigma: 10.0))
            return finish(combined)

        // =========================================================================
        // EXISTING 6 CLASSIC PRESETS (preserved & resolution-scaled)
        // =========================================================================
        case .warmStudio:
            let base = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.93, 0.88, 0.81), color(0.84, 0.76, 0.67), color(0.69, 0.60, 0.52)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )
                ctx.setFillColor(color(0.98, 0.95, 0.90, 0.22))
                ctx.fill(CGRect(x: w * 0.06, y: h * 0.14, width: w * 0.26, height: h * 0.76))
                ctx.setFillColor(color(0.45, 0.36, 0.28, 0.10))
                ctx.fill(CGRect(x: w * 0.68, y: 0, width: w * 0.32, height: h))

                ctx.saveGState()
                ctx.translateBy(x: w * 0.18, y: h * 0.95)
                ctx.rotate(by: -0.42)
                for idx in 0..<4 {
                    ctx.setFillColor(color(1.0, 0.95, 0.82, 0.13))
                    ctx.fill(CGRect(x: CGFloat(idx) * w * 0.14, y: -h * 1.2, width: w * 0.075, height: h * 1.4))
                }
                ctx.restoreGState()

                drawBokehGlow(ctx, cx: 0.22, cy: 0.78, r: 0.55, tint: color(1.0, 0.91, 0.74, 0.42))
                drawBokehGlow(ctx, cx: 0.82, cy: 0.32, r: 0.45, tint: color(0.96, 0.78, 0.56, 0.24))
            }
            return finish(base.map { blur($0, sigma: 18.0) })

        case .modernOffice:
            let base = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.16, 0.20, 0.27), color(0.24, 0.29, 0.37), color(0.15, 0.18, 0.24)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )
                ctx.setFillColor(color(0.75, 0.84, 0.96, 0.11))
                ctx.fill(CGRect(x: w * 0.05, y: h * 0.18, width: w * 0.24, height: h * 0.78))
                ctx.fill(CGRect(x: w * 0.31, y: h * 0.18, width: w * 0.30, height: h * 0.78))
                ctx.fill(CGRect(x: w * 0.63, y: h * 0.18, width: w * 0.32, height: h * 0.78))

                drawLinear(
                    ctx,
                    [color(0.12, 0.14, 0.18, 0.65), color(0.12, 0.14, 0.18, 0.0)],
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: 0, y: h * 0.28)
                )

                drawBokehGlow(ctx, cx: 0.20, cy: 0.82, r: 0.34, tint: color(1.0, 0.84, 0.60, 0.36))
                drawBokehGlow(ctx, cx: 0.76, cy: 0.76, r: 0.38, tint: color(0.98, 0.79, 0.52, 0.30))
                drawBokehGlow(ctx, cx: 0.50, cy: 0.52, r: 0.50, tint: color(0.55, 0.72, 0.98, 0.18))
            }
            return finish(base.map { blur($0, sigma: 18.0) })

        case .nordicLoft:
            let base = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.92, 0.95, 0.98), color(0.84, 0.89, 0.94), color(0.76, 0.82, 0.89)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )
                ctx.setFillColor(color(1.0, 1.0, 1.0, 0.34))
                ctx.fillEllipse(in: CGRect(x: w * 0.08, y: h * 0.12, width: w * 0.36, height: h * 0.95))
                ctx.setFillColor(color(0.54, 0.64, 0.76, 0.12))
                ctx.fill(CGRect(x: w * 0.62, y: 0, width: w * 0.38, height: h))

                drawBokehGlow(ctx, cx: 0.24, cy: 0.84, r: 0.60, tint: color(1.0, 1.0, 1.0, 0.55))
                drawBokehGlow(ctx, cx: 0.82, cy: 0.25, r: 0.42, tint: color(0.68, 0.82, 0.96, 0.28))
            }
            return finish(base.map { blur($0, sigma: 18.0) })

        case .midnightAurora:
            let base = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.06, 0.07, 0.14), color(0.10, 0.11, 0.22), color(0.05, 0.06, 0.11)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )
                drawBokehGlow(ctx, cx: 0.20, cy: 0.78, r: 0.58, tint: color(0.36, 0.36, 0.95, 0.52), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.78, cy: 0.72, r: 0.55, tint: color(0.55, 0.32, 0.92, 0.44), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.52, cy: 0.24, r: 0.46, tint: color(0.12, 0.70, 0.86, 0.30), blend: .plusLighter)
                drawBokehGlow(ctx, cx: 0.86, cy: 0.20, r: 0.35, tint: color(0.28, 0.45, 0.96, 0.25), blend: .plusLighter)
            }
            return finish(base.map { blur($0, sigma: 18.0) })

        case .emeraldCanopy:
            let base = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.09, 0.19, 0.16), color(0.16, 0.31, 0.25), color(0.08, 0.15, 0.13)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: w, y: 0)
                )
                drawBokehGlow(ctx, cx: 0.22, cy: 0.80, r: 0.50, tint: color(0.56, 0.84, 0.64, 0.34))
                drawBokehGlow(ctx, cx: 0.76, cy: 0.74, r: 0.48, tint: color(0.84, 0.94, 0.72, 0.26))
                drawBokehGlow(ctx, cx: 0.50, cy: 0.38, r: 0.52, tint: color(0.24, 0.62, 0.48, 0.28))
                drawBokehGlow(ctx, cx: 0.14, cy: 0.30, r: 0.30, tint: color(0.75, 0.92, 0.78, 0.18))
                drawBokehGlow(ctx, cx: 0.88, cy: 0.36, r: 0.32, tint: color(0.45, 0.78, 0.62, 0.20))
            }
            return finish(base.map { blur($0, sigma: 18.0) })

        case .cleanCharcoal:
            let base = renderLayer { ctx in
                drawLinear(
                    ctx,
                    [color(0.15, 0.16, 0.19), color(0.11, 0.12, 0.14)],
                    start: CGPoint(x: 0, y: h),
                    end: CGPoint(x: 0, y: 0)
                )
                drawBokehGlow(ctx, cx: 0.50, cy: 0.56, r: 0.68, tint: color(0.32, 0.34, 0.40, 0.42))
            }
            return finish(base.map { blur($0, sigma: 6.0) })
        }
    }
}
