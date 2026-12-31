import Foundation
import Darwin

/// A narrow checked writer for the official CpModelProto JSON format. Model
/// variables remain integer seconds; geometric constants are accounted for by
/// integer rounding of each inequality, not by quantizing train times.
struct CPSATExpression {
    var vars:[Int:Int64]=[:]
    var constant:Int64=0
    var low:Int64=0
    var high:Int64=0
    init(_ number:Int64) {constant=number;low=number;high=number}
    init(variable:Int,low:Int64,high:Int64) {vars=[variable:1];self.low=low;self.high=high}
    static func +(a:Self,b:Self)->Self {
        var r=a;for(k,v) in b.vars {r.vars[k,default:0]+=v;if r.vars[k]==0 {r.vars.removeValue(forKey:k)}}
        r.constant+=b.constant;r.low+=b.low;r.high+=b.high;return r
    }
    static func -(a:Self,b:Self)->Self {a+b.scaled(-1)}
    func scaled(_ c:Int64)->Self {
        var r=self;r.vars=vars.mapValues{$0*c}.filter{$0.value != 0};r.constant*=c
        r.low=min(low*c,high*c);r.high=max(low*c,high*c);return r
    }
    var proto:[String:Any] {let terms=vars.sorted{$0.key<$1.key};return ["vars":terms.map(\.key),"coeffs":terms.map{String($0.value)},"offset":String(constant)]}
}
struct CPSATModel {
    private(set) var variables=[[String:Any]](), constraints=[[String:Any]]()
    private var objective=CPSATExpression(0)
    mutating func variable(_ name:String,_ low:Int64,_ high:Int64)->CPSATExpression {
        let i=variables.count;variables.append(["name":name,"domain":[String(low),String(high)]])
        return .init(variable:i,low:low,high:high)
    }
    mutating func boolean(_ name:String)->Int {let v=variable(name,0,1);return v.vars.keys.first!}
    static func neg(_ b:Int)->Int {-b-1}
    func boolExpr(_ b:Int)->CPSATExpression {.init(variable:b,low:0,high:1)}
    mutating func impossible(_ enforce:[Int]=[]) {append(["bool_or":["literals":[Int]()] as [String:Any]],enforce)}
    mutating func append(_ body:[String:Any],_ enforce:[Int]) {var r=body;if !enforce.isEmpty{r["enforcement_literal"]=enforce};constraints.append(r)}
    mutating func bound(_ x:CPSATExpression,low:Int64?=nil,high:Int64?=nil,enforce:[Int]=[]) {
        if low.map({x.high < $0})==true || high.map({x.low > $0})==true {impossible(enforce);return}
        if low.map({x.low >= $0}) != false && high.map({x.high <= $0}) != false {return}
        let terms=x.vars.sorted{$0.key<$1.key}
        let l=low.map{$0-x.constant} ?? Int64.min/4,h=high.map{$0-x.constant} ?? Int64.max/4
        append(["linear":["vars":terms.map(\.key),"coeffs":terms.map{String($0.value)},"domain":[String(l),String(h)]] as [String:Any]],enforce)
    }
    mutating func equal(_ a:CPSATExpression,_ b:CPSATExpression,enforce:[Int]=[]) {bound(a-b,low:0,high:0,enforce:enforce)}
    mutating func abs(_ x:CPSATExpression,name:String)->CPSATExpression {
        let y=variable(name,0,max(Swift.abs(x.low),Swift.abs(x.high)))
        append(["lin_max":["target":y.proto,"exprs":[x.proto,x.scaled(-1).proto]]],[]);return y
    }
    mutating func minimize(_ x:CPSATExpression) {objective=x}
    func accepts(_ values:[String])->Bool {
        guard variables.count==values.count else{return false}
        for (variable,text) in zip(variables,values) {
            guard let bounds=variable["domain"] as? [String],bounds.count==2,
                let l=Int64(bounds[0]),let h=Int64(bounds[1]),let v=Int64(text),v>=l,v<=h else{return false}
        }
        return true
    }
    func data()throws->Data {
        let terms=objective.vars.sorted{$0.key<$1.key}
        let o:[String:Any]=["vars":terms.map(\.key),"coeffs":terms.map{String($0.value)},"offset":Double(objective.constant),"scaling_factor":1.0]
        return try JSONSerialization.data(withJSONObject:["variables":variables,"constraints":constraints,"objective":o])
    }
}

/// The solver executable is bundled with the application. Tests may specify a
/// verified explicit executable. No process launches a shell or invokes a Python
/// solver; lack of the helper is a visible failure, not a heuristic fallback.
enum CPSATProcess {
    struct Response:Decodable {let status:String;let objective:Double?;let best_bound:Double?;let wall_seconds:Double?;let values:[String];let detail:String?;var first_seconds:Double?;var first_objective:Double?;var stop_reason:String?}
    enum Failure:Error,LocalizedError {case unavailable,invalid(String),timeout,cancelled
        var errorDescription:String? {switch self {case .unavailable:return "CP-SAT 求解组件未安装。";case .invalid(let s):return "CP-SAT 求解组件返回错误：\(s)";case .timeout:return "CP-SAT 求解组件超过时限。";case .cancelled:return "已取消。"}}
    }
    static func helper()->URL? {
        let override=ProcessInfo.processInfo.environment["QETRC_CPSAT_HELPER"].map{URL(fileURLWithPath:$0)}
        let url=override ?? Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/qetrc-cpsat-helper")
        return FileManager.default.isExecutableFile(atPath:url.path) ? url:nil
    }
    static func solve(_ model:CPSATModel,seconds:Double,budget:PaintSearchBudget,firstOnly:Bool,expired: () -> Bool = {false}, onSolution: ((Response)->Void)? = nil)throws->Response {
        guard let exe=helper() else{throw Failure.unavailable}
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("qetrc-cpsat-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:dir)}
        let modelFile=dir.appendingPathComponent("model.json"),output=dir.appendingPathComponent("result.json"),error=dir.appendingPathComponent("error.txt")
        try Task.checkCancellation();try model.data().write(to:modelFile);_ = FileManager.default.createFile(atPath:output.path,contents:nil);_ = FileManager.default.createFile(atPath:error.path,contents:nil)
        let out=try FileHandle(forWritingTo:output),err=try FileHandle(forWritingTo:error);defer{try? out.close();try? err.close()}
        let available = budget.remaining()
        guard available > 0 else {throw Failure.timeout}
        let slice = min(seconds, available * 0.95)
        let process=Process();process.executableURL=exe;process.arguments=["--model",modelFile.path,"--time",slice.isInfinite ? "unlimited" : String(slice),"--workers","4"] + (firstOnly ? ["--first","yes"] : []);process.standardOutput=out;process.standardError=err
        let mailbox = dir.appendingPathComponent("incumbent.json")
        if onSolution != nil {
            var environment = ProcessInfo.processInfo.environment
            environment["QETRC_INCUMBENT_FILE"] = mailbox.path
            process.environment = environment
        }
        var lastFile: UInt64?
        var nextPoll = ContinuousClock.now
        try Task.checkCancellation();guard budget.remaining()>0 else{throw Failure.timeout};try process.run()
        while process.isRunning {
            if Task.isCancelled || expired() || budget.remaining()==0 {
                process.terminate();let stop=ContinuousClock.now.advanced(by:.seconds(1))
                while process.isRunning && ContinuousClock.now<stop {Thread.sleep(forTimeInterval:0.025)}
                if process.isRunning {kill(process.processIdentifier,SIGKILL)}
                process.waitUntilExit();throw Task.isCancelled ? Failure.cancelled:Failure.timeout
            }
            if let onSolution, ContinuousClock.now >= nextPoll {
                // The helper replaces the file atomically. Avoid rereading large
                // vectors while the incumbent stays unchanged.
                if let attrs = try? FileManager.default.attributesOfItem(atPath:mailbox.path),
                   let inode = attrs[.systemFileNumber] as? UInt64, inode != lastFile,
                   let data = try? Data(contentsOf:mailbox),
                   let candidate = try? JSONDecoder().decode(Response.self,from:data) {
                    lastFile=inode
                    onSolution(candidate)
                }
                nextPoll = ContinuousClock.now.advanced(by:.milliseconds(300))
            }
            Thread.sleep(forTimeInterval:0.025)
        }
        process.waitUntilExit();if process.terminationStatus != 0 {let text=(try? String(contentsOf:error,encoding:.utf8)) ?? "exit \(process.terminationStatus)";throw Failure.invalid(String(text.prefix(500)))}
        return try JSONDecoder().decode(Response.self,from:Data(contentsOf:output))
    }
}
