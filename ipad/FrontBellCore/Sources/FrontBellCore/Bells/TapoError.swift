import Foundation

/// What can go wrong talking to a Tapo bell.
///
/// These are the only errors that leave this part of the app: they never carry
/// the account, a password field, or anything the bell sent that could contain
/// either.
public enum TapoBellError: Error, Equatable, Sendable {
    /// The bell did not accept the account.
    case wrongSignIn
    /// The bell's address did not answer at all.
    case notReachable
    /// The bell is in TPAP mode. Third-Party Compatibility is switched off.
    case locked
    /// The bell answered, and said no to the request.
    case refused
    /// The bell answered with something this app could not trust.
    case badAnswer
    /// The request may have reached the bell, but no answer came back.
    case noAnswer
    /// The bell no longer knows this session (ended, or the bell restarted).
    case sessionEnded
}

extension TapoBellError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .wrongSignIn:
            return "The bell did not accept the TP-Link account."
        case .notReachable:
            return "The bell could not be reached on this network."
        case .locked:
            return "The bell is locked. Turn on Third-Party Compatibility in the Tapo app, then try again."
        case .refused:
            return "The bell refused the request."
        case .badAnswer:
            return "The bell sent an answer this app could not trust."
        case .noAnswer:
            return "The bell did not answer."
        case .sessionEnded:
            return "The bell signed out this session."
        }
    }
}

/// The three volume steps the Tapo app offers, plus mute.
public enum TapoVolume: String, Sendable, Codable, CaseIterable, Equatable {
    case mute
    case low
    case normal
    case high
}
