#import <Foundation/Foundation.h>
#import <Security/Security.h>

// Evaluates a server trust using the system anchors plus the bundled
// ISRG Root X1 certificate (needed on iOS 6-9 for Let's Encrypt chains).
BOOL ZCEvaluateServerTrust(SecTrustRef trust, NSString *hostname);
