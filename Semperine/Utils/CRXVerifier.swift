// Licensed under GPL-3.0. See LICENSE.
//
//  CRXVerifier.swift
//
//  Checks a Chrome or Edge extension package (CRX3) before it is unpacked. The package carries
//  the publisher's public key and a signature over its contents; an extension's ID is the hash
//  of that key. A package is accepted only when a signature made with the key that produces the
//  expected ID verifies over the archive. HTTPS to the store was the only check before this.
//

import CryptoKit
import Foundation
import Security

enum CRXVerifier {
    /// The ZIP archive inside `crx`, or nil when the package is not a CRX3 signed by the key
    /// that `expectedID` is derived from.
    /// Pass nil for a package picked from disk, where there is no ID to expect: it must still be
    /// signed by the key its own ID comes from, so it cannot have been altered since it was made.
    static func archive(from crx: Data, expectedID: String?) -> Data? {
        let bytes = [UInt8](crx)
        // "Cr24", version 3, header length: twelve bytes, little endian.
        guard bytes.count > 12, Array(bytes[0..<4]) == [0x43, 0x72, 0x32, 0x34],
              uint32(bytes, at: 4) == 3 else { return nil }
        let headerSize = Int(uint32(bytes, at: 8))
        guard headerSize > 0, headerSize < 1 << 20, 12 + headerSize < bytes.count else { return nil }
        let header = Array(bytes[12..<12 + headerSize])
        let archive = Array(bytes[(12 + headerSize)...])

        var rsaProofs: [(key: [UInt8], signature: [UInt8])] = []
        var ecdsaProofs: [(key: [UInt8], signature: [UInt8])] = []
        var signedHeader: [UInt8]?
        guard let fields = fields(in: header) else { return nil }
        for field in fields {
            switch field.number {
            case 2: if let proof = proof(in: field.value) { rsaProofs.append(proof) }
            case 3: if let proof = proof(in: field.value) { ecdsaProofs.append(proof) }
            case 10000: signedHeader = field.value
            default: break
            }
        }
        guard let signedHeader, let signedFields = self.fields(in: signedHeader),
              let crxID = signedFields.first(where: { $0.number == 1 })?.value, crxID.count == 16,
              expectedID.map({ identifier(from: crxID) == $0.lowercased() }) ?? true else { return nil }

        // What every signature covers.
        var signed = Array("CRX3 SignedData".utf8) + [0]
        signed += littleEndian(UInt32(signedHeader.count))
        signed += signedHeader
        signed += archive
        let message = Data(signed)

        // The proof that matters is the one whose key hashes to the extension's ID.
        let candidates = rsaProofs.map { ($0, true) } + ecdsaProofs.map { ($0, false) }
        for (proof, isRSA) in candidates {
            guard Array(SHA256.hash(data: Data(proof.key)).prefix(16)) == crxID,
                  let key = publicKey(fromSPKI: proof.key, isRSA: isRSA) else { continue }
            let algorithm: SecKeyAlgorithm = isRSA ? .rsaSignatureMessagePKCS1v15SHA256 : .ecdsaSignatureMessageX962SHA256
            if SecKeyVerifySignature(key, algorithm, message as CFData, Data(proof.signature) as CFData, nil) {
                return Data(archive)
            }
        }
        return nil
    }

    /// An extension ID from the first sixteen bytes of its key's hash: each half-byte as a to p.
    static func identifier(from hash: [UInt8]) -> String {
        let letters = Array("abcdefghijklmnop")
        return String(hash.flatMap { [letters[Int($0 >> 4)], letters[Int($0 & 0x0f)]] })
    }

    // MARK: - Protobuf, as much as a CRX header needs

    private struct Field {
        let number: Int
        let value: [UInt8]
    }

    /// The length-delimited fields of a message. Other wire types are skipped; nil on bad input.
    private static func fields(in message: [UInt8]) -> [Field]? {
        var fields: [Field] = []
        var index = 0
        while index < message.count {
            guard let key = varint(message, &index) else { return nil }
            let number = Int(key >> 3)
            switch key & 7 {
            case 0: guard varint(message, &index) != nil else { return nil }
            case 1: index += 8
            case 5: index += 4
            case 2:
                guard let length = varint(message, &index), length <= UInt64(message.count - index) else { return nil }
                fields.append(Field(number: number, value: Array(message[index..<index + Int(length)])))
                index += Int(length)
            default: return nil
            }
            guard index <= message.count else { return nil }
        }
        return fields
    }

    private static func proof(in message: [UInt8]) -> (key: [UInt8], signature: [UInt8])? {
        guard let fields = fields(in: message),
              let key = fields.first(where: { $0.number == 1 })?.value,
              let signature = fields.first(where: { $0.number == 2 })?.value else { return nil }
        return (key, signature)
    }

    private static func varint(_ bytes: [UInt8], _ index: inout Int) -> UInt64? {
        var value: UInt64 = 0
        var shift: UInt64 = 0
        while index < bytes.count, shift < 64 {
            let byte = bytes[index]
            index += 1
            value |= UInt64(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return value }
            shift += 7
        }
        return nil
    }

    private static func uint32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
    }

    private static func littleEndian(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xff), UInt8(value >> 8 & 0xff), UInt8(value >> 16 & 0xff), UInt8(value >> 24 & 0xff)]
    }

    // MARK: - Keys

    /// A SecKey from an X.509 SubjectPublicKeyInfo. Security wants the key itself: the contents
    /// of the BIT STRING at the end of that structure, for RSA and for elliptic curve alike.
    private static func publicKey(fromSPKI spki: [UInt8], isRSA: Bool) -> SecKey? {
        var index = 0
        guard let outer = der(spki, &index, tag: 0x30) else { return nil }          // SubjectPublicKeyInfo
        var inner = 0
        guard der(outer, &inner, tag: 0x30) != nil,                                // AlgorithmIdentifier
              let bits = der(outer, &inner, tag: 0x03), bits.first == 0 else { return nil }   // no unused bits
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: isRSA ? kSecAttrKeyTypeRSA : kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
        ]
        return SecKeyCreateWithData(Data(bits.dropFirst()) as CFData, attributes as CFDictionary, nil)
    }

    /// The contents of the DER element at `index` when it has `tag`; moves `index` past it.
    private static func der(_ bytes: [UInt8], _ index: inout Int, tag: UInt8) -> [UInt8]? {
        guard index + 2 <= bytes.count, bytes[index] == tag else { return nil }
        var length = Int(bytes[index + 1])
        var start = index + 2
        if length & 0x80 != 0 {
            let count = length & 0x7f
            guard count >= 1, count <= 4, start + count <= bytes.count else { return nil }
            length = bytes[start..<start + count].reduce(0) { $0 << 8 | Int($1) }
            start += count
        }
        guard length >= 0, start + length <= bytes.count else { return nil }
        index = start + length
        return Array(bytes[start..<start + length])
    }
}
