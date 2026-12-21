// Theos's headers use this macro, which is newer than the iOS 6 SDK.
#define API_AVAILABLE(...)
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import "../Settings.h"

@interface SlimBannersPane : PSListController
@end

@implementation SlimBannersPane

- (NSArray *)specifiers {
	if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
	return _specifiers;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
	NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:SLIM_SETTINGS_PATH];
	return saved[[specifier propertyForKey:@"key"]] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
	NSMutableDictionary *saved = [NSMutableDictionary dictionaryWithContentsOfFile:SLIM_SETTINGS_PATH] ?: [NSMutableDictionary dictionary];
	[saved setValue:value forKey:[specifier propertyForKey:@"key"]];  // an emptied text field may send nil
	[saved writeToFile:SLIM_SETTINGS_PATH atomically:YES];
}

- (void)postTest:(CFStringRef)name {
	[self.view endEditing:YES];  // saves text that is still being typed
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), name, NULL, NULL, true);
}

- (void)sendNow {
	[self postTest:CFSTR(SLIM_TEST_NOW)];
}

- (void)sendLater {
	[self postTest:CFSTR(SLIM_TEST_LATER)];
}

@end
