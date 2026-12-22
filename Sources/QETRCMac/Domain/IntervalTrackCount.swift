import Foundation

extension Station {
    // Qt stores only "preceding interval is single track". Keep the exact
    // higher count in the extensible payload, never as a second boolean.
    private static let extraTracksKey = "qetrc_mac_prev_main_tracks"

    var previousTrackCount: Int? {
        get {
            guard let prevSingle else { return nil }
            if prevSingle { return 1 }
            if let n = preservedPayload[Self.extraTracksKey] as? Int, n >= 3 { return n }
            return 2
        }
        set {
            prevSingle = newValue.map { $0 == 1 }
            if let count = newValue, count >= 3 {
                preservedPayload[Self.extraTracksKey] = count
            } else {
                preservedPayload.removeValue(forKey: Self.extraTracksKey)
            }
            if newValue == nil { preservedPayload.removeValue(forKey: "prevSingle") }
        }
    }
}

extension DiagramWorkspace {
    /// A nil endpoint means apply to every interval on the active railway.
    @discardableResult
    func setMainTracks(_ count: Int?, endingAt endpoint: Int? = nil) -> Bool {
        guard count.map({ (1...6).contains($0) }) ?? true,
              document.railways.indices.contains(activeRailwayIndex) else { return false }
        let index = activeRailwayIndex
        let stations = document.railways[index].stations
        let changed = stations.indices.dropFirst().filter {
            (endpoint == nil || endpoint == $0) && stations[$0].previousTrackCount != count
        }
        guard !changed.isEmpty else { return false }
        let committed = session.performTransaction(.init("设置区间正线数")) { candidate in
            for i in changed { candidate.railways[index].stations[i].previousTrackCount = count }
            return .changed
        }
        if committed { status = "已更新 \(changed.count) 个区间的正线数" }
        return committed
    }
}
