import Foundation
import CryptoKit
import Security

public enum SystemError: Error, Equatable, Sendable {
    case switchedOff, gone, invalid, tooMany(TimeInterval?), unavailable
}

public struct HTTPRequest: Sendable {
    public var url: URL
    public var method: String
    public var headers: [String: String]
    public var body: Data?
    public init(url: URL, method: String, headers: [String: String] = [:], body: Data? = nil) {
        self.url = url; self.method = method; self.headers = headers; self.body = body
    }
}
public struct HTTPReply: Sendable { public let status: Int; public let headers: [String: String]; public let body: Data }
public protocol HTTPTransport: Sendable { func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply }

public struct URLSessionTransport: HTTPTransport {
    public init() {}
    public func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        var r = URLRequest(url: request.url, timeoutInterval: timeout); r.httpMethod = request.method; r.httpBody = request.body
        request.headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await URLSession.shared.data(for: r)
        guard let h = response as? HTTPURLResponse, data.count <= 2 * 1024 * 1024 else { throw SystemError.unavailable }
        return HTTPReply(status: h.statusCode, headers: Dictionary(uniqueKeysWithValues: h.allHeaderFields.compactMap { k,v in guard let k = k as? String else { return nil }; return (k.lowercased(), String(describing: v)) }), body: data)
    }
}

public actor SystemClient: ConnectedSystem {
    private let root: URL; private let transport: any HTTPTransport; private var key: String?; private var etag: String?
    private let encoder: JSONEncoder; private let decoder: JSONDecoder
    public init(address: String, key: String? = nil, transport: any HTTPTransport = URLSessionTransport()) throws {
        guard let u = URLComponents(string: address), u.user == nil, u.password == nil, u.scheme?.lowercased() == "https", u.host != nil else { throw SystemError.invalid }
        var c = u; c.path = (c.path.hasSuffix("/") ? String(c.path.dropLast()) : c.path) + "/front-bell/v1"; c.query = nil; c.fragment = nil
        guard let root = c.url else { throw SystemError.invalid }; self.root = root; self.key = key; self.transport = transport
        encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
    }
    private func call<T: Decodable>(_ path: String, method: String, body: (any Encodable)? = nil, auth: Bool = true, extra: [String:String] = [:]) async throws -> (T?, HTTPReply) {
        guard let url = URL(string: path, relativeTo: root), url.host == root.host, url.scheme == "https" else { throw SystemError.invalid }
        var h = extra; h["Front-Bell-Guide"] = "1"; h["Accept"] = "application/json"
        if auth, let key { h["Authorization"] = "Bearer \(key)" }
        let data = try body.map { try encoder.encode(AnyEncodable($0)) }
        if data != nil { h["Content-Type"] = "application/json" }
        let reply: HTTPReply
        do { reply = try await transport.execute(HTTPRequest(url: url, method: method, headers: h, body: data), timeout: 10) } catch { throw SystemError.unavailable }
        switch reply.status { case 401: throw SystemError.switchedOff; case 410: throw SystemError.gone; case 422: throw SystemError.invalid; case 429: throw SystemError.tooMany(reply.headers["retry-after"].flatMap(TimeInterval.init)); case 404: throw SystemError.gone; case 200...299, 304: break; default: throw SystemError.unavailable }
        return (reply.body.isEmpty ? nil : try? decoder.decode(T.self, from: reply.body), reply)
    }
    public func send(ring: RingMessage, id: UUID) async throws -> RingAnswer { let (v, _) : (RingState?, HTTPReply) = try await call("rings/\(id.uuidString)", method:"PUT", body:ring); guard let v, let a = RingAnswer(rawValue:v.state) else { throw SystemError.invalid }; return a }
    public func answer(ringID: UUID) async throws -> RingAnswer { let (v, _) : (RingState?, HTTPReply) = try await call("rings/\(ringID.uuidString)", method:"GET"); guard let v, let a = RingAnswer(rawValue:v.state) else { throw SystemError.invalid }; return a }
    public func settings() async throws -> DoorSettings? { let (v, r):(DoorSettings?,HTTPReply) = try await call("settings", method:"GET", extra: etag.map { ["If-None-Match":$0] } ?? [:]); etag = r.headers["etag"] ?? etag; if r.status == 304 { return nil }; guard let v, valid(v) else { throw SystemError.invalid }; return v }
    public func startConnect() async throws -> ConnectStart { let (v,_):(ConnectStart?,HTTPReply) = try await call("connect",method:"POST",auth:false); guard let v else { throw SystemError.invalid }; if let u=v.approveURL, u.scheme?.lowercased() != "https" || u.host != root.host { throw SystemError.invalid }; return v }
    public func claim(_ token:String) async throws -> ConnectDone { let (v,_):(ConnectDone?,HTTPReply) = try await call("connect/claim",method:"POST",body:Claim(token:token),auth:false); guard let v else { throw SystemError.invalid }; return v }
    public func send(details:VisitorDetails,id:UUID) async throws { let _: (Empty?,HTTPReply) = try await call("details/\(id.uuidString)",method:"PUT",body:details) }
    public func health(_ health:HealthMessage) async throws { let _: (Empty?,HTTPReply) = try await call("health",method:"PUT",body:health) }
    public func forgetKey() { key = nil }
    private func valid(_ s:DoorSettings)->Bool { (1...80).contains(s.buildingName.count) && s.companies.count <= 300 && s.hours.allSatisfy { $0.from.range(of:"^([01][0-9]|2[0-3]):[0-5][0-9]$",options:.regularExpression) != nil && $0.to.range(of:"^(([01][0-9]|2[0-3]):[0-5][0-9]|24:00)$",options:.regularExpression) != nil } && (s.logoURL == nil || s.logoURL?.scheme?.lowercased() == "https") }
}
private struct AnyEncodable: Encodable { let encodeIt:(Encoder)throws->Void; init(_ value:Encodable){encodeIt=value.encode}; func encode(to e:Encoder)throws{try encodeIt(e)} }
private struct RingState:Decodable { let state:String }; private struct Empty:Decodable {}
private struct Claim:Encodable { let claim_token:String; init(token:String){claim_token=token} }
public struct ConnectStart:Decodable,Sendable { public let code:String; public let claimToken:String; public let expiresIn:Int; public let intervalSeconds:Int; public let approveURL:URL?; enum CodingKeys:String,CodingKey{case code,claimToken="claim_token",expiresIn="expires_in",intervalSeconds="interval_seconds",approveURL="approve_url"} }
public struct ConnectDone:Decodable,Sendable { public let deviceKey:String; public let doorName:String; enum CodingKeys:String,CodingKey{case deviceKey="device_key",doorName="door_name"} }
public struct HealthMessage:Encodable,Sendable { public let appVersion:String; public let waitingDetails:Int?; enum CodingKeys:String,CodingKey{case appVersion="app_version",waitingDetails="waiting_details"} }
