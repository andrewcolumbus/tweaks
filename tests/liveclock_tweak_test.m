// Runs the real Tweak.x on this Mac. The classes below stand in for SpringBoard and behave as they do
// in iOS 6.1. Built and run by test_liveclock.py three times: as it is, with "glossy" and with "themed".
#import <UIKit/UIKit.h>
#import <notify.h>
#import <objc/message.h>
#import "Settings.h"
#import "liveclock_icon.h"

static int failures = 0;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

static UIImage *stock, *small;
static int loads;

@interface SBIcon : NSObject
@property (nonatomic, copy) NSString *applicationBundleID;
@property (nonatomic, strong) UIImage *cached;
@property (nonatomic, weak) id observer;
@end
@implementation SBIcon
- (UIImage *)generateIconImage:(int)format { return nil; }
- (UIImage *)getIconImage:(int)format {
	if (format != 2) return [self generateIconImage:format];
	if (!self.cached) self.cached = [self generateIconImage:format];
	return self.cached;
}
- (void)reloadIconImage {
	self.cached = nil;
	[self.observer performSelector:@selector(iconImageDidUpdate:) withObject:self];
}
@end

@interface SBApplication : NSObject
@end
@implementation SBApplication
- (NSString *)path { return NSTemporaryDirectory(); } // the test puts Apple's file here
@end

@interface SBApplicationIcon : SBIcon
@end
@implementation SBApplicationIcon
- (SBApplication *)application { return [SBApplication new]; }
- (UIImage *)generateIconImage:(int)format { loads++; return format == 2 ? stock : small; }
- (BOOL)canGenerateImageInBackgroundForFormat:(int)format { return YES; }
@end

@interface SBIconView : UIView
@property (nonatomic, strong) SBIcon *icon;
@property (nonatomic, strong) UIImageView *iconImageView;
@end
@implementation SBIconView
- (void)setIcon:(SBIcon *)icon {
	_icon.observer = nil;
	_icon = icon;
	icon.observer = self;
	if (icon) [self iconImageDidUpdate:icon];
}
- (void)iconImageDidUpdate:(SBIcon *)icon { [self setDisplayedIconImage:[icon getIconImage:2]]; }
- (void)setDisplayedIconImage:(UIImage *)image {
	if (!self.iconImageView) {
		self.iconImageView = [UIImageView new];
		[self addSubview:self.iconImageView];
	}
	self.iconImageView.image = image;
	self.iconImageView.frame = CGRectMake(0, 0, image.size.width, image.size.height);
}
@end

@interface SBStatusBarDataManager : NSObject
@end
@implementation SBStatusBarDataManager
- (void)_restartTimeItemTimer {}
@end

// What iOS does to App Store icons: rounded corners, and gloss unless the app says no.
@interface UIImage (Gloss)
@end
@implementation UIImage (Gloss)
- (UIImage *)_applicationIconImageForFormat:(int)format precomposed:(BOOL)precomposed {
	CGRect all = CGRectMake(0, 0, 59, 60);
	UIGraphicsBeginImageContextWithOptions(all.size, NO, 2);
	[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(1, 1, 57, 57) cornerRadius:10] addClip];
	[self drawInRect:CGRectMake(1, 1, 57, 57)];
	[[UIColor colorWithWhite:1 alpha:0.4] setFill];
	if (!precomposed) UIRectFillUsingBlendMode(CGRectMake(0, 0, 59, 30), kCGBlendModeNormal);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}
@end

// A window without a scene, which only a real app can have. Views still notice joining and leaving it.
@interface BareWindow : UIWindow
@end
@implementation BareWindow
- (id)initWithFrame:(CGRect)frame {
	struct objc_super view = {self, [UIView class]};
	return ((id (*)(struct objc_super *, SEL, CGRect))objc_msgSendSuper)(&view, _cmd, frame);
}
@end

static void Wait(double seconds) {
	[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}
static NSData *Pixels(UIImage *image) { return UIImagePNGRepresentation(image); }
static UIImage *Small(void) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(29, 29), NO, 2);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

// Moves the clock by choosing a time zone, so that it reads the given time now.
static void SetTime(int hour, int minute) {
	int now = (int)(fmod(CFAbsoluteTimeGetCurrent(), 86400) / 60), offset = (hour * 60 + minute - now) % 1440;
	if (offset > 720) offset -= 1440;
	if (offset < -720) offset += 1440;
	[NSTimeZone setDefaultTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:offset * 60]];
}

static uint64_t Status(void) {
	int token;
	uint64_t status = 99;
	notify_register_check(LC_STATUS, &token);
	notify_get_state(token, &status);
	notify_cancel(token);
	return status;
}

static void Change(NSDictionary *settings) {
	[settings writeToFile:LC_SETTINGS_PATH atomically:YES];
	notify_post(LC_SETTINGS_CHANGED);
	Wait(0.3);
}

int main(int argc, char **argv) {
	@autoreleasepool {
		BOOL themed = argc > 1 && !strcmp(argv[1], "themed"), glossy = argc > 1 && !strcmp(argv[1], "glossy");
		const LCIcon *icon = LCIconForSize(118, 120);
		CGContextRef context = DrawStandIn(icon, true);
		CGImageRef picture = CGBitmapContextCreateImage(context);
		stock = [UIImage imageWithCGImage:picture scale:2 orientation:UIImageOrientationUp];
		[UIImagePNGRepresentation(stock) writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@(icon->file)] atomically:YES];
		if (glossy) stock = [stock _applicationIconImageForFormat:2 precomposed:NO];
		if (themed) {
			CGContextSetRGBFillColor(context, 0.2, 0.4, 0.8, 1);
			CGContextFillEllipseInRect(context, CGRectMake(5, 5, 50, 50));
			picture = CGBitmapContextCreateImage(context);
			stock = [UIImage imageWithCGImage:picture scale:2 orientation:UIImageOrientationUp];
		}
		CHECK(Status() == LCStatusWaiting);
		small = Small();

		// Don't let a minute pass in the middle of the test.
		double second = fmod(CFAbsoluteTimeGetCurrent(), 60);
		if (second > 45) Wait(61 - second);

		SBApplicationIcon *clock = [SBApplicationIcon new], *mail = [SBApplicationIcon new];
		clock.applicationBundleID = @"com.apple.mobiletimer";
		mail.applicationBundleID = @"com.apple.mobilemail";
		SBStatusBarDataManager *statusBar = [SBStatusBarDataManager new];
		UIWindow *window = [[BareWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
		SBIconView *view = [[SBIconView alloc] initWithFrame:CGRectMake(0, 0, 59, 60)];
		[window addSubview:view];

		SetTime(3, 7);
		view.icon = clock;
		CHECK(![clock canGenerateImageInBackgroundForFormat:2] && [mail canGenerateImageInBackgroundForFormat:2]);
		CHECK([clock getIconImage:0] == small);
		CHECK([mail getIconImage:2] == stock);

		if (themed) {
			// Leave the icon alone, and don't load it again every minute.
			CHECK(view.iconImageView.image == stock && view.iconImageView.subviews.count == 0);
			int before = loads;
			SetTime(3, 8);
			[statusBar _restartTimeItemTimer];
			CHECK(loads == before);
			CHECK(Status() == LCStatusUnknownIcon);
			return failures != 0;
		}

		// The right time, in an image of the same size.
		UIImage *first = view.iconImageView.image;
		CHECK(Status() == LCStatusWorking);
		CHECK(first != stock && CGSizeEqualToSize(first.size, stock.size) && first.scale == 2);
		CGContextRef expected = DrawStandIn(icon, false), actual = DrawStandIn(icon, false);
		LCDrawHands(icon, expected, (3 * 60 + 7) * 60);
		CGContextConcatCTM(actual, CGAffineTransformInvert(CGContextGetCTM(actual)));
		CGContextDrawImage(actual, CGRectMake(0, 0, 118, 120), first.CGImage);
		const uint8_t *p = CGBitmapContextGetData(expected), *q = CGBitmapContextGetData(actual);
		int different = 0;
		for (int i = 0; i < 118 * 120 * 4; i++) {
			// The stand-in's 12 and 3 lie partly under the painted hands, so skip the rim.
			if (hypot(i / 4 % 118 + 0.5 - 59.5, i / 4 / 118 + 0.5 - 58) < 34 && abs(p[i] - q[i]) > 12) different++;
		}
		CHECK(different == 0);

		// It follows the status bar, but only does work when the minute changes.
		[statusBar _restartTimeItemTimer];
		UIImage *same = view.iconImageView.image;
		[statusBar _restartTimeItemTimer];
		CHECK(view.iconImageView.image == same && [Pixels(same) isEqual:Pixels(first)]);
		SetTime(3, 8);
		[statusBar _restartTimeItemTimer];
		CHECK(![Pixels(view.iconImageView.image) isEqual:Pixels(first)]);

		// One second hand, however often the icon is redrawn, and it draws something.
		CHECK(view.iconImageView.subviews.count == 1);
		UIView *hand = view.iconImageView.subviews.lastObject;
		CHECK(CGRectEqualToRect(hand.frame, view.iconImageView.bounds) && !hand.userInteractionEnabled);
		UIGraphicsBeginImageContextWithOptions(hand.bounds.size, NO, 2);
		NSData *blank = Pixels(UIGraphicsGetImageFromCurrentImageContext());
		[hand drawRect:hand.bounds];
		CHECK(![Pixels(UIGraphicsGetImageFromCurrentImageContext()) isEqual:blank]);
		UIGraphicsEndImageContext();

		// On screen, the second hand's own timer also notices a new minute.
		SetTime(5, 20);
		same = view.iconImageView.image;
		Wait(1.2);
		CHECK(view.iconImageView.image != same);

		// While an app is open the home screen has no window. Nothing may keep ticking.
		[view removeFromSuperview];
		SetTime(6, 30);
		same = view.iconImageView.image;
		Wait(1.2);
		CHECK(view.iconImageView.image == same);

		// SpringBoard reuses the view for another app.
		__weak UIView *old = hand;
		hand = nil;
		@autoreleasepool { [window addSubview:view]; view.icon = mail; }
		CHECK(view.iconImageView.image == stock && view.iconImageView.subviews.count == 0);
		Wait(1.2);
		CHECK(old == nil);
		view.icon = clock;
		CHECK(view.iconImageView.subviews.count == 1);

		// Smooth motion takes eight steps a second. Ticking takes one.
		hand = view.iconImageView.subviews.lastObject;
		Wait(1.2);
		double next = [[hand valueForKey:@"_timer"] fireDate].timeIntervalSinceReferenceDate;
		CHECK(fabs(next - round(next) - 0.01) < 0.02);
		Change(@{@"smooth": @YES});
		Wait(1.1);
		CHECK([[hand valueForKey:@"_timer"] fireDate].timeIntervalSinceNow < 0.14);

		// Settings apply at once, and the time stays right with the second hand off.
		Change(@{@"secondHand": @NO});
		CHECK(view.iconImageView.subviews.count == 0 && view.iconImageView.image != stock);
		Change(@{@"enabled": @NO});
		CHECK(view.iconImageView.subviews.count == 0 && view.iconImageView.image == stock);
		int before = loads;
		SetTime(7, 45);
		[statusBar _restartTimeItemTimer];
		CHECK(loads == before);
		Change(@{});
		CHECK(view.iconImageView.subviews.count == 1 && view.iconImageView.image != stock);
	}
	return failures != 0;
}
