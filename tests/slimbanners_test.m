// Runs the real Tweak.x and TestBanner.m on this Mac. The classes below stand in for SpringBoard and
// do what the iOS 6.1.4 ones do. Built and run by test_slimbanners.py, which picks the settings file.
#import <UIKit/UIKit.h>
#import "Settings.h"

static int failures = 0;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

@interface BBAction : NSObject <NSCopying>
@property (nonatomic, copy) NSString *launchBundleID;
@end
@implementation BBAction
+ (instancetype)actionWithLaunchBundleID:(NSString *)bundleID callblock:(id)block {
	BBAction *action = [self new];
	action.launchBundleID = bundleID;
	return action;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@interface BBBulletinRequest : NSObject
@property (nonatomic, copy) NSString *bulletinID, *sectionID, *title, *message;
@property (nonatomic, copy) BBAction *defaultAction;
@end
@implementation BBBulletinRequest
@end

@interface SBBulletinBannerView : UIView {
	UIView *_container, *_content;
	UIImageView *_iconView, *_accessoryImageView, *_backgroundImageView;
	UILabel *_titleLabel, *_messageLabel;
}
@property (nonatomic) BOOL keptPicture;
@end
@implementation SBBulletinBannerView
- (id)initWithItem:(BBBulletinRequest *)item {
	UIImage *picture = [UIImage imageNamed:@"AppIcon"] ?: [UIImage new];
	UIImage *background = [self _backgroundImageWithAttachmentImage:picture];
	if (!(self = [super initWithFrame:CGRectZero])) return nil;
	self.keptPicture = background == picture;
	_container = [UIView new];
	_content = [UIView new];
	_container.layer.cornerRadius = 4;
	[self addSubview:_container];
	[_container addSubview:_content];
	_titleLabel = [UILabel new];
	_messageLabel = [UILabel new];
	_titleLabel.text = item.title;
	_messageLabel.text = item.message;
	[self _createSubviewsWithBackgroundImage:background];
	return self;
}
- (UIView *)contentView { return _content; }
- (UIImage *)_backgroundImageWithAttachmentImage:(UIImage *)image { return image; }
- (void)_createSubviewsWithBackgroundImage:(UIImage *)image {
	_backgroundImageView = [UIImageView new];
	_iconView = [UIImageView new];
	_titleLabel.font = [UIFont boldSystemFontOfSize:14];
	_messageLabel.font = [UIFont systemFontOfSize:14];
	for (UIView *view in @[ _backgroundImageView, _iconView, _titleLabel, _messageLabel ]) [_content addSubview:view];
}
- (void)layoutSubviews {
	[super layoutSubviews];
	_container.frame = CGRectInset(self.bounds, 0, 2);
	_content.frame = _container.bounds;
	_iconView.frame = CGRectMake(5, 5, 29, 29);
}
- (UILabel *)title { return _titleLabel; }
- (UILabel *)message { return _messageLabel; }
- (UIView *)icon { return _iconView; }
@end

@interface SBBannerController : NSObject
@end
@implementation SBBannerController
- (CGRect)_normalBannerFrameForOrientation:(int)orientation { return CGRectMake(0, 0, 320, 40); }
@end

static NSMutableArray *shown;  // each banner's view
static BBBulletinRequest *last;

@interface SBBulletinBannerController : NSObject
@end
@implementation SBBulletinBannerController
+ (instancetype)sharedInstance {
	static SBBulletinBannerController *shared;
	return shared ?: (shared = [self new]);
}
- (void)observer:(id)observer addBulletin:(BBBulletinRequest *)bulletin forFeed:(NSUInteger)feed {
	CHECK(feed == 2);
	last = bulletin;
	SBBulletinBannerView *view = [[SBBulletinBannerView alloc] initWithItem:bulletin];
	view.frame = [[SBBannerController new] _normalBannerFrameForOrientation:1];
	[view layoutIfNeeded];
	[shown addObject:view];
}
@end

static void Wait(double seconds) {
	[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// Saves settings, asks for a banner the way the settings pane does, and returns its view.
static SBBulletinBannerView *Send(NSDictionary *saved) {
	[saved writeToFile:SLIM_SETTINGS_PATH atomically:YES];
	NSUInteger before = shown.count;
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR(SLIM_TEST_NOW), NULL, NULL, true);
	for (int i = 0; i < 50 && shown.count == before; i++) Wait(0.05);
	CHECK(shown.count == before + 1);
	return shown.lastObject;
}

int main(void) {
	@autoreleasepool {
		shown = [NSMutableArray array];

		// Nothing saved yet: slim, with sample text.
		SBBulletinBannerView *banner = Send(nil);
		CHECK(banner.frame.size.height == 20 && !banner.keptPicture);
		CHECK(banner.title.font.pointSize == 12 && banner.message.font.pointSize == 12);
		CHECK(!banner.icon.hidden && banner.icon.frame.size.width == 14);
		CHECK([last.title isEqual:@"Test Notification"] && last.message.length > 0);
		CHECK([last.sectionID isEqual:@"com.apple.Preferences"]);
		CHECK([last.defaultAction.launchBundleID isEqual:last.sectionID]);
		NSString *firstID = last.bulletinID;

		// The user's own text. A second test must not replace the first, so its ID differs.
		banner = Send(@{ @"testTitle": @"Mom", @"testMessage": @"Dinner\nat six" });
		CHECK([last.title isEqual:@"Mom"] && [banner.message.text isEqual:@"Dinner at six"]);
		CHECK(last.bulletinID.length > 0 && ![last.bulletinID isEqual:firstID]);
		Send(@{ @"testTitle": @"", @"testMessage": @"  " });
		CHECK([last.title isEqual:@"Test Notification"] && last.message.length > 2);

		// Each setting applies to the next banner, without a respring.
		banner = Send(@{ @"icon": @NO, @"textSize": @14 });
		CHECK(banner.icon.hidden && banner.title.frame.origin.x == 5);
		CHECK(banner.title.font.pointSize == 14 && banner.message.font.pointSize == 14);

		// Switched off: exactly the stock banner, picture included.
		banner = Send(@{ @"enabled": @NO, @"icon": @NO, @"textSize": @11 });
		CHECK(banner.frame.size.height == 40 && banner.keptPicture);
		CHECK(banner.title.font.pointSize == 14 && !banner.icon.hidden && banner.icon.frame.size.width == 29);
		CHECK(banner.contentView.superview.layer.cornerRadius == 4);

		// A damaged file can't make unreadable text or crash.
		CHECK(Send(@{ @"textSize": @900 }).title.font.pointSize == 14);
		CHECK(Send(@{ @"textSize": @"big", @"enabled": @"x", @"testTitle": @7 }).title.font.pointSize == 12);

		// The delayed button really waits.
		NSUInteger before = shown.count;
		CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR(SLIM_TEST_LATER), NULL, NULL, true);
		Wait(SLIM_TEST_DELAY - 1);
		CHECK(shown.count == before);
		Wait(2);
		CHECK(shown.count == before + 1);
	}
	return failures != 0;
}
