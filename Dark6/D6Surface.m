#import "D6Surface.h"
#import "D6Theme.h"
#import <objc/runtime.h>

static char kDarkened;

void D6SetDarkened(UIView *view, BOOL darkened) {
	if (!darkened && !objc_getAssociatedObject(view, &kDarkened)) return;
	objc_setAssociatedObject(view, &kDarkened, darkened ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

typedef struct { __unsafe_unretained Class classes[16]; int count; } ClassList;

static BOOL isAny(UIView *view, const ClassList *list) {
	for (int i = 0; i < list->count; i++) {
		if ([view isKindOfClass:list->classes[i]]) return YES;
	}
	return NO;
}

static ClassList find(NSArray *names) {
	ClassList list = { .count = 0 };
	for (NSString *name in names) {
		Class class = NSClassFromString(name);
		if (class) list.classes[list.count++] = class;
	}
	return list;
}

BOOL D6KeepsBackground(UIView *view) {
	static ClassList keep;
	if (!keep.count) {
		// Image views, because a dark logo may need its white. Text fields, because their white box
		// is a picture. Web pages choose their own colors.
		keep = find(@[ @"UIImageView", @"UITextField", @"UIWebDocumentView", @"UIKeyboard", @"UIPeripheralHostView" ]);
	}
	return isAny(view, &keep);
}

// Views that draw their own background and already pick text that suits it.
static BOOL drawsItsOwn(UIView *view) {
	static ClassList own;
	if (!own.count) {
		own = find(@[ @"UINavigationBar", @"UIToolbar", @"UITabBar", @"UISearchBar", @"UISegmentedControl",
		              @"UIAlertView", @"UIActionSheet", @"UIModalView", @"UIPickerView", @"UIDatePicker",
		              @"UIWebDocumentView", @"UIKeyboard", @"UIPeripheralHostView", @"UIStatusBar" ]);
	}
	if (isAny(view, &own)) return YES;
	if ([view isKindOfClass:[UIImageView class]]) return [(UIImageView *)view image] != nil;
	if ([view isKindOfClass:[UIButton class]]) return [(UIButton *)view currentBackgroundImage] != nil;
	if ([view isKindOfClass:[UITextField class]]) {
		UITextField *field = (UITextField *)view;
		return field.borderStyle != UITextBorderStyleNone || field.background != nil;
	}
	return NO;
}

typedef enum { Nothing, Unknown, Light, Dark } Surface;

static Surface surfaceOf(UIView *view) {
	static Class roundedButton;
	if (!roundedButton) roundedButton = NSClassFromString(@"UIRoundedRectButton");
	if (drawsItsOwn(view)) return Unknown;
	if ([view isKindOfClass:roundedButton]) return Dark;

	UIColor *color = view.backgroundColor;
	if (!color) return Nothing;
	// A grouped cell keeps the color it was given. Only the drawing of it is darkened.
	if ([view isKindOfClass:[UITableViewCell class]]) color = D6DarkBackground(color);
	D6RGB rgb;
	CGFloat alpha;
	if (!D6ReadColor(color.CGColor, &rgb, &alpha)) return Unknown;
	if (alpha < 0.5) return Nothing;
	return D6Luma(rgb) < D6_DARK_LUMA ? Dark : Light;
}

// Looks at the siblings that are drawn behind view, nearest first.
static Surface surfaceBehind(UIView *view, UIView *parent, UIView **found) {
	NSArray *siblings = parent.subviews;
	NSUInteger index = [siblings indexOfObjectIdenticalTo:view];
	if (index == NSNotFound || index > 60) return Nothing;
	CGRect frame = view.frame;
	CGPoint center = { CGRectGetMidX(frame), CGRectGetMidY(frame) };
	while (index-- > 0) {
		UIView *sibling = siblings[index];
		CGRect other = sibling.frame;
		if (sibling.hidden || sibling.alpha < 0.5 || !CGRectContainsPoint(other, center)) continue;
		if (other.size.width < frame.size.width * 0.6 || other.size.height < frame.size.height * 0.6) continue;
		Surface surface = surfaceOf(sibling);
		if (surface == Nothing) continue;
		*found = sibling;
		return surface;
	}
	return Nothing;
}

static Surface findSurface(UIView *view, UIView **found) {
	*found = view;
	Surface surface = surfaceOf(view);
	for (UIView *parent = view.superview; parent && surface == Nothing; parent = parent.superview) {
		surface = surfaceBehind(view, parent, found);
		if (surface == Nothing) {
			*found = parent;
			surface = surfaceOf(parent);
		}
		view = parent;
	}
	return surface;
}

BOOL D6IsOnDark(UIView *view) {
	UIView *found;
	return findSurface(view, &found) == Dark;
}

BOOL D6IsOnDarkened(UIView *view) {
	UIView *found;
	return view.superview && findSurface(view.superview, &found) == Dark &&
	       objc_getAssociatedObject(found, &kDarkened) != nil;
}

BOOL D6PixelLuma(CGContextRef context, CGPoint point, CGFloat *luma) {
	const uint8_t *data = CGBitmapContextGetData(context);
	if (!data || CGBitmapContextGetBitsPerPixel(context) != 32) return NO;
	// Core Animation draws on iOS 6 into BGRA. Don't guess at any other layout.
	CGBitmapInfo info = CGBitmapContextGetBitmapInfo(context);
	CGImageAlphaInfo alpha = (CGImageAlphaInfo)(info & kCGBitmapAlphaInfoMask);
	if ((info & kCGBitmapByteOrderMask) != kCGBitmapByteOrder32Little) return NO;
	if (alpha != kCGImageAlphaPremultipliedFirst && alpha != kCGImageAlphaNoneSkipFirst) return NO;

	// The transform counts pixels from the bottom left. Rows in memory start at the top.
	CGPoint at = CGPointApplyAffineTransform(point, CGContextGetCTM(context));
	long height = (long)CGBitmapContextGetHeight(context);
	long x = (long)floor(at.x), y = height - 1 - (long)floor(at.y);
	if (x < 0 || y < 0 || x >= (long)CGBitmapContextGetWidth(context) || y >= height) return NO;

	const uint8_t *pixel = data + (size_t)y * CGBitmapContextGetBytesPerRow(context) + (size_t)x * 4;
	if (alpha == kCGImageAlphaPremultipliedFirst && pixel[3] < 128) return NO;
	*luma = D6Luma((D6RGB){ pixel[2] / 255.0f, pixel[1] / 255.0f, pixel[0] / 255.0f });
	return YES;
}
