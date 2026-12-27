import Foundation
import Security

/// Apple ID 自签通道所需的本机密码学原语。
///
/// - 密钥生成与 CSR 签名用 iOS 系统 `Security.framework`；
/// - PKCS#12 打包因 iOS 无 `SecItemExport`，走 `WYP12Packer`（工程内 OpenSSL）。
/// 私钥仅在内存中处理，不写入系统钥匙串。
enum AppleCryptoError: LocalizedError {
    case keyGeneration(OSStatus)
    case externalRepresentation(OSStatus)
    case keyImport(OSStatus)
    case invalidPEM
    case invalidCertificate
    case p12PackFailed
    case csrSign(Error)

    var errorDescription: String? {
        switch self {
        case .keyGeneration(let s):
            return "RSA 密钥生成失败（OSStatus \(s)）"
        case .externalRepresentation(let s):
            return "密钥导出失败（OSStatus \(s)）"
        case .keyImport(let s):
            return "私钥重建失败（OSStatus \(s)）"
        case .invalidPEM:
            return "密钥 PEM 数据无效"
        case .invalidCertificate:
            return "苹果返回的证书 DER 无效"
        case .p12PackFailed:
            return "PKCS#12 打包失败（OpenSSL）"
        case .csrSign(let e):
            return "CSR 签名失败：\(e.localizedDescription)"
        }
    }
}

enum RSASigner {
    struct KeyPair {
        var privateKeyPEM: String
        var publicKeyPEM: String
    }

    // MARK: - 密钥对

    static func generateKeyPair() throws -> KeyPair {
        var error: Unmanaged<CFError>?
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: false
            ]
        ]
        guard let privateKey = SecKeyCreateRandomKey(attrs as CFDictionary, &error) else {
            throw AppleCryptoError.keyGeneration(Self.status(from: error))
        }

        guard let privDER = SecKeyCopyExternalRepresentation(privateKey, &error) as Data? else {
            throw AppleCryptoError.externalRepresentation(Self.status(from: error))
        }

        var publicPEM = ""
        if let publicKey = SecKeyCopyPublicKey(privateKey),
           let pubDER = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? {
            publicPEM = pem(pubDER, header: "RSA PUBLIC KEY")
        }

        return KeyPair(
            privateKeyPEM: pem(privDER, header: "RSA PRIVATE KEY"),
            publicKeyPEM: publicPEM
        )
    }

    // MARK: - CSR（PKCS#10）

    static func makeCSR(keyPair: KeyPair, commonName: String) throws -> String {
        guard let privDER = der(fromPEM: keyPair.privateKeyPEM) else {
            throw AppleCryptoError.invalidPEM
        }

        var error: Unmanaged<CFError>?
        let keyAttrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        guard let privateKey = SecKeyCreateWithData(
            privDER as CFData, keyAttrs as CFDictionary, &error
        ) else {
            throw AppleCryptoError.keyImport(Self.status(from: error))
        }

        guard let publicKey = SecKeyCopyPublicKey(privateKey),
              let pubDER = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw AppleCryptoError.externalRepresentation(Self.status(from: error))
        }

        // Name: SEQUENCE { SET { SEQUENCE { OID(CN), UTF8String(commonName) } } }
        let cn = DER.sequence(
            DER.oid("2.5.4.3") + DER.utf8String(commonName)
        )
        let subject = DER.sequence(DER.set(cn))

        // AlgorithmIdentifier: rsaEncryption + NULL
        let rsaAlg = DER.sequence(DER.oid("1.2.840.113549.1.1.1") + DER.null())

        // SubjectPublicKeyInfo
        let spki = DER.sequence(
            rsaAlg + DER.bitString(pubDER)
        )

        // attributes [0] IMPLICIT Attributes（空集合）
        let attributes = DER.tlv(tag: 0xA0, content: Data())

        let certificationRequestInfo = DER.sequence(
            DER.integer(Data([0])) + subject + spki + attributes
        )

        guard let signature = SecKeyCreateSignature(
            privateKey,
            .rsaSignatureMessagePKCS1v15SHA256,
            certificationRequestInfo as CFData,
            &error
        ) as Data? else {
            if let cfError = error?.takeRetainedValue() {
                throw AppleCryptoError.csrSign(cfError as Error)
            }
            throw AppleCryptoError.csrSign(NSError(domain: "WYSign", code: -1))
        }

        // signatureAlgorithm = sha256WithRSAEncryption
        let sigAlg = DER.sequence(DER.oid("1.2.840.113549.1.1.11") + DER.null())

        let csr = DER.sequence(
            certificationRequestInfo + sigAlg + DER.bitString(signature)
        )
        return pem(csr, header: "CERTIFICATE REQUEST")
    }

    // MARK: - P12

    /// 用 OpenSSL 把私钥与苹果下发的证书合成带密码的 PKCS#12。
    static func packageP12(keyPair: KeyPair,
                           certificateDER: Data,
                           password: String) throws -> Data {
        guard let p12 = WYP12Packer.p12(withPrivateKeyPEM: keyPair.privateKeyPEM,
                                        certificateDER: certificateDER,
                                        password: password) else {
            throw AppleCryptoError.p12PackFailed
        }
        return p12
    }

    // MARK: - 工具

    private static func status(from error: Unmanaged<CFError>?) -> OSStatus {
        guard let error else { return -1 }
        let nsError = error.takeRetainedValue() as NSError
        return OSStatus(nsError.code)
    }

    private static func pem(_ der: Data, header: String) -> String {
        let b64 = der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return "-----BEGIN \(header)-----\n"
            + b64.trimmingCharacters(in: .newlines)
            + "\n-----END \(header)-----\n"
    }

    private static func der(fromPEM pem: String) -> Data? {
        let lines = pem
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") }
        return Data(base64Encoded: lines.joined())
    }
}

// MARK: - 极简 DER 编码

private enum DER {
    static func length(_ length: Int) -> Data {
        if length < 0x80 {
            return Data([UInt8(length)])
        }
        var bytes: [UInt8] = []
        var value = length
        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }

    static func tlv(tag: UInt8, content: Data) -> Data {
        Data([tag]) + length(content.count) + content
    }

    static func sequence(_ content: Data) -> Data { tlv(tag: 0x30, content: content) }
    static func set(_ content: Data) -> Data { tlv(tag: 0x31, content: content) }
    static func null() -> Data { Data([0x05, 0x00]) }

    static func integer(_ content: Data) -> Data {
        var body = content
        while body.count > 1 && body.first == 0 { body.removeFirst() }
        if let first = body.first, (first & 0x80) != 0 {
            body.insert(0, at: 0)
        }
        return tlv(tag: 0x02, content: body)
    }

    static func bitString(_ content: Data) -> Data {
        tlv(tag: 0x03, content: Data([0x00]) + content)
    }

    static func utf8String(_ value: String) -> Data {
        tlv(tag: 0x0C, content: Data(value.utf8))
    }

    static func oid(_ dotted: String) -> Data {
        let arcs = dotted.split(separator: ".").compactMap { Int($0) }
        guard arcs.count >= 2 else { return Data() }
        var body = Data()
        body.append(UInt8(arcs[0] * 40 + arcs[1]))
        for arc in arcs.dropFirst(2) {
            var value = arc
            var stack: [UInt8] = [UInt8(value & 0x7F)]
            value >>= 7
            while value > 0 {
                stack.append(UInt8((value & 0x7F) | 0x80))
                value >>= 7
            }
            body.append(contentsOf: stack.reversed())
        }
        return tlv(tag: 0x06, content: body)
    }
}
