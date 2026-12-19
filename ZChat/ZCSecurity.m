#import "ZCSecurity.h"

BOOL ZCEvaluateServerTrust(SecTrustRef trust, NSString *hostname) {
    if (trust == NULL) {
        return NO;
    }

    SecCertificateRef rootCert = NULL;
    NSString *rootPath = [[NSBundle mainBundle] pathForResource:@"ISRG_Root_X1" ofType:@"der"];
    if (rootPath.length > 0) {
        NSData *rootData = [NSData dataWithContentsOfFile:rootPath];
        if (rootData.length > 0) {
            rootCert = SecCertificateCreateWithData(NULL, (__bridge CFDataRef)rootData);
        }
    }
    if (rootCert != NULL) {
        CFArrayRef anchors = CFArrayCreate(NULL, (const void **)&rootCert, 1, &kCFTypeArrayCallBacks);
        if (anchors != NULL) {
            SecTrustSetAnchorCertificates(trust, anchors);
            SecTrustSetAnchorCertificatesOnly(trust, false);
            CFRelease(anchors);
        }
    }

    SecPolicyRef policy = SecPolicyCreateSSL(true, (__bridge CFStringRef)(hostname.length > 0 ? hostname : @"zchat.appdoge.cn"));
    if (policy != NULL) {
        SecTrustSetPolicies(trust, policy);
        CFRelease(policy);
    }

    SecTrustResultType result = kSecTrustResultInvalid;
    OSStatus status = SecTrustEvaluate(trust, &result);
    if (rootCert != NULL) {
        CFRelease(rootCert);
    }
    if (status != errSecSuccess) {
        return NO;
    }
    return result == kSecTrustResultProceed || result == kSecTrustResultUnspecified;
}
