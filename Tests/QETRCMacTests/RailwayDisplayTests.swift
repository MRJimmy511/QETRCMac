import Foundation
import Testing
@testable import QETRCMac

@Suite @MainActor struct RailwayDisplayTests {
    private func sample() -> Railway {
        Railway(name:"分设验证", stations:[
            Station(name:"巴山",kilometer:0,counter:0.25),
            Station(name:"麻柳",kilometer:15,counter:19,direction:1),
            Station(name:"新麻柳",kilometer:15.1,counter:15.75,direction:2),
            Station(name:"毛坝关",kilometer:32),
            Station(name:"合设",kilometer:48)
        ])
    }
    private func workspace(_ railway: Railway) -> DiagramWorkspace {
        DiagramWorkspace(document:.init(title:railway.name,railways:[railway],pages:[],trains:[]))
    }
    private func ruler(_ name: String, _ times: [Int]) -> Ruler {
        let stations = sample().stations
        let edges = RailwayLeg.chain(stations,down:true)+RailwayLeg.chain(stations,down:false)
        return Ruler(name:name,intervals:zip(edges,times).map { e,t in
            .init(from:stations[e.from].name,to:stations[e.to].name,runtime:t,startAllowance:120,stopAllowance:90)
        })
    }

    @Test func layoutAndTrackEdit() throws {
        let w = workspace(sample())
        let s = w.activeRailway.stations
        #expect(s.map(\.mileageLabel) == ["里程","下行里程","上行里程","里程","里程"])
        #expect(s.map(\.displayedMileage) == [0,15,15.75,32,48])
        #expect(Station(name:"上",kilometer:5,direction:2).displayedMileage == 5)
        #expect(Station(name:"零",kilometer:5,counter:0,direction:2).displayedMileage == 0)
        let rows = RailwayTrackGroup.rows(s)
        #expect(rows.count == 3)
        let pair = try #require(rows[2])
        #expect(pair.names(s) == ["下行  巴山 — 麻柳","上行  新麻柳 — 巴山"])
        #expect(rows[3]?.names(s) == ["下行  麻柳 — 毛坝关","上行  毛坝关 — 新麻柳"])
        #expect(rows[4]?.names(s) == ["毛坝关 — 合设"])
        #expect(w.setMainTracks(1,endingAt:2))
        #expect(pair.warnsAboutSingle(w.activeRailway.stations))
        #expect(w.activeRailway.stations.map(\.previousTrackCount) == [nil,1,1,nil,nil])
        #expect(w.session.undo() && w.activeRailway.stations[1].previousTrackCount == nil)
        #expect(w.session.redo() && w.setMainTracks(5,endingAt:1))
        #expect(!pair.warnsAboutSingle(w.activeRailway.stations))
        w.updateStation(at:2,counter:17.225)
        let restored = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(w.document),fallbackName:"分设")
        #expect(restored.railway.stations.map(\.previousTrackCount) == [nil,5,5,nil,nil])
        #expect(restored.railway.stations.map(\.counter) == [0.25,19,17.225,nil,nil])
        #expect(restored.railway.stations.map(\.kilometer) == s.map(\.kilometer))
    }

    @Test func successiveBranches() {
        for masks in [[3,1,2,1,2,3], [3,2,1,2,1,3], [3,1,1,2,2,3], [3,1,0,1,3], [2,1,3,2,3], [3,2,3,1,2,3]] {
            let s = masks.enumerated().map { Station(name:String($0.offset),kilometer:Double($0.offset),direction:$0.element) }
            let rows = RailwayTrackGroup.rows(s)
            let indices = rows.values.flatMap(\.endpoints)
            #expect(indices.count == Set(indices).count)
            for down in [true,false] {
                let mask = down ? 1 : 2
                let order = s.indices.filter { masks[$0] & mask != 0 }
                let expected = zip(order,order.dropFirst()).map { RailwayLeg(from:down ? $0:$1,to:down ? $1:$0) }
                #expect(Set(rows.values.compactMap { down ? $0.down:$0.up }) == Set(expected))
            }
        }
    }

    @Test func splitMixedSettings() {
        var rail = sample()
        rail.stations[1].previousTrackCount = 1
        rail.stations[2].previousTrackCount = 3
        let w = workspace(rail)
        #expect(RailwayTrackGroup.rows(rail.stations)[2]?.tracks(rail.stations) == .mixed)
        #expect(!w.isDirty)
        #expect(w.setMainTracks(2,endingAt:2) && w.session.undo())
        #expect(w.activeRailway.stations.map(\.previousTrackCount) == [nil,1,3,nil,nil])
    }

    @Test func speedSetSelectionAndMargins() throws {
        var rail = sample()
        let none = workspace(rail).diagramRenderer(scope:.fullPage,adaptiveTables:true)
        #expect(!none.showRulerBar && none.margins.rulerLabelWidth == 0)
        #expect(!none.decorations().contains { $0.text == "区间距离" })
        rail.rulers = [ruler("无效",[0,-5])]
        #expect(SidebarRuler.stored(on:rail).isEmpty)
        rail.rulers = [ruler("慢",[50,200,120,120,120,120]),ruler("快",[90,80,90,80,70,60]),ruler("残缺",[5,5])]
        let w = workspace(rail)
        let initial = w.session.revision
        let fast = w.diagramRenderer(scope:.currentView,adaptiveTables:true)
        #expect(fast.sidebarRulers[rail.id]?.name == "快")
        #expect(fast.sidebarIntervalRows(direction:1,qtCounter:true).map(\.rulerText) == ["1:30","1:20","1:30"])
        #expect(fast.sidebarIntervalRows(direction:-1,qtCounter:true).map(\.rulerText) == ["1:20","1:10","1:00"])
        w.windowState.sidebarChoices[rail.id] = rail.rulers[0].id
        for scope in [DiagramOutputScope.fullPage,.currentView] {
            let slow = w.diagramRenderer(scope:scope,adaptiveTables:true)
            #expect(slow.sidebarIntervalRows(direction:1,qtCounter:true).first?.rulerText == "0:50")
            #expect(slow.sidebarIntervalRows(direction:-1,qtCounter:true).last?.rulerText == "2:00")
        }
        w.windowState.sidebarChoices[rail.id] = rail.rulers[2].id
        let partial = w.diagramRenderer(scope:.fullPage,adaptiveTables:true)
        #expect(partial.sidebarIntervalRows(direction:-1,qtCounter:true).allSatisfy { $0.rulerText.isEmpty })
        #expect(w.session.revision == initial)
    }

    @Test func wideStationNamesStayOutsidePlot() throws {
        var rail = sample()
        rail.rulers = [ruler("快",[90,80,90,80,70,60])]
        var page = DiagramPage(name:"宽站名",railwayNames:[rail.name])
        page.margins.labelWidth = 104
        page.margins.mileLabelWidth = 56
        let w = DiagramWorkspace(document:.init(title:rail.name,railways:[rail],pages:[page],trains:[]))
        for scope in [DiagramOutputScope.currentView,.fullPage] {
            let view = w.diagramRenderer(scope:scope,adaptiveTables:true)
            let names = view.decorations().filter { $0.text == "新麻柳" }.sorted { $0.frame.minX < $1.frame.minX }
            try #require(names.count == 2)
            #expect(names[0].frame.maxX + 12 <= view.leftMargin)
            #expect(names[1].frame.minX - 12 >= view.chartWidth - view.rightMargin)
            #expect(w.activePage.margins == page.margins)
        }
    }

    @Test func denseLabelsRemainInsidePage() throws {
        let rail = Railway(name:"密集",stations:(0..<40).map { Station(name:"站\($0)",kilometer:Double($0)/100) })
        let view = workspace(rail).diagramRenderer(scope:.fullPage,adaptiveTables:true)
        let rows = view.stationLabels(rail).values.map(\.y).sorted()
        #expect(rows.count == 40)
        #expect(zip(rows,rows.dropFirst()).allSatisfy { $1-$0 > 10 })
        #expect(try #require(rows.last) < view.chartHeight - 35)
    }

    @Test func nameAndMileageSpacing() throws {
        var rail = sample()
        rail.rulers = [ruler("推定 · 普速 · 下行",[60,120,90]),ruler("推定 · 普速 · 上行",[0,0,0,45,55,65])]
        let w = workspace(rail)
        for scale in [0.5,1,2] {
            w.windowState.axisScaleY = scale
            let view = w.diagramRenderer(scope:.currentView,adaptiveTables:true)
            let labels = view.decorations().filter { $0.kind == .text && $0.frame.minX < view.leftMargin }
            #expect(view.sidebarOptions[rail.id]?.count == 1)
            #expect(labels.contains { $0.text == "拟合标尺" })
            #expect(labels.contains { $0.text == "里程" })
            let a = try #require(labels.first { $0.text == "麻柳" })
            let b = try #require(labels.first { $0.text == "新麻柳" })
            let m = try #require(labels.first { $0.text == "15.0" })
            let n = try #require(labels.first { $0.text == "15.1" })
            #expect(!labels.contains { $0.text == "15.75" })
            #expect(!a.frame.intersects(b.frame) && !m.frame.intersects(n.frame))
            #expect(abs(m.frame.midX - n.frame.midX) < 0.01)
            #expect(view.stationCoordinates[rail.id]?[1] != view.stationCoordinates[rail.id]?[2])
            #expect(abs(a.frame.midY-m.frame.midY) < 0.01 && abs(b.frame.midY-n.frame.midY) < 0.01)
            let up = view.sidebarIntervalRows(direction:-1,qtCounter:true)
            #expect(up.map(\.rulerText) == ["0:45","0:55","1:05"])
            #expect(up[1].to == "新麻柳" && up[1].endY == b.frame.midY)
        }
    }
}
