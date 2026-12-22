import Foundation
import Testing
@testable import QETRCMac

// Only AC, BC and BD are timed. No train ever measures AB or CD directly.
// T = (180, 300, 250), start = 40, stop = 50. Runs straddle midnight.
@MainActor private func sparseSample(_ mode: String = "omitted", reverse: Bool = false) -> DocumentSession {
    let stations = ["甲", "乙", "丙", "丁"]
    let rail = Railway(name:"缺站", stations: stations.enumerated().map { Station(name:$0.element, kilometer: Double($0.offset)) })
    let names = reverse ? Array(stations.reversed()) : stations
    var trains = [Train]()
    for (i,j,y) in [(0,2,480),(1,2,300),(1,3,550)] {
        for k in 0..<4 {
            let x = k & 1 == 1, z = k & 2 == 2
            let t = y - 120 + (x ? 40 : 0) + (z ? 50 : 0)
            var stops = [TimetableStop(station:names[i], arrival:1438, departure:1438)]
            if j-i > 1 && mode != "omitted" {
                let stamp = RecordedTrainTime.imported(mode == "bad" ? "bad" : mode == "predicted" ? "00:12:34" : nil)
                stops.append(.init(station:names[i+1],arrivalTime:stamp,departureTime:stamp,
                                   business:mode == "business",note:mode == "predicted" ? "推定" : ""))
            }
            stops.append(.init(station:names[j],arrival:t/60,departure:t/60,arrivalSecond:t%60,departureSecond:t%60))
            trains.append(.init(number:"R\(i)\(j)\(k)",category:"普",origin:x ? names[i] : "",destination:z ? names[j] : "",color:.blue,stops:stops))
        }
    }
    return DocumentSession(document:.init(title:"缺测",railways:[rail],pages:[],trains:trains))
}

@MainActor private func estimateSparse(_ s: DocumentSession, useSpans: Bool = true) -> SmartRulerDraft {
    .prepare(session:s,railwayID:s.document.railway.id,
             grades:Dictionary(uniqueKeysWithValues:s.document.trains.map{($0.id,"普")}),
             grid:.ten, missingArePasses:useSpans)
}

@MainActor @Test func sparseRulerRecoversOverlappingTotalsInBothDirections() throws {
    for reverse in [true,false] {
        for mode in ["omitted","unknown","predicted"] {
            let session = sparseSample(mode,reverse:reverse)
            let before = session.document.trains.map(\.stops)
            let draft = estimateSparse(session)
            #expect(draft.rows.map(\.interval.runtime) == [180,300,250])
            #expect(draft.rows.allSatisfy { $0.down != reverse && $0.interval.startAllowance == 40 && $0.interval.stopAllowance == 50 })
            #expect(draft.rows.map(\.observations.count) == [0,4,0])
            #expect(draft.spans.count == 8)
            #expect(draft.spanResiduals.allSatisfy { $0.error == 0 })
            #expect(!session.isDirty && draft.apply(to:session))
            #expect(session.document.trains.map(\.stops) == before)
            let decoded = try QETRCFileDecoder.decode(QETRCFileEncoder.encode(session.document),fallbackName:"重开")
            #expect(decoded.railway.rulers.first?.intervals.map(\.runtime) == [180,300,250])
            #expect(session.undo() && session.document.railway.rulers.isEmpty)
            #expect(session.redo() && session.document.trains.map(\.stops) == before)
        }
    }
}

@MainActor @Test func sparseRulerDoesNotInventMissingStopsOrFitInvalidRecords() {
    for mode in ["unknown","omitted","business","bad"] {
        let s = sparseSample(mode)
        let d = estimateSparse(s,useSpans:mode == "business" || mode == "bad")
        #expect(d.rows.map(\.interval.runtime) == [300])
        #expect(d.spans.isEmpty)
        #expect(!s.isDirty)
    }
}

@MainActor @Test func sparseRulerRefusesUnidentifiedAndWeakSplits() {
    for count in [0, 2] {
        var doc = sparseSample().document
        doc.trains = Array(doc.trains.prefix(4+count))
        let s = DocumentSession(document:doc)
        let draft = estimateSparse(s)
        #expect(draft.rows.isEmpty && !draft.diagnostics.isEmpty)
        #expect(!draft.apply(to:s) && !s.isDirty)
    }
}

@Test func sparseRulerNoDirectSamplesButIndependentOverlaps() throws {
    // AB=180 BC=300 CD=250 DE=120. Four independent totals, no direct times.
    var legs = [SpanRulerFit.Leg]()
    for (i,j,y) in [(0,2,480),(0,3,730),(1,3,550),(1,4,670)] {
        for k in 0..<32 {
            let x = k & 1 == 1, z = k & 2 == 2
            let t = y + (x ? 40 : 0) + (z ? 50 : 0)
            legs.append(.init(from:i,to:j,observation:.init(number:"T",seconds:t,start:x,stop:z,trainID:UUID())))
        }
    }
    let exact = try #require(SpanRulerFit.estimate(legs,stations:5,cutoff:30))
    #expect((0..<4).map{ Int(exact.intervals[$0]!.runtime.rounded()) } == [180,300,250,120])
    let late = SpanRulerFit.Leg(from:0,to:2,observation:.init(number:"晚",seconds:1800,start:false,stop:false,trainID:UUID()))
    let noisy = try #require(SpanRulerFit.estimate(legs+[late,late],stations:5,cutoff:30))
    #expect(noisy.used.count == legs.count+1)
    #expect(abs(noisy.intervals[0]!.runtime-180) < 5)
    #expect(abs(noisy.intervals[1]!.start-40) < 5)
    #expect(abs(noisy.intervals[2]!.stop-50) < 5)
    let confounded = legs.filter { $0.observation.start == $0.observation.stop }
    #expect(SpanRulerFit.estimate(confounded,stations:5,cutoff:30) == nil)
}

@MainActor @Test func sparseRulerDoesNotCrossUnknownStopWithOneClockOrOffRoute() {
    for mode in ["one","gap"] {
        var doc = sparseSample("unknown").document
        for i in doc.trains.indices where doc.trains[i].stops.count == 3 {
            if mode == "one" {
                doc.trains[i].stops[1].departureTime = .imported("00:02:10")
            } else {
                doc.trains[i].stops[1].station = "外线"
            }
        }
        let draft = estimateSparse(DocumentSession(document:doc))
        #expect(draft.spans.isEmpty)
        #expect(draft.rows.map(\.interval.runtime) == [300])
    }
}

@MainActor @Test func sparseRulerHalfStepsRoundUpOnlyAfterJointFit() {
    var doc = sparseSample().document
    let trains = doc.trains
    doc.trains = []
    for train in trains {
        for extra in 0...1 {
            var stops = train.stops
            let value = stops[1].arrivalTime.seconds! + (train.destination.isEmpty ? 0 : 35) + Int64(extra)
            stops[1].arrivalTime = .init(TrainTimeValue(secondsSinceStart:value)!)
            stops[1].departureTime = stops[1].arrivalTime
            doc.trains.append(Train(number:train.number+"-\(extra)",category:"普",origin:train.origin,
                                    destination:train.destination,color:.blue,stops:stops))
        }
    }
    // AC=480.5 BC=300.5 BD=550.5, common stop effect=85.
    let draft = estimateSparse(DocumentSession(document:doc))
    #expect(draft.rows.map(\.interval.runtime) == [180,301,250])
    #expect(draft.rows.map(\.interval.stopAllowance) == [90,90,90])
}
