import Foundation

/// Frozen Qt scene-counter semantics, distinct from the S4 all-binding analysis
/// projection. Does not change passenger fields, types or authoritative binding.
enum DiagramCounterProjection {
    static func passengers(in document:DiagramDocument) -> [UUID:Bool] {
        let rules=document.typeRules.isEmpty && document.typeConfigSource == nil ? QETRCTypeConfigCompatibility.builtinRules : document.typeRules
        return passengers(trains:document.trains,rules:rules)
    }
    static func passengers(trains:[Train],rules:[TrainTypeRule]) -> [UUID:Bool] {
        let types=Dictionary(rules.map { ($0.category,$0.passenger) },uniquingKeysWith:{ _,last in last })
        return Dictionary(uniqueKeysWithValues:trains.map { train in
            if let value = train.letterPassengerOverride { return (train.id, value) }
            let value:Bool
            switch train.passenger {
            // Frozen Train::getIsPassenger returns true even in its False case.
            case 0,2:value=true
            case 1:
                let name=train.category.isEmpty ? (rules.first { $0.matches(train.number) }?.category ?? "其他_") : train.category
                value=types[name] ?? false
            default:value=false
            }
            return (train.id,value)
        })
    }
}
