import Foundation
import Testing
@testable import QETRCMac

private func evidenceRows(_ times: [Int], _ id: UUID, down: Bool = true) -> [SmartRulerDraft.Row] {
    times.enumerated().map { i, t in
        let point = SmartRulerFit.Observation(number: "同名", seconds: t+120, start: true, stop: false, trainID: id)
        return .init(grade:"试验", down: down, observations:[point],
                     interval:RulerInterval(from:"站\(i)",to:"站\(i+1)",runtime:500,startAllowance:120,stopAllowance:90))
    }
}
@Test func gradeReviewRequiresRepeatedIndependentEdges() {
    let id = UUID()
    let rows = evidenceRows([670,670,670],id)
    #expect(GradeEvidence.candidates(rows+rows).isEmpty)
    #expect(GradeEvidence.candidates(rows+evidenceRows([670,670,670],id,down:false)).isEmpty)
    #expect(GradeEvidence.candidates(evidenceRows([500,500,500,1900],id)).isEmpty)
    #expect(GradeEvidence.candidates(evidenceRows([510,520,620,630],id)).isEmpty)
}
@Test func gradeReviewUsesIdentityAndSubtractsAllowances() {
    let a=UUID(), b=UUID(), c=UUID()
    let rows=evidenceRows([670,660,665,675],a)+evidenceRows([500,500,500,500],b)+evidenceRows([380,380,380,380],c)
    let hints=GradeEvidence.candidates(rows)
    #expect(hints.count==2)
    #expect(hints.contains { $0.trainID==a && $0.slower })
    #expect(hints.contains { $0.trainID==c && !$0.slower })
    #expect(!hints.contains { $0.trainID==b })
}
