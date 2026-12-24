import Foundation
import Testing
@testable import QETRCMac

@Suite struct FinalRulerTests {
    typealias Fit = SpeedRulerFit
    let samples = SpeedRulerTests()
    @Test func requiredTypes() {
        let types = Set(TrainPrefix.allCases.map(\.rawValue))
        #expect(types.contains("DJ"))
        #expect(types.contains("无字头"))
    }

    @Test func repeatedThroughBeatsIsolatedMargins() throws {
        let series = [240,240,240,250,255,260,270].map { n -> Fit.Series in
            var d = samples.uniform(240)
            d[3] = samples.sample(n)
            return d
        }
        let result = try #require(Fit.estimate(series,tolerance:30,cutoff:60,grid:.ten).first)
        #expect(result.profile[3] == 240)
    }
}

extension FinalRulerTests {
    @Test func candidatesAndManualEditing() {
        let p = RulerCalibration()
        for value in [5,10,15,20,25,30,45,60,75,90,120,150,180,210,240,270,300,330,510] {
            #expect(p.quantize(Double(value)) == value)
        }
        #expect(p.quantize(0) == nil && p.quantize(-5) == nil)
        #expect(p.quantize(40) == 45 && p.quantize(80) == 75)
        #expect(RulerCalibration.parse("60，40, 60") == [40,60])
        for invalid in ["0","a","60,-3",""] { #expect(RulerCalibration.parse(invalid) == nil) }
        #expect(RulerCalibration(candidates:[40,50]).quantize(48) == 50)
    }

    @Test func rankAndUnknown() {
        let refs = [0:200,1:300,2:500]
        let s = samples.sample
        func estimate(_ data: Fit.Series) -> Fit.Allowance {
            Fit.estimatePair(data,controls:refs,policy:.init()).pair
        }
        let start = estimate([0:s(245,true,false),1:s(345,true,false)])
        #expect(start == .init(start:45,stop:nil))
        #expect(start.pure(s(245,true,false)) == 200)
        #expect(start.pure(s(280,false,true)) == nil && start.pure(s(400,true,true)) == nil)
        #expect(estimate([0:s(275,false,true)]) == .init(start:nil,stop:75))
        #expect(estimate([0:s(245,true,false),2:s(620,true,true)]) == .init(start:45,stop:75))
        #expect(!estimate([0:s(275,true,true),2:s(575,true,true)]).known)
        #expect(!estimate([0:s(200,true,false),1:s(300,false,true)]).known)
        #expect(!estimate([3:s(200,true,false)]).known)
    }

    @Test func onlyThroughAndNoControls() throws {
        let r = try #require(Fit.estimate([samples.uniform(280),samples.uniform(280)],tolerance:30,cutoff:60).first)
        #expect(r.allowances.isEmpty && r.profile.count == 10)
        let noControls = samples.uniform(400).mapValues { _ in samples.sample(400,true,true) }
        #expect(Fit.estimate([noControls,noControls],tolerance:30,cutoff:60).isEmpty)
    }

    @Test func mandatoryStopAndOneExceptionalStart() throws {
        let data = (0..<7).map { i -> Fit.Series in
            var d = samples.uniform(240,count:16)
            for k in [i,i+7] {
                d[k] = samples.sample(240+(i == 6 ? 120 : 45),true,false)
                d[(k+2)%14] = samples.sample(315,false,true)
            }
            d[14] = samples.sample(435,false,true)
            d[15] = samples.sample(300+(i == 6 ? 120 : 45),true,false)
            return d
        }
        let r = try #require(Fit.estimate(data,tolerance:30,cutoff:60).first)
        #expect(r.profile[14] == 360 && r.profile[15] == 300)
        #expect(r.inferred == [14,15])
        #expect(r.allowances[6] == .init(start:120,stop:75))
        var noisy = data
        noisy[0][0] = samples.sample(375,true,false)
        let fitted = try #require(Fit.estimate(noisy,tolerance:30,cutoff:60).first)
        #expect(fitted.allowances[0]?.start == 45)
        #expect(fitted.errors[0]?.contains(90) == true)
    }

    @Test func oneVaryingLegCannotSetFleetAllowance() throws {
        var all = [Fit.Series]()
        for value in [2280,2280,2160,2280,2280,2280] {
            var d = samples.uniform(300,count:4)
            d[0] = samples.sample(value,all.count != 1 && all.count != 2,false)
            all.append(d)
        }
        let r = try #require(Fit.estimate(all,tolerance:30,cutoff:60).first)
        #expect(r.profile.count == 3 && r.profile[0] == nil)
        #expect(r.allowances.isEmpty)
    }

    @Test func classLimitAndIsolatedMargins() {
        let data = (0..<6).flatMap { i in Array(repeating:samples.uniform(200+i*80),count:6) }
        let classes = Fit.estimate(data,tolerance:30,cutoff:60)
        #expect(classes.count <= 5 && classes.count >= 2)
        var margin = samples.uniform(200)
        margin[1] = samples.sample(800)
        let result = Fit.estimate([margin,margin,samples.uniform(200),samples.uniform(200)],tolerance:30,cutoff:60)
        #expect(result.count == 1)
    }
}

extension FinalRulerTests {
    @Test func negativeContrastIsNotAnAllowance() {
        let data = [0:samples.sample(195,true,false),1:samples.sample(275,true,true)]
        let result = Fit.estimatePair(data,controls:[0:200,1:200],policy:.init())
        #expect(result.boundary)
        #expect(!result.pair.known)
    }
}
