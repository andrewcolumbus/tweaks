// The settings that the tweak reads and the settings pane writes.
#pragma once
#import <Foundation/Foundation.h>

// Read straight from the file, because an app's own defaults can't see another domain on iOS 6.
#define D6_SETTINGS_PATH @"/var/mobile/Library/Preferences/com.andrewcolumbus.dark6.plist"
#define D6_RESPRING "com.andrewcolumbus.dark6/respring"

// These draw nearly everything as pictures of paper, felt or wood, so only half of them would go
// dark. They start switched off.
static inline BOOL D6AppStartsOn(NSString *bundleID) {
	return ![@[ @"com.apple.mobilenotes", @"com.apple.reminders", @"com.apple.gamecenter",
	            @"com.apple.iBooks" ] containsObject:bundleID];
}

static inline NSString *D6AppKey(NSString *bundleID) {
	return [@"app-" stringByAppendingString:bundleID];
}

static inline BOOL D6Flag(NSDictionary *settings, NSString *key, BOOL fallback) {
	id value = settings[key];
	return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : fallback;
}
