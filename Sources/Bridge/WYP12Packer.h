//
//  WYP12Packer.h
//  WYSign
//
//  用 OpenSSL 把 PEM 私钥 + DER 证书合成带密码的 PKCS#12。
//  iOS 没有 SecItemExport，故走工程已合并进 libzsign.a 的 libcrypto。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface WYP12Packer : NSObject

/// 生成 PKCS#12（传统 PBE-SHA1-3DES 加密，兼容 iOS 钥匙串 / zsign / PC 工具）。
/// 任一输入无效或 OpenSSL 编码失败时返回 nil。
+ (nullable NSData *)p12WithPrivateKeyPEM:(NSString *)privateKeyPEM
                          certificateDER:(NSData *)certificateDER
                                password:(NSString *)password;

@end

NS_ASSUME_NONNULL_END
