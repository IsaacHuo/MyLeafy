import Foundation
import OSLog
import SwiftSoup

/// Only structural information may cross this diagnostic boundary.
nonisolated enum TimetableParsingDiagnostics {
    private static let logger = Logger(subsystem: "com.isaachuo.leafy", category: "TimetableParsing")

    static func stage(_ stage: String, semester: String) {
        let safeSemester = semester.range(of: #"^\d{4}-\d{4}-[12]$"#, options: .regularExpression) != nil
            ? semester : "unspecified"
        logger.notice("stage=\(stage, privacy: .public) semester=\(safeSemester, privacy: .public)")
    }

    static func failure(_ reason: String, table: Element, row: Int = -1, column: Int = -1) -> HTMLParserError {
        logger.error("rejected=\(reason, privacy: .public) row=\(row) column=\(column)")
        #if DEBUG
            if UserDefaults.standard.bool(forKey: "leafy.debug.allowTimetableDiagnostics") {
                do {
                    let snapshot: [String: Any] = [
                        "reason": reason, "row": row, "column": column,
                        "rows": try structure(of: table)
                    ]
                    let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                        .appendingPathComponent("leafy-timetable-diagnostics", isDirectory: true)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let data = try JSONSerialization.data(
                        withJSONObject: snapshot,
                        options: [.prettyPrinted, .sortedKeys]
                    )
                    try data.write(to: directory.appendingPathComponent("latest.json"), options: .atomic)
                } catch {
                    logger.error("Structural diagnostic could not be saved")
                }
            }
        #endif
        return .tableRowsUnparseable("课表")
    }

    static func structure(of table: Element) throws -> [[[String: Any]]] {
        try table.select("tr").array().map { row in
            try row.children().array().enumerated().map { index, cell -> [String: Any] in
                let text = try cell.text().trimmingCharacters(in: .whitespacesAndNewlines)
                let label: String
                if text.range(of: #"^[\s0-9一二三四五六日天星期周节、,，:：()（）\-–—至实验实习安排]*$"#,
                              options: .regularExpression) != nil, text.count <= 40,
                    text.range(of: #"\d{3,}"#, options: .regularExpression) == nil {
                    label = text
                } else {
                    label = text.isEmpty ? "" : "[redacted]"
                }
                let details = try cell.select(".kbcontent").array()
                return [
                    "column": index, "tag": cell.tagName(), "label": index == 0 || cell.tagName() == "th" ? label : "",
                    "colspan": safeSpan(try cell.attr("colspan")), "rowspan": safeSpan(try cell.attr("rowspan")),
                    "nonempty": !text.isEmpty, "detailCount": details.count,
                    "details": try details.map { block -> [String: Any] in
                        let weekTexts = try block.select("font[title]").array().filter {
                            try $0.attr("title").contains("周")
                        }.map { element in
                            let value = try element.text()
                            return value.count <= 100 && value.contains("周")
                                && value.range(of: #"\d{3,}"#, options: .regularExpression) == nil
                                && value.range(of: #"^[\s0-9周节第单双()（）,，、\-–—至]+$"#,
                                               options: .regularExpression) != nil
                                ? value : "[redacted]"
                        }
                        return ["nonempty": !(try block.text()).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                "weekTokens": weekTexts, "breakCount": try block.select("br").size(),
                                "separatorCount": try block.select("hr").size()]
                    }
                ]
            }
        }
    }

    private static func safeSpan(_ value: String) -> String {
        value.isEmpty ? "" : (Int(value).map(String.init) ?? "invalid")
    }
}
