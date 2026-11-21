import AppKit

struct DiagramDecoration {
    enum Kind { case text, line, rectangle }
    enum Ink { case grid, text, background }
    let kind:Kind
    let frame:CGRect
    let text:String
    let font:NSFont
    let width:CGFloat
    let ink:Ink
    let opacity:CGFloat
    let stretch:CGFloat
    let kern:CGFloat
}

extension DiagramRenderer {
    /// Page overlays from frozen DiagramWidget::setHLines/setVLines. Viewport
    /// translation is derived window state, never serialized page configuration.
    func decorations() -> [DiagramDecoration] {
        guard makeScene().diagnostics.isEmpty else { return [] }
        let m=margins,font=typography.station
        var result: [DiagramDecoration] = []
        let hasRoom=presentationViewport.map {$0.width/scale >= leftMargin+rightMargin+320} ?? true
        let viewport=(hasRoom ? presentationViewport:nil).map { CGRect(x:$0.minX/scale,y:$0.minY/scale,width:$0.width/scale,height:$0.height/scale) }
        let dx=viewport?.minX ?? 0,dy=viewport?.minY ?? 0
        let rightShift=viewport.map { min($0.maxX,chartWidth)-chartWidth } ?? 0
        let bottomShift=viewport.map { min($0.maxY,chartHeight)-chartHeight } ?? 0
        func line(_ x:CGFloat,_ y:CGFloat,_ x2:CGFloat,_ y2:CGFloat,_ width:CGFloat = CGFloat(defaultGridWidth)) {
            result.append(.init(kind:.line,frame:.init(x:x,y:y,width:x2-x,height:y2-y),text:"",font:font,width:width,ink:.grid,opacity:1,stretch:1,kern:0))
        }
        func rect(_ frame:CGRect,fill:Bool) {
            result.append(.init(kind:.rectangle,frame:frame,text:"",font:font,width:fill ? -1 : CGFloat(defaultGridWidth),ink:fill ? .background : .grid,opacity:fill ? 200/255 : 1,stretch:1,kern:0))
        }
        func text(_ value:String,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat,align:Bool = false,limit:CGFloat = 1) {
            let numeric=Double(value) != nil || value.contains("/") || value.contains(":") || value == "NA"
            let font=adaptiveTables && numeric ? DiagramAuxiliaryColumns.numericFont(font) : font
            let natural=DiagramTypography.measure(value,font:font)
            var stretch:CGFloat=1,kern:CGFloat=0
            if !adaptiveTables && natural.width > width*limit && natural.width > 0 { stretch=max(floor(100*width*limit/natural.width),1)/100 }
            else if align && value.count > 1 && natural.width < width { kern=(width-natural.width)/CGFloat(value.count-1) }
            let compressed=stretch < 1 ? DiagramTypography.compressed(value,font:font,stretch:stretch).size : natural
            let measured=compressed.width+(value.count > 1 ? kern*CGFloat(value.count-1) : 0)
            let origin=CGPoint(x:align ? x : x+(width-measured)/2,y:y+(height-compressed.height)/2)
            result.append(.init(kind:.text,frame:.init(origin:origin,size:.init(width:measured,height:compressed.height)),text:value,font:font,width:0,ink:.text,opacity:1,stretch:stretch,kern:kern))
        }
        let rulerWidth=CGFloat(showRulerBar ? m.rulerLabelWidth : 0)
        let mileWidth=CGFloat(showMileBar ? m.mileLabelWidth : 0)
        let leftRect=rulerWidth+mileWidth+CGFloat(m.labelWidth)
        let rightRect=CGFloat(m.labelWidth+(showCountBar ? m.countLabelWidth : 0))
        let leftStation=CGFloat(m.leftWhite)+rulerWidth+mileWidth
        var base=topMargin
        for (ri,rail) in railways.enumerated() {
            let layout=DiagramOrdinateGeometry.layout(on:rail)
            let height=CGFloat(layout.coefficients.last.flatMap { $0 } ?? 0)*(layout.usesRuler ? 1/CGFloat(secondsPerPixelY) : CGFloat(pixelsPerKilometer))
            let header=ri == 0 || !hideNonFirstSideHeader
            let title=CGFloat(header ? m.titleRowHeight : 0)
            let y=base-title-CGFloat(m.firstRowAppend),end=base+height+CGFloat(m.firstRowAppend)
            rect(.init(x:dx,y:y,width:min(leftMargin,leftRect+CGFloat(m.leftWhite)),height:height+title+CGFloat(2*m.firstRowAppend)),fill:true)
            rect(.init(x:chartWidth-rightRect-CGFloat(m.rightWhite)+rightShift,y:y,width:rightRect,height:height+title+CGFloat(2*m.firstRowAppend)),fill:true)
            if showRulerBar || showMileBar {
                rect(.init(x:CGFloat(m.leftWhite)+dx,y:y,width:rulerWidth+mileWidth,height:end-y),fill:false)
                if header { line(CGFloat(m.leftWhite)+dx,y+title,CGFloat(m.leftWhite)+rulerWidth+mileWidth+dx,y+title) }
                if showRulerBar && showMileBar { line(CGFloat(m.leftWhite)+rulerWidth+dx,y,CGFloat(m.leftWhite)+rulerWidth+dx,end) }
            }
            if showRulerBar {
                line(CGFloat(m.leftWhite)+rulerWidth/2+dx,y+title/2,CGFloat(m.leftWhite)+rulerWidth/2+dx,end)
                if header {
                    line(CGFloat(m.leftWhite)+dx,y+title/2,CGFloat(m.leftWhite)+rulerWidth+dx,y+title/2)
                    text(layout.usesRuler ? "排图标尺" : "区间距离",CGFloat(m.leftWhite)+dx,y,rulerWidth,title/2)
                    text("下行",CGFloat(m.leftWhite)+dx,y+title/2,rulerWidth/2,title/2)
                    text("上行",CGFloat(m.leftWhite)+rulerWidth/2+dx,y+title/2,rulerWidth/2,title/2)
                }
            }
            if showMileBar && header { text("延长公里",CGFloat(m.leftWhite)+rulerWidth+dx,y,mileWidth,title) }
            let countX=chartWidth-CGFloat(m.rightWhite+m.countLabelWidth)+rightShift,countWidth=CGFloat(m.countLabelWidth)
            if showCountBar {
                rect(.init(x:countX,y:y,width:countWidth,height:end-y),fill:false)
                line(countX+countWidth/2,y+title/2,countX+countWidth/2,end)
                if header {
                    line(countX,y+title/2,countX+countWidth,y+title/2);line(countX,y+title,countX+countWidth,y+title)
                    text("客货对数",countX,y,countWidth,title/2)
                    text("下行",countX,y+title/2,countWidth/2,title/2);text("上行",countX+countWidth/2,y+title/2,countWidth/2,title/2)
                }
            }
            for (index,station) in rail.stations.enumerated() where isStationDisplayed(station) {
                guard let sy=stationCoordinates[rail.id]?[index] else { continue }
                text(station.name,leftStation+5+dx,sy-7,CGFloat(m.labelWidth-5),14,align:true)
                text(station.name,chartWidth-rightRect-CGFloat(m.rightWhite)-5+rightShift,sy-7,CGFloat(m.labelWidth),14,align:true)
                if showMileBar { text(String(format:"%.1f",station.kilometer),CGFloat(m.leftWhite)+rulerWidth+dx,sy-7,mileWidth,14) }
            }
            for direction in [1,-1] {
                for row in sidebarIntervalRows(direction:direction,qtCounter:true) where row.railway == rail.name {
                    let half=direction == 1 ? CGFloat.zero : 1
                    if showRulerBar { text(row.rulerText,CGFloat(m.leftWhite)+half*rulerWidth/2+dx,row.y-7,rulerWidth/2,14,limit:0.9) }
                    if showCountBar { text("\(row.passenger)/\(row.freight)",countX+half*countWidth/2,row.y-7,countWidth/2,14,limit:0.9) }
                }
                let rows=intervalBarRows(direction:direction,qtCounter:true).filter { $0.railwayID == rail.id }
                for row in rows {
                    guard let index=TrainRailwayBinding.stationIndex(named:row.to,on:rail),let sy=stationCoordinates[rail.id]?[index],
                          rail.stations[index].visible != false || row.to == rows.last?.to else { continue }
                    let half=direction == 1 ? CGFloat.zero : 1
                    if showRulerBar { let x=CGFloat(m.leftWhite)+half*rulerWidth/2+dx;line(x,sy,x+rulerWidth/2,sy) }
                    if showCountBar { let x=countX+half*countWidth/2;line(x,sy,x+countWidth/2,sy) }
                }
                if let row=rows.first,let index=TrainRailwayBinding.stationIndex(named:row.from,on:rail),let sy=stationCoordinates[rail.id]?[index] {
                    let half=direction == 1 ? CGFloat.zero : 1
                    if showRulerBar { let x=CGFloat(m.leftWhite)+half*rulerWidth/2+dx;line(x,sy,x+rulerWidth/2,sy) }
                    if showCountBar { let x=countX+half*countWidth/2;line(x,sy,x+countWidth/2,sy) }
                }
            }
            base+=height+CGFloat(m.gapBetweenRailways)
        }
        let plotWidth=chartWidth-leftMargin-rightMargin
        for (top,shift) in [(true,dy),(false,bottomShift)] {
            let y=top ? shift : chartHeight-35+shift
            rect(.init(x:leftMargin-15,y:y,width:plotWidth+leftMargin+30,height:35),fill:true)
            let border=top ? y+35 : y
            line(leftMargin-15,border,leftMargin+plotWidth+15,border,2)
        }
        for mark in verticalGridLines() {
            let x=CGFloat(Int(timePosition(minute:Int(mark.minute))))
            let value=mark.hourLabel ?? mark.minuteLabel
            guard let value else { continue }
            let markFont=mark.hourLabel != nil ? typography.time : NSFont(name:typography.time.fontName,size:((typography.time.pointSize*72/96*0.75).rounded()*96/72).rounded()) ?? typography.time
            let size=DiagramTypography.measure(value,font:markFont)
            for y in [30-size.height+dy,chartHeight-30+bottomShift] {
                result.append(.init(kind:.text,frame:.init(x:x-size.width/2,y:y,width:size.width,height:size.height),text:value,font:markFont,width:0,ink:.grid,opacity:1,stretch:1,kern:0))
            }
        }
        if let selected=trains.first(where: { $0.id == selectedTrainID && isTrainDisplayed($0) }) {
            let size=(typography.station.pointSize*72/96*1.4).rounded()*96/72
            let font=NSFont(name:typography.station.fontName,size:size.rounded()) ?? typography.station
            let measured=DiagramTypography.measure(selected.number,font:font)
            result.append(.init(kind:.text,frame:.init(x:dx,y:dy,width:measured.width,height:measured.height),text:selected.number,font:font,width:0,ink:.text,opacity:1,stretch:1,kern:0))
        }
        return result
    }
}
