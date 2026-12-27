//
//  WYP12Packer.mm
//  WYSign
//

#import "WYP12Packer.h"

#import <openssl/pem.h>
#import <openssl/pkcs12.h>
#import <openssl/x509.h>
#import <openssl/objects.h>
#import <openssl/err.h>

@implementation WYP12Packer

+ (nullable NSData *)p12WithPrivateKeyPEM:(NSString *)privateKeyPEM
                          certificateDER:(NSData *)certificateDER
                                password:(NSString *)password {
    if (privateKeyPEM.length == 0 || certificateDER.length == 0 || password == nil) {
        return nil;
    }

    ERR_clear_error();

    // 1. 私钥（兼容传统 "RSA PRIVATE KEY" PKCS#1 与 PKCS#8 PEM）
    BIO *keyBio = BIO_new_mem_buf(privateKeyPEM.UTF8String, -1);
    EVP_PKEY *pkey = NULL;
    if (keyBio != NULL) {
        pkey = PEM_read_bio_PrivateKey(keyBio, NULL, NULL, NULL);
        BIO_free(keyBio);
    }
    if (pkey == NULL) {
        return nil;
    }

    // 2. 证书 DER
    BIO *certBio = BIO_new_mem_buf(certificateDER.bytes, (int)certificateDER.length);
    X509 *cert = NULL;
    if (certBio != NULL) {
        cert = d2i_X509_bio(certBio, NULL);
        BIO_free(certBio);
    }
    if (cert == NULL) {
        EVP_PKEY_free(pkey);
        return nil;
    }

    // 3. 合成 P12。显式指定 SHA1+3DES PBE，避免 OpenSSL3 默认的新加密算法
    //    在 iOS 钥匙串导入或旧版 zsign 上不兼容。
    char *pass = const_cast<char *>(password.UTF8String);
    char *friendlyName = const_cast<char *>("WYSign");

    PKCS12 *p12 = PKCS12_create(pass,
                               friendlyName,
                               pkey,
                               cert,
                               NULL,
                               NID_pbe_WithSHA1And3_Key_TripleDES_CBC,
                               NID_pbe_WithSHA1And3_Key_TripleDES_CBC,
                               2048,
                               2048,
                               0);

    EVP_PKEY_free(pkey);
    X509_free(cert);

    if (p12 == NULL) {
        return nil;
    }

    // 4. DER 编码输出
    BIO *out = BIO_new(BIO_s_mem());
    int encoded = 0;
    if (out != NULL) {
        encoded = i2d_PKCS12_bio(out, p12);
    }
    PKCS12_free(p12);

    if (!encoded || out == NULL) {
        if (out != NULL) BIO_free(out);
        return nil;
    }

    char *mem = NULL;
    long length = BIO_get_mem_data(out, &mem);
    NSData *result = [NSData dataWithBytes:mem length:(NSUInteger)length];
    BIO_free(out);
    return result;
}

@end
