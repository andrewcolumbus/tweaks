// Theos's headers use this macro, which is newer than the iOS 6 SDK.
#ifndef API_AVAILABLE
#define API_AVAILABLE(...)
#endif
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <notify.h>
#import <spawn.h>
#import "../Settings.h"

@interface LCSettingsPane : PSListController
@end

@implementation LCSettingsPane

- (NSArray *)specifiers {
	if (!_specifiers) {
		_specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
		for (PSSpecifier *specifier in _specifiers) {
			if ([[specifier propertyForKey:@"id"] isEqual:@"statusGroup"]) {
				[specifier setProperty:[self status][1] forKey:@"footerText"];
			}
		}
	}
	return _specifiers;
}

// A word for the row, and what it means.
- (NSArray *)status {
	int token;
	uint64_t status = LCStatusNotRunning;
	if (notify_register_check(LC_STATUS, &token) == NOTIFY_STATUS_OK) {
		notify_get_state(token, &status);
		notify_cancel(token);
	}
	if (status == LCStatusNotRunning) {
		return @[ @"Not Running", @"SpringBoard hasn't loaded LiveClock. Tap Respring. If this doesn't change, your jailbreak isn't loading tweaks." ];
	}
	NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:LC_SETTINGS_PATH];
	if (![settings[@"enabled"] ?: @YES boolValue]) return @[ @"Off", @"The Clock icon is as Apple drew it." ];
	if (status == LCStatusWorking) return @[ @"Working", @"The Clock icon shows the real time." ];
	if (status == LCStatusUnknownIcon) {
		return @[ @"Unknown Icon", @"This isn't Apple's Clock icon, so LiveClock leaves it alone. If you use a theme, turn off its Clock icon, then respring." ];
	}
	return @[ @"Waiting", @"SpringBoard hasn't drawn the Clock icon yet. Go to the home screen, then come back." ];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
	NSString *key = [specifier propertyForKey:@"key"];
	if ([key isEqual:@"status"]) return [self status][0];
	return [NSDictionary dictionaryWithContentsOfFile:LC_SETTINGS_PATH][key] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
	NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithContentsOfFile:LC_SETTINGS_PATH] ?: [NSMutableDictionary dictionary];
	settings[[specifier propertyForKey:@"key"]] = value;
	[settings writeToFile:LC_SETTINGS_PATH atomically:YES];
	notify_post(LC_SETTINGS_CHANGED);
	// Give SpringBoard time to redraw the icon, and the switch time to finish sliding.
	[self performSelector:@selector(reloadSpecifiers) withObject:nil afterDelay:0.6];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self reloadSpecifiers];
}

// Works even when the tweak isn't loaded, which is when it's needed.
- (void)respring {
	pid_t pid;
	char *arguments[] = {"killall", "SpringBoard", NULL};
	posix_spawn(&pid, "/usr/bin/killall", NULL, NULL, arguments, NULL);
}

@end
