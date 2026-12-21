#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Layout.h"

@interface SBBulletinBannerView : UIView
- (UIView *)contentView;
@end

// Returns nil if the variable is missing, so a surprise can't crash SpringBoard.
static id GetIvar(id object, const char *name) {
	Ivar ivar = class_getInstanceVariable([object class], name);
	return ivar ? object_getIvar(object, ivar) : nil;
}

%hook SBBannerController

// Stock banners are 40 points high. Everything else about them follows from this frame.
- (CGRect)_normalBannerFrameForOrientation:(int)orientation {
	CGRect frame = %orig;
	frame.size.height = SLIM_HEIGHT;
	return frame;
}

%end

%hook SBBulletinBannerView

// Picture previews are drawn 38 points high and would be squashed, so leave them out.
- (UIImage *)_backgroundImageWithAttachmentImage:(UIImage *)image {
	return %orig(nil);
}

- (void)_createSubviewsWithBackgroundImage:(UIImage *)image {
	%orig;

	UILabel *title = GetIvar(self, "_titleLabel");
	UILabel *message = GetIvar(self, "_messageLabel");
	title.font = [UIFont boldSystemFontOfSize:12];
	message.font = [UIFont systemFontOfSize:12];

	// A one-line label stops at the first line break, which would hide the rest.
	NSArray *lines = [message.text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
	if (lines.count > 1) message.text = [lines componentsJoinedByString:@" "];

	((UIView *)GetIvar(self, "_iconView")).contentMode = UIViewContentModeScaleAspectFit;
	((UIView *)GetIvar(self, "_accessoryImageView")).contentMode = UIViewContentModeScaleAspectFit;
}

- (void)layoutSubviews {
	%orig;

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
	SlimLayout layout = SlimLayoutMake(content.bounds.size, [title.text sizeWithFont:title.font].width,
	                                   [message.text sizeWithFont:message.font].width, accessory.image.size);

	((UIView *)GetIvar(self, "_backgroundImageView")).frame = content.bounds;
	((UIView *)GetIvar(self, "_iconView")).frame = layout.icon;
	title.frame = layout.title;
	message.frame = layout.message;
	accessory.frame = layout.accessory;
}

%end
