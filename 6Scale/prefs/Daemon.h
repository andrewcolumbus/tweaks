#import <Foundation/Foundation.h>

// Asks 6scaled something without blocking the main thread. reply is nil if it isn't running.
void SSAsk(NSDictionary *request, void (^reply)(NSDictionary *));
