#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <pthread.h>
#import "D6Settings.h"
#import "D6Surface.h"
#import "D6Theme.h"
#import "UIKitPrivate.h"

// How it works: UIKit asks UIColor for the colors of tables, cells and rounded buttons, and sends
// every other background through one method of UIView. Those are darkened as they are set. Text is
// lightened later, when it is drawn, because only then is it known what is behind it.

// What is being drawn right now. Only used on the main thread.
static __unsafe_unretained UIView *sDrawing;
static __unsafe_unretained UILabel *sLabel;
static D6GetColor sGetFillColor;

#pragma mark - Alerts and keyboard, also in SpringBoard

%group Alerts

%hook UIAlertView
+ (UIImage *)_popupAlertBackground:(BOOL)undo {
	return D6AlertImage(%orig);
}
%end

%hook UIActionSheet
- (void)setAlertSheetStyle:(int)style {
	// 0 and 3 are the two blue styles, 1 is black. On an iPad, sheets are popovers with other art.
	BOOL phone = [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPhone;
	%orig(phone && (style == 0 || style == 3) ? 1 : style);
}
%end

%end

%group Keyboard

%hook UITextInputTraits
- (int)keyboardAppearance {
	int appearance = %orig;
	return appearance == UIKeyboardAppearanceDefault ? UIKeyboardAppearanceAlert : appearance;
}
%end

%end

%group Apps

#pragma mark - Colors that UIKit itself uses

%hook UIColor
+ (UIColor *)tableBackgroundColor { return D6BaseColor; }
+ (UIColor *)tableCellPlainBackgroundColor { return D6BaseColor; }
+ (UIColor *)tableCellGroupedBackgroundColor { return D6CellColor; }
+ (UIColor *)tableCellGroupedBackgroundColorLegacyWhite { return D6CellColor; }
+ (UIColor *)groupTableViewBackgroundColor { return D6GroupColor; }
+ (UIColor *)tableSeparatorDarkColor { return D6SeparatorColor; }
+ (UIColor *)tableSeparatorLightColor { return D6SeparatorColor; }
+ (UIColor *)tableGroupedSeparatorLightColor { return D6SeparatorColor; }
// White and black lines that make a group look pressed into a light page.
+ (UIColor *)tableShadowColor { return D6NoColor; }
+ (UIColor *)tableGroupedTopShadowColor { return D6NoColor; }
%end

%hook UIGroupTableViewCellBackground
- (UIColor *)_fillColor {
	UIColor *color = %orig;
	D6RGB rgb;
	CGFloat alpha;
	// Apps often make grouped cells white themselves. Keep them apart from the page behind them.
	if (D6ReadColor(color.CGColor, &rgb, &alpha) && alpha > 0.9 && D6Luma(rgb) > 0.9f) return D6CellColor;
	return D6DarkBackground(color);
}
%end

// The gradient behind grouped tables on an iPad.
%hook UITableViewBackgroundView
- (id)initWithFrame:(CGRect)frame {
	UITableViewBackgroundView *view = %orig;
	[view.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
	view.backgroundColor = D6GroupColor;
	return view;
}
%end

%hook UITableView
- (void)setSeparatorColor:(UIColor *)color {
	%orig(D6DarkBackground(color));
}
%end

#pragma mark - Every other view

static UIColor *textFor(UIView *view, UIColor *color) {
	return D6IsOnDark(view) ? D6LightText(color ?: [UIColor blackColor]) : color;
}

static void enterWindow(UIView *view) {
	if ([view isKindOfClass:[UIScrollView class]]) {
		UIScrollView *scroll = (UIScrollView *)view;
		BOOL page = [view.superview isKindOfClass:[UIWebView class]];
		if (!page && scroll.indicatorStyle == UIScrollViewIndicatorStyleDefault && D6IsOnDark(view))
			scroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
	}
	if ([view isKindOfClass:[UITextField class]] || [view isKindOfClass:[UITextView class]]) {
		UITextField *text = (UITextField *)view;
		UIColor *color = text.textColor, *light = textFor(view, color);
		if (light != color) text.textColor = light;  // setting it also resets the text's other styles
	} else if ([view isKindOfClass:[UINavigationBar class]]) {
		UINavigationBar *bar = (UINavigationBar *)view;
		if (bar.barStyle == UIBarStyleDefault && !bar.tintColor && ![bar backgroundImageForBarMetrics:UIBarMetricsDefault])
			bar.tintColor = D6BarColor;
	} else if ([view isKindOfClass:[UIToolbar class]]) {
		UIToolbar *bar = (UIToolbar *)view;
		if (bar.barStyle == UIBarStyleDefault && !bar.tintColor &&
		    ![bar backgroundImageForToolbarPosition:UIToolbarPositionAny barMetrics:UIBarMetricsDefault])
			bar.tintColor = D6BarColor;
	} else if ([view isKindOfClass:[UISearchBar class]]) {
		UISearchBar *bar = (UISearchBar *)view;
		if (bar.barStyle == UIBarStyleDefault && !bar.tintColor) bar.tintColor = D6BarColor;
	} else if ([view isKindOfClass:[UITabBar class]]) {
		UITabBar *bar = (UITabBar *)view;
		if (!bar.tintColor && !bar.backgroundImage) bar.tintColor = D6BarColor;
	} else if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
		UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
		if (!header.tintColor) header.tintColor = D6BarColor;
	} else if ([view isKindOfClass:%c(UIWebDocumentView)]) {
		// A see-through web page was written for the light view behind it, so give it that back.
		for (UIView *parent = view.superview; parent; parent = parent.superview) {
			if ([parent isKindOfClass:[UITextView class]] || [parent isKindOfClass:[UITextField class]]) return;
		}
		if (D6IsOnDarkened(view)) view.layer.backgroundColor = [UIColor whiteColor].CGColor;
	}
}

%hook UIView

- (void)_setBackgroundCGColor:(CGColorRef)color withSystemColorName:(NSString *)name {
	CGColorRef dark = D6CreateDarkBackground(color);
	if (dark && D6KeepsBackground(self)) {
		CGColorRelease(dark);
		dark = NULL;
	}
	D6SetDarkened(self, dark != NULL);
	%orig(dark ?: color, dark ? nil : name);
	CGColorRelease(dark);
}

- (void)_didMoveFromWindow:(UIWindow *)from toWindow:(UIWindow *)to {
	%orig;
	if (to) enterWindow(self);
}

- (void)drawLayer:(CALayer *)layer inContext:(CGContextRef)context {
	if (!pthread_main_np()) {
		%orig;
		return;
	}
	UIView *outer = sDrawing;
	sDrawing = self;
	%orig;
	sDrawing = outer;
}

%end

#pragma mark - Bars that an app tints itself

%hook UINavigationBar
- (void)setTintColor:(UIColor *)color { %orig(D6DarkBar(color)); }
%end

%hook UIToolbar
- (void)setTintColor:(UIColor *)color { %orig(D6DarkBar(color)); }
%end

%hook UISearchBar
- (void)setTintColor:(UIColor *)color { %orig(D6DarkBar(color)); }
%end

%hook UITabBar
- (void)setTintColor:(UIColor *)color { %orig(D6DarkBar(color)); }
%end

%hook UITableViewHeaderFooterView
- (void)setTintColor:(UIColor *)color { %orig(D6DarkBar(color)); }
%end

#pragma mark - Text

%hook UITextField
- (void)setTextColor:(UIColor *)color { %orig(self.window ? textFor(self, color) : color); }
%end

%hook UITextView
- (void)setTextColor:(UIColor *)color { %orig(self.window ? textFor(self, color) : color); }
%end

static BOOL isLight(UIColor *color) {
	D6RGB rgb;
	CGFloat alpha;
	return D6ReadColor(color.CGColor, &rgb, &alpha) && D6Luma(rgb) > 0.5f;
}

static NSAttributedString *lightString(NSAttributedString *string) {
	if (!string.length) return string;
	NSMutableAttributedString *result = [string mutableCopy];
	[string enumerateAttributesInRange:NSMakeRange(0, string.length) options:0
	                        usingBlock:^(NSDictionary *attributes, NSRange range, BOOL *stop) {
		UIColor *color = attributes[NSForegroundColorAttributeName] ?: [UIColor blackColor];
		[result addAttribute:NSForegroundColorAttributeName value:D6LightText(color) range:range];
		// The white edge that made dark text look engraved would now blur light text.
		NSShadow *shadow = attributes[NSShadowAttributeName];
		if ([shadow.shadowColor isKindOfClass:[UIColor class]] && isLight(shadow.shadowColor))
			[result removeAttribute:NSShadowAttributeName range:range];
	}];
	return result;
}

// The label's own colors stay as the app set them. Only what it reads while drawing changes.
%hook UILabel

- (void)drawTextInRect:(CGRect)rect {
	if (!pthread_main_np() || !D6IsOnDark(self)) {
		%orig;
		return;
	}
	UILabel *outer = sLabel;
	sLabel = self;
	%orig;
	sLabel = outer;
}

- (UIColor *)currentTextColor {
	return sLabel == self ? D6LightText(%orig) : %orig;
}

- (UIColor *)shadowColor {
	UIColor *color = %orig;
	return sLabel == self && isLight(color) ? nil : color;
}

- (NSAttributedString *)_synthesizedAttributedText {
	if (sLabel != self) return %orig;
	// UILabel keeps this string, so make sure that it is built from the original colors.
	sLabel = nil;
	NSAttributedString *string = %orig;
	sLabel = self;
	return lightString(string);
}

%end

// Times and dates, which draw AM and PM themselves.
%hook UIDateLabel
- (void)drawTextInRect:(CGRect)rect {
	UILabel *outer = sLabel;
	if (pthread_main_np() && D6IsOnDark(self)) sLabel = self;
	%orig;
	sLabel = outer;
}
%end

// Views that draw their own text, such as the cells of many lists. Lightens the current color if
// the text is about to land on something dark. Returns YES if endText() must follow.
static BOOL beginText(CGPoint point) {
	if (!sDrawing || !sGetFillColor || !pthread_main_np()) return NO;
	CGContextRef context = UIGraphicsGetCurrentContext();
	if (!context) return NO;
	CGColorRef light = D6CreateLightText(sGetFillColor(context));
	if (!light) return NO;
	CGFloat luma;
	BOOL dark = D6PixelLuma(context, CGPointMake(point.x + 0.5, point.y + 1), &luma) ? luma < D6_DARK_LUMA : D6IsOnDark(sDrawing);
	if (dark) {
		CGContextSaveGState(context);
		CGContextSetFillColorWithColor(context, light);
		CGContextSetStrokeColorWithColor(context, light);
	}
	CGColorRelease(light);
	return dark;
}

static void endText(void) {
	CGContextRestoreGState(UIGraphicsGetCurrentContext());
}

// UIKit's other string drawing methods all end up in one of these two.
%hook NSString

- (CGSize)drawAtPoint:(CGPoint)point forWidth:(CGFloat)width withFont:(UIFont *)font lineBreakMode:(int)mode letterSpacing:(CGFloat)spacing includeEmoji:(BOOL)emoji {
	BOOL changed = beginText(point);
	CGSize size = %orig;
	if (changed) endText();
	return size;
}

- (CGSize)_drawInRect:(CGRect)rect withFont:(UIFont *)font lineBreakMode:(int)mode alignment:(int)alignment lineSpacing:(int)spacing includeEmoji:(BOOL)emoji truncationRect:(CGRect *)truncation {
	BOOL changed = beginText(rect.origin);
	CGSize size = %orig;
	if (changed) endText();
	return size;
}

%end

%end

#pragma mark - Start

static void respring(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
	UIApplication *springBoard = [UIApplication sharedApplication];
	if ([springBoard respondsToSelector:@selector(relaunchSpringBoard)]) [springBoard relaunchSpringBoard];
}

%ctor {
	@autoreleasepool {
		NSBundle *app = [NSBundle mainBundle];
		NSString *bundleID = app.bundleIdentifier;
		if (!bundleID || ![app.bundlePath hasSuffix:@".app"]) return;  // UIKit is in some daemons too
		BOOL springBoard = [bundleID isEqualToString:@"com.apple.springboard"];
		if (springBoard) {
			CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, respring,
			                                CFSTR(D6_RESPRING), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
		}

		NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:D6_SETTINGS_PATH];
		if (!D6Flag(settings, @"enabled", YES)) return;
		if (!springBoard && !D6Flag(settings, D6AppKey(bundleID), D6AppStartsOn(bundleID))) return;

		D6LoadTheme(settings[@"theme"]);
		if (D6Flag(settings, @"alerts", YES)) %init(Alerts);
		if (D6Flag(settings, @"keyboard", YES)) %init(Keyboard);
		if (springBoard) return;  // the home screen is dark already

		sGetFillColor = (D6GetColor)dlsym(RTLD_DEFAULT, "CGContextGetFillColorAsColor");
		%init(Apps);
		[[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil
		                                              usingBlock:^(NSNotification *note) {
			// The status bar copies the navigation bar. This is its color while there isn't one.
			[[UIApplication sharedApplication] _setDefaultTopNavBarTintColor:D6BarColor];
		}];
	}
}
