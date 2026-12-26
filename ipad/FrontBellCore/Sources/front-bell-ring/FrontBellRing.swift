import Foundation
import FrontBellCore

#if os(macOS)
import Darwin
#endif

@main
struct FrontBellRing {
    static func main() async {
        do {
            try await run(arguments: Array(CommandLine.arguments.dropFirst()))
        } catch let error as TapoBellError {
            print("Error: \(error.errorDescription ?? "The bell could not be used.")")
            exit(1)
        } catch {
            print("Error: the bell could not be used.")
            exit(1)
        }
    }

    static func run(arguments: [String]) async throws {
        let command = Command(arguments: arguments)
        if command.help {
            print(usage)
            return
        }

        let email = try prompt("Tapo account email: ")
        let password = try promptHidden("Tapo account password: ")
        let account = TapoAccount(email: email, password: password)

        // Everything is in memory: this tool saves nothing.
        let storage = InMemoryKeyStorage()
        let finder = BellFinder(account: account, keyStorage: storage)

        switch command.action {
        case .list:
            let bells = try await finder.discover()
            if bells.isEmpty {
                print("No H100 bells found on this network.")
                return
            }
            for bell in bells {
                let name = await bell.name
                let id = await bell.id
                let model = await bell.model
                let firmware = await bell.firmware
                let signal = await bell.signal
                let ringing = await bell.isRinging
                let sounds = await bell.sounds
                print("\(name) — \(model), firmware \(firmware), signal \(signal), \(sounds.count) sounds\(ringing ? ", ringing now" : "")")
                print("  id \(id)")
                print("  address \(bell.address)")
            }
        case let .ring(name, settings, timeout):
            let bells = try await finder.discover()
            var matches: [TapoBell] = []
            for bell in bells {
                let bellName = await bell.name
                let bellID = await bell.id
                if bellName.caseInsensitiveCompare(name) == .orderedSame
                    || bellID == name
                {
                    matches.append(bell)
                }
            }
            guard !matches.isEmpty else {
                print("No bell named \(name) was found on this network.")
                exit(1)
            }
            guard matches.count == 1 else {
                print("More than one bell is named \(name). Use the bell's id instead.")
                exit(1)
            }
            let bell = matches[0]
            let bellID = await bell.id
            let bellName = await bell.name
            let ringer = TapoRinger(
                account: account, finder: finder, settings: settings)
            let outcome = await ringer.ring(bellID: bellID, timeout: timeout)
            switch outcome {
            case .rang:
                print("Rang \(bellName).")
            case .failed:
                print("The bell did not ring.")
                exit(1)
            case .none:
                print("No ring was attempted.")
                exit(1)
            }
        }
    }

    static var usage: String {
        """
        front-bell-ring — test a real Tapo H100 bell on this network

        Usage:
          front-bell-ring list
          front-bell-ring ring <name-or-id> [--sound <sound>] [--volume mute|low|normal|high] [--seconds <n>] [--timeout <seconds>]

        The account is asked for in the terminal and is never saved.
        """
    }

    static func prompt(_ text: String) throws -> String {
        FileHandle.standardError.write(Data(text.utf8))
        guard let line = readLine() else { throw CLIError.missingInput }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CLIError.missingInput }
        return trimmed
    }

    static func promptHidden(_ text: String) throws -> String {
        #if os(macOS)
        guard let raw = getpass(text) else { throw CLIError.missingInput }
        let password = String(cString: raw)
        guard !password.isEmpty else { throw CLIError.missingInput }
        return password
        #else
        return try prompt(text)
        #endif
    }
}

private enum CLIError: Error {
    case missingInput
    case badArgument(String)
}

private struct Command {
    enum Action {
        case list
        case ring(name: String, settings: TapoRinger.RingSettings, timeout: Duration)
    }

    let action: Action
    let help: Bool

    init(arguments: [String]) {
        var args = arguments
        if args.contains("--help") || args.contains("-h") {
            help = true
            action = .list
            return
        }
        help = false
        if args.isEmpty || args.first == "list" {
            action = .list
            return
        }
        if args.first == "ring" {
            args.removeFirst()
            guard let name = args.first, !name.hasPrefix("--") else {
                fputs("Missing bell name.\n", stderr)
                exit(2)
            }
            args.removeFirst()
            var settings = TapoRinger.RingSettings()
            var timeout = Duration.seconds(5)
            while let flag = args.first {
                args.removeFirst()
                func value() -> String {
                    guard let next = args.first else {
                        fputs("Missing value for \(flag).\n", stderr)
                        exit(2)
                    }
                    args.removeFirst()
                    return next
                }
                switch flag {
                case "--sound":
                    settings.sound = value()
                case "--volume":
                    let text = value().lowercased()
                    guard let volume = TapoVolume(rawValue: text) else {
                        fputs("Volume must be mute, low, normal or high.\n", stderr)
                        exit(2)
                    }
                    settings.volume = volume
                case "--seconds":
                    let text = value()
                    guard let seconds = Int(text), (1...60).contains(seconds) else {
                        fputs("Seconds must be 1 to 60.\n", stderr)
                        exit(2)
                    }
                    settings.seconds = seconds
                case "--timeout":
                    let text = value()
                    guard let seconds = Double(text), seconds > 0 else {
                        fputs("Timeout must be more than zero.\n", stderr)
                        exit(2)
                    }
                    timeout = .milliseconds(Int64(seconds * 1000))
                default:
                    fputs("Unknown option \(flag).\n", stderr)
                    exit(2)
                }
            }
            action = .ring(name: name, settings: settings, timeout: timeout)
            return
        }
        fputs("Unknown command \(args[0]). Use --help.\n", stderr)
        exit(2)
    }
}
