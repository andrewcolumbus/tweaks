// Shows iOS's own VPN symbol in the status bar while 6scaled is connected.
#import <UIKit/UIKit.h>
#include <notify.h>

#define CONNECTED 4   // STATE_ON in daemon/control.h

@interface SBTelephonyManager : NSObject
+ (id)sharedTelephonyManager;
- (void)setIsUsingVPNConnection:(BOOL)on;
@end

static BOOL connected, otherVPN;
static int token = -1;

%hook SBTelephonyManager
- (void)setIsUsingVPNConnection:(BOOL)on {
	otherVPN = on;            // a VPN from Settings, which still counts when 6Scale is off
	%orig(on || connected);
}
%end

static void update(void) {
	uint64_t state = 0;
	notify_get_state(token, &state);
	if ((state == CONNECTED) == connected) return;
	connected = state == CONNECTED;
	Class manager = %c(SBTelephonyManager);
	if ([manager respondsToSelector:@selector(sharedTelephonyManager)]) [[manager sharedTelephonyManager] setIsUsingVPNConnection:otherVPN];
}

%ctor {
	%init;
	[[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
		notify_register_dispatch("com.andrewcolumbus.6scale/status", &token, dispatch_get_main_queue(), ^(int t) { update(); });
		update();
	}];
}
