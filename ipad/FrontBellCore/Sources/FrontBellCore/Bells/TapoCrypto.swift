import Foundation
import CryptoKit
import CommonCrypto

enum TapoCrypto {
    static func sha1(_ data: Data) -> Data {
        Data(Insecure.SHA1.hash(data: data))
    }

    static func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    static func joined(_ parts: [Data]) -> Data {
        var result = Data()
        for part in parts { result.append(part) }
        return result
    }

    /// The only form of the Tapo account the login needs:
    /// SHA256(SHA1(email) || SHA1(password)), 32 bytes.
    static func authHash(email: String, password: String) -> Data {
        sha256(joined([sha1(Data(email.utf8)), sha1(Data(password.utf8))]))
    }

    static func randomBytes(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        var bytes = [UInt8]()
        bytes.reserveCapacity(count)
        for _ in 0..<count {
            bytes.append(UInt8.random(in: 0...255, using: &generator))
        }
        return Data(bytes)
    }

    /// Compares two short values without stopping at the first differing byte.
    static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        let left = [UInt8](lhs)
        let right = [UInt8](rhs)
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }

    static func sequenceBytes(_ sequence: Int32) -> Data {
        var value = UInt32(bitPattern: sequence).bigEndian
        return Swift.withUnsafeBytes(of: &value) { Data($0) }
    }
}

/// The device side of the KLAP cipher, computed from the same two seeds and
/// the account hash. Encrypts and decrypts one request or response at a time.
struct TapoCipher: Sendable {
    let key: Data
    let iv: Data
    let startSequence: Int32
    let signingKey: Data

    init(localSeed: Data, remoteSeed: Data, authHash: Data) {
        let localHash = TapoCrypto.joined([localSeed, remoteSeed, authHash])

        let keyHash = TapoCrypto.sha256(TapoCrypto.joined([Data("lsk".utf8), localHash]))
        key = Data(keyHash.prefix(16))

        let ivHash = TapoCrypto.sha256(TapoCrypto.joined([Data("iv".utf8), localHash]))
        iv = Data(ivHash.prefix(12))
        let hashBytes = [UInt8](ivHash)
        let sequenceBits = (UInt32(hashBytes[28]) << 24)
            | (UInt32(hashBytes[29]) << 16)
            | (UInt32(hashBytes[30]) << 8)
            | UInt32(hashBytes[31])
        startSequence = Int32(bitPattern: sequenceBits)

        let signingHash = TapoCrypto.sha256(TapoCrypto.joined([Data("ldk".utf8), localHash]))
        signingKey = Data(signingHash.prefix(28))
    }

    /// The first request of a session goes out under the sequence after the
    /// one the handshake derived.
    var firstSequence: Int32 { startSequence &+ 1 }

    func iv(for sequence: Int32) -> Data {
        TapoCrypto.joined([iv, TapoCrypto.sequenceBytes(sequence)])
    }

    func signature(sequence: Int32, ciphertext: Data) -> Data {
        TapoCrypto.sha256(
            TapoCrypto.joined([signingKey, TapoCrypto.sequenceBytes(sequence), ciphertext]))
    }

    func encrypt(_ plaintext: Data, sequence: Int32) throws -> Data {
        let ciphertext = try aes(plaintext, sequence: sequence, operation: CCOperation(kCCEncrypt))
        return TapoCrypto.joined([signature(sequence: sequence, ciphertext: ciphertext), ciphertext])
    }

    func decrypt(_ payload: Data, sequence: Int32) throws -> Data {
        guard payload.count > 32 else { throw TapoBellError.badAnswer }
        let bytes = [UInt8](payload)
        let receivedSignature = Data(bytes[0..<32])
        let ciphertext = Data(bytes[32...])
        guard ciphertext.count % kCCBlockSizeAES128 == 0 else { throw TapoBellError.badAnswer }

        let expected = signature(sequence: sequence, ciphertext: ciphertext)
        guard TapoCrypto.constantTimeEqual(receivedSignature, expected) else {
            throw TapoBellError.badAnswer
        }
        return try aes(ciphertext, sequence: sequence, operation: CCOperation(kCCDecrypt))
    }

    private func aes(_ input: Data, sequence: Int32, operation: CCOperation) throws -> Data {
        let keyBytes = [UInt8](key)
        let ivBytes = [UInt8](iv(for: sequence))
        var output = Data(count: input.count + kCCBlockSizeAES128)
        var outputLength = 0

        let status = output.withUnsafeMutableBytes { outputBuffer in
            input.withUnsafeBytes { inputBuffer in
                keyBytes.withUnsafeBytes { keyBuffer in
                    ivBytes.withUnsafeBytes { ivBuffer in
                        CCCrypt(
                            operation,
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuffer.baseAddress, keyBytes.count,
                            ivBuffer.baseAddress,
                            inputBuffer.baseAddress, input.count,
                            outputBuffer.baseAddress, outputBuffer.count,
                            &outputLength
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw TapoBellError.badAnswer }
        guard outputLength >= 0, outputLength <= output.count else { throw TapoBellError.badAnswer }
        output.removeSubrange(outputLength..<output.count)
        return output
    }
}
