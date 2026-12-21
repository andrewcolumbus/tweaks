// Theos's headers use this macro, which is newer than the iOS 6 SDK.
#define API_AVAILABLE(...)
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import "../D6Settings.h"

// Both screens keep their settings in one file, which the tweak reads when an app starts.
@interface D6ListController : PSListController
@end

@implementation D6ListController

- (id)readPreferenceValue:(PSSpecifier *)specifier {
	NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:D6_SETTINGS_PATH];
	return settings[[specifier propertyForKey:@"key"]] ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
	NSMutableDictionary *settings = [NSMutableDictionary dictionaryWithContentsOfFile:D6_SETTINGS_PATH] ?: [NSMutableDictionary dictionary];
	settings[[specifier propertyForKey:@"key"]] = value;
	[settings writeToFile:D6_SETTINGS_PATH atomically:YES];
}

@end

@interface D6SettingsPane : D6ListController
@end

@implementation D6SettingsPane

- (NSArray *)specifiers {
	if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
	return _specifiers;
}

- (void)respring {
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR(D6_RESPRING), NULL, NULL, true);
}

@end

// A switch for each app, in place of a dependency on AppList.
@interface D6AppsPane : D6ListController
@end

@implementation D6AppsPane

- (NSArray *)specifiers {
	if (_specifiers) return _specifiers;
	NSMutableArray *switches = [NSMutableArray array];
	NSDictionary *installed = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Caches/com.apple.mobile.installation.plist"];
	for (NSString *kind in @[ @"System", @"User" ]) {
		NSDictionary *apps = installed[kind];
		if (![apps isKindOfClass:[NSDictionary class]]) continue;
		for (NSString *bundleID in apps) {
			NSDictionary *info = apps[bundleID];
			if (![info isKindOfClass:[NSDictionary class]] || [info[@"SBAppTags"] containsObject:@"hidden"]) continue;
			NSString *name = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: bundleID;
			PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:name target:self set:@selector(setPreferenceValue:specifier:)
			                                                           get:@selector(readPreferenceValue:) detail:Nil cell:PSSwitchCell edit:Nil];
			[specifier setProperty:D6AppKey(bundleID) forKey:@"key"];
			[specifier setProperty:@(D6AppStartsOn(bundleID)) forKey:@"default"];
			[switches addObject:specifier];
		}
	}
	[switches sortUsingComparator:^NSComparisonResult(PSSpecifier *a, PSSpecifier *b) {
		return [a.name localizedCaseInsensitiveCompare:b.name];
	}];

	PSSpecifier *group = [PSSpecifier emptyGroupSpecifier];
	NSString *footer = switches.count ? @"Turn off an app that looks wrong. Reopen the app to see the change."
	                                  : @"The list of apps could not be read.";
	[group setProperty:footer forKey:@"footerText"];
	[switches insertObject:group atIndex:0];
	_specifiers = switches;
	return _specifiers;
}

@end
