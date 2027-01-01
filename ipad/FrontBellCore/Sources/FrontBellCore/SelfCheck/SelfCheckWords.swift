import Foundation

/// The facts of a check in plain words, for the owner's screen.
public enum SelfCheckWords {
    /// One line for each fact, in the order the screen shows them.
    public static func lines(_ result: SelfCheckResult, timeZone: TimeZone) -> [String] {
        let report = result.report
        return [
            AppVersion(version: report.version, build: report.build).words,
            report.companies == 1 ? "1 company" : "\(report.companies) companies",
            withoutBell(result),
            report.pinSet ? "A PIN is set" : "No PIN is set",
            report.bellAccountSaved ? "A bell account is saved" : "No bell account is saved",
            report.waitingDetails ? "Visitor details are waiting to be sent" : "No visitor details are waiting",
            report.lastContact.map { "Last contact with the connected system: \(dateText($0, timeZone: timeZone))" }
                ?? "No contact with a connected system",
        ]
    }

    /// The companies a bell belongs to.
    public static func bellTitle(_ bell: SelfCheckReport.Bell, in result: SelfCheckResult) -> String {
        result.namesByBell[bell.id]?.joined(separator: ", ") ?? bell.id
    }

    public static func bellLine(_ bell: SelfCheckReport.Bell) -> String {
        let source = bell.source == .own ? "Own bell" : "Bell from the connected system"
        let time = bell.milliseconds == 1 ? "1 millisecond" : "\(bell.milliseconds) milliseconds"
        return bell.answered ? "\(source). It answered in \(time)." : "\(source). It did not answer after \(time)."
    }

    private static func withoutBell(_ result: SelfCheckResult) -> String {
        if result.report.companies == 0 { return "No companies are set up yet" }
        if result.namesWithoutBell.isEmpty { return "Every company has a bell" }
        return "No bell: \(result.namesWithoutBell.joined(separator: ", "))"
    }

    private static func dateText(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.amSymbol = "am"
        formatter.pmSymbol = "pm"
        formatter.dateFormat = "d MMMM yyyy 'at' h:mma"
        return formatter.string(from: date)
    }
}
