import Foundation

/// Bridges the read-only fitted profile to the existing ruler scheduler. A
/// directed leg with no measurements stays absent; an unknown allowance is
/// never silently substituted with zero.
struct PaintRulerOption: Identifiable {
    let id: UUID
    let name: String
    let stored: Ruler?
    let fitted: SidebarRuler?
    let allowances: [Bool: SpeedRulerFit.Allowance]

    init(stored: Ruler) {
        id=stored.id; name=stored.name; self.stored=stored; fitted=nil; allowances=[:]
    }
    init(fitted: SidebarRuler, allowances: [Bool:SpeedRulerFit.Allowance]) {
        id=fitted.id; name=fitted.name; stored=nil; self.fitted=fitted; self.allowances=allowances
    }
    var label: String { (stored == nil ? "拟合 · " : "文件 · ") + name }
    func supports(_ down: Bool) -> Bool {
        fitted?.seconds.keys.contains(where:{$0.isDown == down}) ?? false
    }
    func missing(on railway: Railway, path: [Int]) -> [String] {
        guard let fitted else {return []}
        return zip(path,path.dropFirst()).compactMap { a,b in
            fitted.seconds[RailwayLeg(from:a,to:b)] == nil ? railway.stations[a].name+" → "+railway.stations[b].name : nil
        }
    }
    // Existing traffic may run in the opposite direction. Manual overrides
    // belong only to the proposed direction; missing reverse evidence stays absent.
    func jointRuler(on rail:Railway,direction:Bool,start:Int?=nil,stop:Int?=nil)->Ruler? {
        guard var ruler=materialize(on:rail,direction:direction,start:start,stop:stop) else{return nil}
        if fitted != nil,let reverse=materialize(on:rail,direction:!direction) {
            ruler.intervals.append(contentsOf:reverse.intervals)
        }
        return ruler
    }
    func materialize(on railway: Railway, direction: Bool? = nil, start: Int? = nil, stop: Int? = nil) -> Ruler? {
        if let stored {return stored}
        guard let fitted else{return nil}
        var nodes:[RulerInterval]=[]
        for down in [true,false] where (direction == nil || direction == down) && supports(down) {
            let a=direction == nil ? allowances[down]?.start : start ?? allowances[down]?.start
            let b=direction == nil ? allowances[down]?.stop : stop ?? allowances[down]?.stop
            guard let a,let b,(0...Int(Int32.max)).contains(a),(0...Int(Int32.max)).contains(b) else{return nil}
            let legs=RailwayLeg.chain(railway.stations,down:down)
            for leg in legs {
                guard let seconds=fitted.seconds[leg],seconds>0,seconds<=Int32.max else{continue}
                nodes.append(.init(from:railway.stations[leg.from].name,to:railway.stations[leg.to].name,runtime:seconds,startAllowance:a,stopAllowance:b))
            }
        }
        guard !nodes.isEmpty else{return nil}
        return Ruler(name:"拟合 · "+name,intervals:nodes,different:true)
    }
}

extension DiagramWorkspace {
    func paintRulerOptions(on railway: Railway) -> [PaintRulerOption] {
        let stored=railway.rulers.map(PaintRulerOption.init(stored:))
        guard let study=windowState.currentRulerStudy(railwayID:railway.id,documentID:session.documentID,revision:session.revision) else{return stored}
        return stored+study.rulers.map {PaintRulerOption(fitted:$0,allowances:study.paintAllowances[$0.id] ?? [:])}
    }

    /// Explicit user action, one undoable transaction. Never overwrites existing
    /// names or creates timings for missing legs; file Save remains separate.
    @discardableResult
    func persistFittedPaintRulers(on railway: Railway) -> Bool {
        let candidates=paintRulerOptions(on:railway).filter{$0.fitted != nil}.compactMap{$0.materialize(on:railway)}
        guard !candidates.isEmpty else{status="没有起停附加均已知的拟合标尺；请在自动排图中指定附加。";return false}
        let changed=session.performTransaction(.init("生成拟合排图标尺")) { doc in
            guard let i=doc.railways.firstIndex(where:{$0.id==railway.id}) else{return .unchanged}
            var used=Set(doc.railways[i].rulers.map(\.name))
            for var ruler in candidates {
                let base=ruler.name
                var n=2
                while used.contains(ruler.name) {ruler.name=base+" (\(n))";n+=1}
                used.insert(ruler.name);doc.railways[i].rulers.append(ruler)
            }
            return .changed
        }
        if changed {status="已生成 \(candidates.count) 套排图标尺；缺测区间保留为空，尚未保存。"}
        return changed
    }
}
