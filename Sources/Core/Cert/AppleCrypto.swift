import Foundation
import Security

/// Apple ID 自签通道所需的本机密码学原语。
///
/// 纯 Security.framework 实现：RSA-2048 密钥、PKCS#10 CSR、PKCS#12 打包，
/// 不依赖 OpenSSL / zsign，因此不需要改动 CI 的链接配置。
/// 私钥仅在生成与打包 p12 期间短暂进入钥匙串，并在导出后立即删除。
enum AppleCryptoError: LocalizedError {
    case keyGeneration(OSStatus)
    case externalRepresentation(OSStatus)
    case keyImport(OSStatus)
    case identityNotFound(OSStatus)
    case p12Export(OSStatus)
    case invalidPEM
    case invalidCertificate
    case csrSign(Error)

    var errorDescription: String? {
        switch self {
        case .keyGeneration(let s):
            return "RSA 密钥生成失败（OSStatus \(s)）"
        case .externalRepresentation(let s):
            return "密钥导出失败（OSStatus \(s)）"
        case .keyImport(let s):
            return "私钥导入钥匙串失败（OSStatus \(s)）"
        case .identityNotFound(let s):
            return "未找到可导出的签名身份（OSStatus \(s)）"
        case .p12Export(let s):
            return "PKCS#12 打包失败（OSStatus \(s)）"
        case .invalidPEM:
            return "密钥 PEM 数据无效"
        case .invalidCertificate:
            return "苹果返回的证书 DER 无效"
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

    private static let keyTag = "com.wysign.app.appleid.rsakey"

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
            let status = (error?.takeRetainedValue() as NSError?)?.code ?? -1
            throw AppleCryptoError.keyGeneration(OSStatus(status))
        }

        guard let privDER = SecKeyCopyExternalRepresentation(privateKey, &error) as Data? else {
            let status = (error?.takeRetainedValue() as NSError?)?.code ?? -1
            throw AppleCryptoError.externalRepresentation(OSStatus(status))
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

        var importError: Unmanaged<CFError>?
        let keyAttrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        guard let privateKey = SecKeyCreateWithData(
            privDER as CFData, keyAttrs as CFDictionary, &importError
        ) else {
            let status = (importError?.takeRetainedValue() as NSError?)?.code ?? -1
            throw AppleCryptoError.keyImport(OSStatus(status))
        }

        guard let publicKey = SecKeyCopyPublicKey(privateKey),
              let pubDER = SecKeyCopyExternalRepresentation(publicKey, &importError) as Data? else {
            let status = (importError?.takeRetainedValue() as NSError?)?.code ?? -1
            throw AppleCryptoError.externalRepresentation(OSStatus(status))
        }

        // Name: SEQUENCE { SET { SEQUENCE { OID(CN), UTF8String(commonName) } } }
        let cn = DER.sequence(
            DER.oid("2.5.4.3") + DER.utf8String(commonName)
        )
        let subject = DER.sequence(DER.set(cn))

        // AlgorithmIdentifier: rsaEncryption + NULL
        let rsaAlg = DER.sequence(DER.oid("1.2.840.113549.1.1.1") + DER.null)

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
            &importError
        ) as Data? else {
            if let e = importError?.takeRetainedValue() {
                throw AppleCryptoError.csrSign(e)
            }
            throw AppleCryptoError.csrSign(NSError(domain: "WYSign", code: -1))
        }

        // signatureAlgorithm = sha256WithRSAEncryption
        let sigAlg = DER.sequence(DER.oid("1.2.840.113549.1.1.11") + DER.null)

        let csr = DER.sequence(
            certificationRequestInfo + sigAlg + DER.bitString(signature)
        )
        return pem(csr, header: "CERTIFICATE REQUEST")
    }

    // MARK: - P12

    /// 把私钥与苹果下发的证书合成带密码的 PKCS#12。
    /// 导入用固定 tag，导出后删除临时钥匙串项，避免反复申请堆积。
    static func packageP12(keyPair: KeyPair,
                           certificateDER: Data,
                           password: String) throws -> Data {
        guard let keyDER = der(fromPEM: keyPair.privateKeyPEM) else {
            throw AppleCryptoError.invalidPEM
        }
        guard let certificate = SecCertificateCreateWithData(nil, certificateDER as CFData) else {
            throw AppleCryptoError.invalidCertificate
        }

        let tag = Data(keyTag.utf8)

        // 清掉同 tag 的旧私钥
        let deleteKeyQuery: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tag
        ]
        SecItemDelete(deleteKeyQuery as CFDictionary)

        let addKey: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrApplicationTag as String: tag,
            kSecValueData as String: keyDER,
            kSecAttrIsPermanent as String: true,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let keyStatus = SecItemAdd(addKey as CFDictionary, nil)
        guard keyStatus == errSecSuccess || keyStatus == errSecDuplicateItem else {
            throw AppleCryptoError.keyImport(keyStatus)
        }

        let addCert: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: certificate
        ]
        // 证书重复导入可忽略，查询身份时系统会匹配到已有项。
        SecItemAdd(addCert as CFDictionary, nil)

        let identityQuery: [String: Any] = [
            kSecClass as String: kSecClassIdentity,
            kSecAttrApplicationTag as String: tag,
            kSecReturnRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var identityRef: CFTypeRef?
        let identityStatus = SecItemCopyMatching(identityQuery as CFDictionary, &identityRef)
        guard identityStatus == errSecSuccess, let ref = identityRef else {
            SecItemDelete(deleteKeyQuery as CFDictionary)
            throw AppleCryptoError.identityNotFound(identityStatus)
        }
        let identity = ref as! SecIdentity

        var exported: CFData?
        let options: [String: Any] = [kSecImportExportPassphrase as String: password]
        let exportStatus = SecItemExport(
            identity,
            .PKCS12,
            [],
            options as CFDictionary,
            &exported
        )

        // 导出完成后清理临时私钥与本次证书引用。
        SecItemDelete(deleteKeyQuery as CFDictionary)
        SecItemDelete([
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: certificate
        ] as CFDictionary)

        guard exportStatus == errSecSuccess, let p12 = exported as Data? else {
            throw AppleCryptoError.p12Export(exportStatus)
        }
        return p12
    }

    // MARK: - PEM 工具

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
