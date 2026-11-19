import Foundation
import SwiftUI
import CoreFoundation

enum TRFExchange {
    enum Error: LocalizedError { case invalidHeader
        var errorDescription: String? { "TRF 文件头无效。" }
    }

    /// Imports the ETRC 3.x single-train `.trf` layout used by qETRC:
    /// header, origin, destination, then station/arrival/departure rows.
    static func decode(_ data: Data, fallbackName: String) throws -> Train {
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gb18030) else { throw Error.invalidHeader }
        let lines = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard lines.count >= 3 else { throw Error.invalidHeader }
        let header = csv(lines[0]); guard header.count >= 4 else { throw Error.invalidHeader }
        let number = header[1].isEmpty ? fallbackName : header[1]
        let origin = lines[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let destination = lines[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let stops = try lines.dropFirst(3).map { line -> TimetableStop in
            let row = csv(line); guard row.count >= 3, let arrival = QETRCFileDecoder.clockParts(row[1]), let departure = QETRCFileDecoder.clockParts(row[2]) else { throw Error.invalidHeader }
            return TimetableStop(station: row[0], arrival: arrival.minutes, departure: departure.minutes,
                                 arrivalSecond: arrival.second, departureSecond: departure.second,
                                 business: row.count <= 3 || row[3].lowercased() == "true",
                                 track: row.count > 5 ? row[5] : "")
        }
        return Train(number: number, downNumber: header[2], upNumber: header[3],
                     category: "未分类", origin: origin, destination: destination, color: .accentColor, stops: stops)
    }

    private static func csv(_ line: String) -> [String] { line.split(separator: ",", omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } }
}
