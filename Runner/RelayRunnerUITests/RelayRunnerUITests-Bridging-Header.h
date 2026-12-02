#import <TargetConditionals.h>

#import "RelayActiveApplication.h"
#import "RelayTextSynthesizer.h"
#import "RelayURLOpener.h"
#if TARGET_OS_IOS
#import "RelayTouchSynthesizer.h"
#import "RelayHinge.h"
#endif
