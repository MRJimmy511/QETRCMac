import Testing
@testable import QETRCMac

@Suite struct JointRulerTests {
    typealias Fit = SpeedRulerFit
    let samples = SpeedRulerTests()

    // Repeated stop/pass/stop cycles give 10, 01 and 11 on every leg,
    // never 00. Leg intercepts are deliberately different.
    func rotated(_ base: Int, n: Int = 9) -> [Fit.Series] {
        (0..<n).map { t in
            var data = Fit.Series()
            for i in 0..<9 {
                let a = (i+t)%3 != 1, b = (i+t+1)%3 != 1
                let seconds = base + i*10 + (a ? 45 : 0) + (b ? 75 : 0)
                data[i] = samples.sample(seconds,a,b)
            }
            return data
        }
    }

    @Test func noThroughButTwoIndependentContrasts() throws {
        let models = Fit.estimate(rotated(200),tolerance:30,cutoff:60)
        let r = try #require(models.first)
        #expect(models.count == 1 && r.members.count == 9)
        #expect(r.inferred == Set(0..<9))
        for i in 0..<9 {
            #expect(r.profile[i] == 200+i*10)
            #expect(r.allowances[i] == .init(start:45,stop:75))
        }
    }

    @Test func complementaryStopsAloneCannotDetermineBaseline() {
        let trains = (0..<8).map { t in
            samples.uniform(300).mapValues { _ in
                samples.sample(t%2 == 0 ? 345 : 375,t%2 == 0,t%2 != 0)
            }
        }
        #expect(Fit.estimate(trains,tolerance:30,cutoff:60).isEmpty)
    }

    @Test func shortServiceCanUseRepeatedProfileWithoutCreatingAnother() throws {
        let long = samples.uniform(280,count:5)
        let short = [0:samples.sample(280),1:samples.sample(280)]
        let r = try #require(Fit.estimate([long,long,long,short,[1:samples.sample(280)]],tolerance:30,cutoff:60).first)
        #expect(r.members[3]?.count == 2)
        #expect(r.members[4] == nil)
        #expect(Fit.estimate([short,short],tolerance:30,cutoff:60).isEmpty)
    }

    @Test func differentTractionDoesNotRequireAnotherProfile() throws {
        let data = (0..<12).map { t in
            var row = samples.uniform(300,count:18)
            for i in stride(from:t%4,through:15,by:4) {
                row[i] = samples.sample(t%2 == 0 ? 345 : 420,true,false)
            }
            row[16] = samples.sample(t%2 == 0 ? 385 : 460,true,false)
            if t == 1 { row[17] = samples.sample(1200) }
            return row
        }
        let result = Fit.estimate(data,tolerance:30,cutoff:60)
        let r = try #require(result.first)
        #expect(result.count == 1 && r.members.count == data.count)
        #expect(r.profile[16] == 340 && r.profile[17] == 300)
        for t in data.indices {
            #expect(r.allowances[t] == .init(start:t%2 == 0 ? 45 : 120,stop:nil))
        }
    }
}

extension JointRulerTests {
    @Test func supportedTractionDifferencesOnLegsWithoutThroughs() throws {
        var rows = rotated(240,n:12)
        for t in rows.indices {
            for i in 9..<12 { rows[t][i] = samples.sample(300) }
            if t >= 9 {
                for (i,o) in rows[t] where o.start {
                    rows[t][i] = samples.sample(o.seconds+75,true,o.stop)
                }
            }
        }
        let results = Fit.estimate(rows,tolerance:30,cutoff:60)
        let r = try #require(results.first)
        #expect(results.count == 1 && r.members.count == 12)
        for t in [0,9,10,11] {
            #expect(r.allowances[t] == .init(start:t < 9 ? 45 : 120,stop:75))
        }
        for i in 0..<9 { #expect(r.profile[i] == 240+10*i) }
    }

    @Test func twoLegTieIsNotAnAssignment() throws {
        let first = samples.uniform(240)
        var second = samples.uniform(400)
        second[0] = samples.sample(245)
        second[1] = samples.sample(245)
        let short = [0:samples.sample(240),1:samples.sample(240)]
        let results = Fit.estimate([first,first,second,second,short],tolerance:30,cutoff:60)
        #expect(results.count == 2)
        #expect(results.allSatisfy { $0.members[4] == nil })
    }

    @Test func oneStopColumnAndUnknownRequiredTerm() throws {
        var rows = Array(repeating:samples.uniform(300),count:6)
        for t in rows.indices {
            for i in 0..<6 where (t+i)%2 == 0 { rows[t][i] = samples.sample(345,true,false) }
            rows[t][8] = samples.sample(375,false,true)
            rows[t][9] = samples.sample(420,true,true)
        }
        let r = try #require(Fit.estimate(rows,tolerance:30,cutoff:60).first)
        #expect(r.allowances[0] == .init(start:45,stop:nil))
        #expect(r.profile[8] == nil && r.profile[9] == nil)
    }
}

extension JointRulerTests {
    @Test func jointEvidenceBesideDirectService() {
        let direct = Array(repeating:samples.uniform(220,count:9),count:9)
        let result = Fit.estimate(direct+rotated(450),tolerance:30,cutoff:60)
        #expect(result.count == 2)
        #expect(result.contains { $0.profile[0] == 450 && $0.members.count == 9 })
        #expect(result.contains { $0.profile[0] == 220 && $0.members.count == 9 })
    }

    @Test func evidenceRestrictedToExamLegsCannotSelectASecondProfile() {
        // Every distinguishing leg falls in one rotation. When exposed for
        // matching, neither remaining rotation can independently confirm it.
        let fast = samples.uniform(240,count:4)
        var candidate = fast
        candidate[0] = samples.sample(450)
        candidate[3] = samples.sample(450)
        let rows = Array(repeating:fast,count:6) + Array(repeating:candidate,count:6)
        #expect(Fit.estimate(rows,tolerance:30,cutoff:60).count == 1)
    }
}

extension JointRulerTests {
    @Test func stoppingServiceCanUseIdentifiedGroupDefaults() throws {
        var rows = rotated(200)
        let allStops = Dictionary(uniqueKeysWithValues:(0..<9).map { i in
            (i,samples.sample(320+10*i,true,true))
        })
        rows.append(allStops)
        let r = try #require(Fit.estimate(rows,tolerance:30,cutoff:60).first)
        #expect(r.members[9]?.count == 9)
        #expect(r.allowances[9] == .init(start:45,stop:75))
        #expect(r.errors[9] == Array(repeating:0,count:9))
        #expect(Fit.estimate([allStops,allStops,allStops],tolerance:30,cutoff:60).isEmpty)
    }
}


extension JointRulerTests {
    @Test func incompatibleThreeLegTrainCannotReplaceClassReference() throws {
        let fastRows = (0..<9).map { t -> Fit.Series in
            var row = samples.uniform(300,count:12)
            row[0] = samples.sample(950,true,false)
            row[1] = samples.sample(730,false,true)
            row[2] = samples.sample(300,true,false)
            for i in 3..<12 where (t+i)%3 == 0 { row[i] = samples.sample(420,true,false) }
            for i in 3..<12 where (t+i)%3 == 1 { row[i] = samples.sample(420,false,true) }
            return row
        }
        let short = [0:samples.sample(1980),1:samples.sample(1080,false,true),2:samples.sample(540,true,false)]
        let result = try #require(Fit.estimate(fastRows+Array(repeating:short,count:6),tolerance:30,cutoff:60).first)
        #expect(result.profile[0] == 830 && result.profile[1] == 610 && result.profile[2] == 180)
        #expect(result.members.keys.allSatisfy { $0 < 9 })
    }

    @Test func shortServiceWithEstablishedAllowancesCanUseTwoSupportedLegs() throws {
        let long = rotated(300)
        let short = [0:samples.sample(345,true,false),1:samples.sample(385,false,true)]
        let r = try #require(Fit.estimate(long+[short],tolerance:30,cutoff:60).first)
        #expect(r.members[9]?.count == 2)
        #expect(r.allowances[9] == .init(start:45,stop:75))
        #expect(r.errors[9] == [0,0])
    }
}
