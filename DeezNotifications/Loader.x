// iOS 6 leaves a new widget switched off, so nothing would show after installing.
// This switches it on the first time SpringBoard finds it.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "DNCore.h"

@interface BBServer : NSObject
- (void)_writeSectionInfo;
@end

%hook BBServer

// Runs last when SpringBoard starts, after every other section's settings are loaded.
- (void)_loadAllWeeAppSections {
	%orig;
	Ivar ivar = class_getInstanceVariable(object_getClass(self), "_sectionInfoByID");
	id sections = ivar ? object_getIvar(self, ivar) : nil;
	if (![sections isKindOfClass:[NSDictionary class]]) return;
	if (DNTurnOnOnce(sections[@"com.andrewcolumbus.deeznotifications"], DN_PREFERENCES_PATH)
	    && [self respondsToSelector:@selector(_writeSectionInfo)]) {
		[self _writeSectionInfo];
	}
}

%end
