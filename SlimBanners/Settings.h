// The settings that the tweak reads and the settings pane writes.
#pragma once
#import <Foundation/Foundation.h>

#ifndef SLIM_SETTINGS_PATH  // tests/ uses a file of its own
#define SLIM_SETTINGS_PATH @"/var/mobile/Library/Preferences/com.andrewcolumbus.slimbanners.plist"
#endif

// The pane posts these, and SpringBoard answers with a test banner.
#define SLIM_TEST_NOW "com.andrewcolumbus.slimbanners/test-now"
#define SLIM_TEST_LATER "com.andrewcolumbus.slimbanners/test-later"
#define SLIM_TEST_DELAY 5 // seconds

typedef struct {
	BOOL enabled, icon;
	CGFloat textSize;
} SlimSettings;

// saved is the settings file, or nil before anything is changed. Bad values fall back to the defaults.
static inline SlimSettings SlimSettingsFrom(NSDictionary *saved) {
	SlimSettings s = {YES, YES, 12};
	id enabled = saved[@"enabled"], icon = saved[@"icon"], textSize = saved[@"textSize"];
	if ([enabled isKindOfClass:[NSNumber class]]) s.enabled = [enabled boolValue];
	if ([icon isKindOfClass:[NSNumber class]]) s.icon = [icon boolValue];
	// Anything larger than 14 points is cut off by the height of the status bar.
	if ([textSize isKindOfClass:[NSNumber class]]) s.textSize = MAX(10, MIN(14, [textSize intValue]));
	return s;
}
