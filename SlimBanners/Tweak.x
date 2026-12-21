#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Layout.h"
#import "Settings.h"
#import "TestBanner.h"

@interface SBBulletinBannerView : UIView
- (UIView *)contentView;
@end

// Returns nil if the variable is missing, so a surprise can't crash SpringBoard.
static id GetIvar(id object, const char *name) {
	Ivar ivar = class_getInstanceVariable([object class], name);
	return ivar ? object_getIvar(object, ivar) : nil;
}

// Read again for each new banner, so changes need no respring.
static SlimSettings settings;

static NSDictionary *SavedSettings(void) {
	return [NSDictionary dictionaryWithContentsOfFile:SLIM_SETTINGS_PATH];
}

%hook SBBannerController

// Stock banners are 40 points high. Everything else about them follows from this frame.
- (CGRect)_normalBannerFrameForOrientation:(int)orientation {
	CGRect frame = %orig;
	if (settings.enabled) frame.size.height = SLIM_HEIGHT;
	return frame;
}

%end

%hook SBBulletinBannerView

// SpringBoard makes the view before it asks for the frame or draws anything.
- (id)initWithItem:(id)item {
	settings = SlimSettingsFrom(SavedSettings());
	return %orig;
}

// Picture previews are drawn 38 points high and would be squashed, so leave them out.
- (UIImage *)_backgroundImageWithAttachmentImage:(UIImage *)image {
	return %orig(settings.enabled ? nil : image);
}

- (void)_createSubviewsWithBackgroundImage:(UIImage *)image {
	%orig;
	if (!settings.enabled) return;

	UILabel *title = GetIvar(self, "_titleLabel");
	UILabel *message = GetIvar(self, "_messageLabel");
	title.font = [UIFont boldSystemFontOfSize:settings.textSize];
	message.font = [UIFont systemFontOfSize:settings.textSize];

	// A one-line label stops at the first line break, which would hide the rest.
	NSArray *lines = [message.text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
	if (lines.count > 1) message.text = [lines componentsJoinedByString:@" "];

	UIView *icon = GetIvar(self, "_iconView");
	icon.contentMode = UIViewContentModeScaleAspectFit;
	icon.hidden = !settings.icon;
	((UIView *)GetIvar(self, "_accessoryImageView")).contentMode = UIViewContentModeScaleAspectFit;
}

- (void)layoutSubviews {
	%orig;
	if (!settings.enabled) return;

	// Stock content starts 2 points down with rounded corners. Fill the whole bar instead.
	UIView *content = [self contentView];
	UIView *container = content.superview;
	if (!container || container == self) return;
	container.frame = self.bounds;
	container.layer.cornerRadius = 0;
	content.frame = container.bounds;

	UILabel *title = GetIvar(self, "_titleLabel");
	UILabel *message = GetIvar(self, "_messageLabel");
	UIImageView *accessory = GetIvar(self, "_accessoryImageView");
	SlimLayout layout = SlimLayoutMake(content.bounds.size, settings.icon, [title.text sizeWithFont:title.font].width,
	                                   [message.text sizeWithFont:message.font].width, accessory.image.size);

	((UIView *)GetIvar(self, "_backgroundImageView")).frame = content.bounds;
	((UIView *)GetIvar(self, "_iconView")).frame = layout.icon;
	title.frame = layout.title;
	message.frame = layout.message;
	accessory.frame = layout.accessory;
}

%end

static void SendTest(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
	int64_t delay = CFEqual(name, CFSTR(SLIM_TEST_LATER)) ? SLIM_TEST_DELAY : 0;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		SlimShowTestBanner(SavedSettings());
	});
}

%ctor {
	@autoreleasepool {
		settings = SlimSettingsFrom(SavedSettings());
		%init;
		CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
		for (NSString *name in @[ @SLIM_TEST_NOW, @SLIM_TEST_LATER ]) {
			CFNotificationCenterAddObserver(center, NULL, SendTest, (__bridge CFStringRef)name, NULL,
			                                CFNotificationSuspensionBehaviorDeliverImmediately);
		}
	}
}
