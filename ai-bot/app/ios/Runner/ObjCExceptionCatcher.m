#import "ObjCExceptionCatcher.h"

@implementation ObjCExceptionCatcher

+ (BOOL)executeBlock:(void (^)(void))block error:(NSError * _Nullable * _Nullable)error {
  @try {
    block();
    return YES;
  } @catch (NSException *exception) {
    if (error != NULL) {
      NSString *reason = exception.reason ?: @"Unknown NSException";
      NSString *desc = [NSString stringWithFormat:@"%@: %@", exception.name, reason];
      *error = [NSError errorWithDomain:@"dev.mono0926.aiBot.ObjCException"
                                   code:-1
                               userInfo:@{
                                 NSLocalizedDescriptionKey: desc,
                                 @"exceptionName": exception.name ?: @"",
                               }];
    }
    return NO;
  }
}

@end
