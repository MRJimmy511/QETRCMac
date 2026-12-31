import AppKit
import SwiftUI
import CoreText

/// The shared screen/PDF/bitmap/print backend. All input coordinates are logical
/// points with a top-left origin. CoreText remains text, not a page bitmap.
struct DiagramCGPainter {
    enum Target { case raster, vector }
    let renderer: DiagramRenderer
    var target:Target = .vector

    func draw(in context:CGContext) {
        let r=renderer,scene=r.makeScene()
        let clip=context.boundingBoxOfClipPath.insetBy(dx:-4,dy:-4)
        let visible=r.hitCandidates(in:clip)
        context.saveGState();defer { context.restoreGState() }
        context.setShouldAntialias(true);context.setLineCap(.square);context.setLineJoin(.bevel)
        context.setFillColor(color(r.backgroundColorHex));context.fill(.init(origin:.zero,size:scene.size))
        guard scene.diagnostics.isEmpty else { drawText(scene.diagnostics.joined(separator:"；"),font:.systemFont(ofSize:12),color:NSColor.systemRed.cgColor,origin:.init(x:10,y:10),context:context);return }
        let grid=color(r.gridColorHex),text=color(r.textColorHex),coordinates=r.stationCoordinates
        func line(_ a:CGPoint,_ b:CGPoint,_ width:CGFloat,_ color:CGColor,_ dash:[CGFloat] = []) {
            let deviceScale=hypot(context.ctm.a,context.ctm.b)
            // Core Graphics discards a literal zero-width stroke. Its PDF
            // writer serializes this positive epsilon as native `0 w`; bitmap
            // cosmetic strokes instead occupy one physical device pixel.
            let actual=width == 0 ? (target == .vector ? 0.000000001 : 1/max(deviceScale,0.000001)) : width
            context.setStrokeColor(color);context.setLineWidth(actual)
            context.setLineDash(phase:0,lengths:dash.map { $0 * (width > 0 ? width : 1) });context.beginPath();context.move(to:a);context.addLine(to:b);context.strokePath()
        }
        let ranges=r.gridYRanges
        let right=r.chartWidth-r.rightMargin
        for gridLine in r.verticalGridLines() {
            let x=r.timePosition(minute:Int(gridLine.minute),second:Int((gridLine.minute-Double(Int(gridLine.minute)))*60))
            if x > r.leftMargin && x < right && x >= clip.minX && x <= clip.maxX {
                for range in ranges { line(.init(x:x,y:range.lowerBound),.init(x:x,y:range.upperBound),r.gridLineWidth(for:gridLine),grid,r.isDashedVerticalGridLine(gridLine) ? [5,5] : []) }
            }
        }
        for rail in r.railways {
            for (index,station) in rail.stations.enumerated() where r.isStationDisplayed(station) {
                guard let y=coordinates[rail.id]?[index],y >= clip.minY,y <= clip.maxY else { continue }
                line(.init(x:r.leftMargin,y:y),.init(x:right,y:y),CGFloat(r.isStationLineBold(station) ? r.boldGridWidth : r.defaultGridWidth),grid)
            }
        }
        for range in ranges {
            context.setStrokeColor(grid);context.setLineWidth(1);context.setLineDash(phase:0,lengths:[])
            context.stroke(.init(x:r.leftMargin,y:range.lowerBound,width:right-r.leftMargin,height:range.upperBound-range.lowerBound))
        }
        // Forbids are behind all train strokes and split using the same cycle
        // and plot bounds as train geometry.
        for region in r.forbidRegions() where region.frame.intersects(clip) {
            context.saveGState();context.clip(to:region.frame)
            if let polygon=region.polygon {context.beginPath();context.addLines(between:polygon);context.closePath();context.clip()}
            context.setLineDash(phase:0,lengths:[]);context.setLineWidth(DiagramForbidRegion.hatchStrokeWidth)
            let ink=CGColor(srgbRed:85/255,green:85/255,blue:region.construction ? 1 : 85/255,alpha:DiagramForbidRegion.hatchOpacity)
            context.setStrokeColor(ink)
            // Sparse, thin, low-opacity background hatching is intentionally
            // quieter than train strokes and all labels, drawn below.
            let rect=region.frame,step=DiagramForbidRegion.hatchSpacing
            let first=floor((rect.minX-rect.maxY)/step)*step
            let last=ceil((rect.maxX+rect.maxY)/step)*step
            for index in 0...max(0,Int((last-first)/step)) {
                let x=first+CGFloat(index)*step
                if region.hatch != .backward { line(.init(x:x,y:rect.maxY),.init(x:x+rect.height,y:rect.minY),DiagramForbidRegion.hatchStrokeWidth,ink) }
                if region.hatch != .forward { line(.init(x:x,y:rect.minY),.init(x:x+rect.height,y:rect.maxY),DiagramForbidRegion.hatchStrokeWidth,ink) }
            }
            if region.construction { context.setFillColor(CGColor(srgbRed:170/255,green:170/255,blue:170/255,alpha:DiagramForbidRegion.constructionTintOpacity));context.fill(rect) }
            context.restoreGState()
        }
        let annotation=r.annotations(in:scene)
        let connections=r.connectionGeometry(in:scene,annotations:annotation),allLabels=annotation.labels
        let connectionsByTrain=r.layoutMemo.value("grouped-connections") { Dictionary(grouping:connections,by:\.trainID) }
        let labelsByTrain=r.layoutMemo.value("grouped-labels") { Dictionary(grouping:allLabels,by:\.trainID) }
        func trainGroup(_ train:Train) {
        guard visible.contains(train.id) else { return }
        for connection in connectionsByTrain[train.id] ?? [] {
            let c=r.linkLineColor == 0 ? trainColor(train) : text
            let dash:[CGFloat]=r.trainNameMarkStyle == 0 ? [4,2] : []
            for points in connection.polylines { for (a,b) in zip(points,points.dropFirst()) where CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y)).insetBy(dx:-1,dy:-1).intersects(clip) {
                // Frozen code calls QPen::setWidth(int) with 0.5; the actual
                // result is a cosmetic zero-width pen, not widthF(0.5).
                line(a,b,0,c,dash)
            } }
        }

            if r.drawsTrainStroke(for:train) {
                let width=max(r.effectiveLineWidth(for:train),0)+(r.isSelected(train.id) ? 1 : 0)
                let pattern=dash(train.lineStyle)
                let deviceScale=hypot(context.ctm.a,context.ctm.b)
                if target == .raster,width >= 0,deviceScale > 0,width*deviceScale <= 1 {
                    // Qt raster's QCosmeticStroker fast-pen path uses a one
                    // device-pixel line with width-scaled opacity, and advances
                    // dash masks on the dominant pixel axis. Its PDF engine
                    // instead uses geometric QPen width/dash units. Preserve
                    // that backend distinction without changing scene geometry.
                    let ink=trainColor(train)
                    for stroke in scene.strokesByTrain[train.id] ?? [] where stroke.bounds.intersects(clip) {
                        if !DiagramRasterDash.draw(from:stroke.from,to:stroke.to,pattern:pattern,width:width,color:ink,in:context) {
                            line(stroke.from,stroke.to,width,ink,pattern)
                        }
                    }
                } else {
                for runIndex in (r.bindings.trains[train.id]?.runs ?? []).indices {
                    context.setStrokeColor(trainColor(train));context.setLineWidth(width == 0 ? 0.000000001 : width)
                    context.setLineDash(phase:0,lengths:dash(train.lineStyle).map { $0 * (width > 0 ? width : 1) })
                    context.beginPath();context.addPath(scene.trainPath(trainID:train.id,runIndex:runIndex));context.strokePath()
                }
                }
            }
        for label in labelsByTrain[train.id] ?? [] where label.visualBounds.intersects(clip) {
            let endpoint=label.kind == .start || label.kind == .end
            let selected=r.isSelected(train.id) && (endpoint || (label.kind == .link && r.trainNameMarkStyle == 1))
            let c=r.trainLabelColor == 1 && (endpoint || label.kind == .link) ? text : trainColor(train)
            for leader in label.leaders {
                guard let first=leader.first else { continue }
                context.setStrokeColor(c);context.setLineWidth(target == .vector ? 0.000000001 : 1/max(hypot(context.ctm.a,context.ctm.b),0.000001));context.setLineDash(phase:0,lengths:[])
                context.beginPath();context.move(to:first)
                for point in leader.dropFirst() { context.addLine(to:point) }
                context.strokePath()
            }
            if selected { context.setFillColor(c);context.fill(label.frame);context.setStrokeColor(c);context.setLineWidth(0.5);context.setLineDash(phase:0,lengths:[]);context.stroke(label.frame) }
            drawText(label.text,font:label.font,color:selected ? color(r.backgroundColorHex) : c,origin:label.frame.origin,context:context)
            if train.id == r.selectedTrainID && label.kind == .boundary {
                let y=label.frame.minY+label.font.ascender-CTFontGetUnderlinePosition(label.font)
                line(.init(x:label.frame.minX,y:y),.init(x:label.frame.maxX,y:y),max(CTFontGetUnderlineThickness(label.font),0.5),c)
            }
        }

            if train.id == r.selectedTrainID {
                for point in scene.pointsByTrain[train.id] ?? [] where clip.contains(point.position) {
                    let rect=CGRect(x:point.position.x-2,y:point.position.y-2,width:4,height:4)
                    context.setFillColor(trainColor(train));context.fill(rect)
                    context.setStrokeColor(trainColor(train));context.setLineDash(phase:0,lengths:[])
                    context.setLineWidth(r.effectiveLineWidth(for:train));context.stroke(rect)
                }
            }
        }
        let paintOrder = r.trainPaintOrder
        for train in paintOrder where !r.isSelected(train.id) { trainGroup(train) }
        if paintOrder.contains(where: { r.isSelected($0.id) }) {
            // Keep all selected lines above the dimmed background.
            let backdrop = color(r.backgroundColorHex)
            context.setFillColor(backdrop.copy(alpha: 150/255) ?? backdrop)
            context.fill(CGRect(origin: .zero, size: scene.size))
            for train in paintOrder where r.isSelected(train.id) { trainGroup(train) }
        }
        for decoration in r.decorations() where decoration.frame.insetBy(dx:-2,dy:-2).intersects(clip) {
            let ink:CGColor=switch decoration.ink {
            case .grid: grid
            case .text: text
            case .background: color(r.backgroundColorHex)
            }
            switch decoration.kind {
            case .line:
                line(decoration.frame.origin,.init(x:decoration.frame.maxX,y:decoration.frame.maxY),decoration.width,ink)
            case .rectangle:
                if decoration.width < 0 {
                    context.setFillColor(ink.copy(alpha:decoration.opacity) ?? ink);context.fill(decoration.frame)
                } else {
                    context.setStrokeColor(ink);context.setLineWidth(decoration.width);context.setLineDash(phase:0,lengths:[]);context.stroke(decoration.frame)
                }
            case .text:
                drawText(decoration.text,font:decoration.font,color:ink,origin:decoration.frame.origin,context:context,stretch:decoration.stretch,kern:decoration.kern)
            }
        }

    }

    private func color(_ hex:String) -> CGColor {
        renderer.layoutMemo.value("ink-\(hex)") {NSColor(Color(hex:renderer.resolvedColorHex(hex)) ?? .black).usingColorSpace(.sRGB)!.cgColor}
    }
    private func trainColor(_ train:Train) -> CGColor { color(train.colorHex ?? train.color.hexString) }
    private func dash(_ style:Int) -> [CGFloat] {
        // Qt built-in dash units are multiples of the pen width; caller scales
        // these for ordinary configured widths in the shared painter.
        switch style { case 2:[4,2];case 3:[1,2];case 4:[4,2,1,2];case 5:[4,2,1,2,1,2];default:[] }
    }
    private func drawText(_ text:String,font:NSFont,color:CGColor,origin:CGPoint,context:CGContext,stretch:CGFloat = 1,kern:CGFloat = 0) {
        guard origin.x.isFinite,origin.y.isFinite else { return }
        if stretch < 1 {
            let layout=DiagramTypography.compressed(text,font:font,stretch:stretch)
            context.saveGState();defer { context.restoreGState() }
            context.setFillColor(color);context.textMatrix = .identity
            context.translateBy(x:origin.x,y:origin.y+layout.ascent);context.scaleBy(x:1,y:-1)
            for run in layout.runs {
                CTFontDrawGlyphs(run.font,run.glyphs,run.positions,run.glyphs.count,context)
            }
            return
        }
        let line:CTLine=DiagramTextCache.shared.value(kind:"draw",text:text,font:font,extra:"\(color)|\(kern)") {
            CTLineCreateWithAttributedString(DiagramTypography.attributed(text,font:font,color:NSColor(cgColor:color) ?? .black,kern:kern))
        }
        context.saveGState();context.textMatrix = .identity
        context.translateBy(x:origin.x,y:origin.y+font.ascender);context.scaleBy(x:stretch,y:-1)
        context.textPosition = .zero;CTLineDraw(line,context);context.restoreGState()
    }
}
