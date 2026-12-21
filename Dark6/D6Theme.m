#import "D6Theme.h"
#import <objc/runtime.h>

const D6Palette *D6Current;
UIColor *D6BaseColor, *D6GroupColor, *D6CellColor, *D6BarColor, *D6SeparatorColor, *D6NoColor;

static UIColor *immortal(D6RGB c, CGFloat alpha) {
	Class class = NSClassFromString(@"UICachedDeviceRGBColor") ?: [UIColor class];
	return [[class alloc] initWithRed:c.r green:c.g blue:c.b alpha:alpha];
}

void D6LoadTheme(NSString *name) {
	D6Theme theme = D6ThemeDark;
	if ([name isEqual:@"oled"]) theme = D6ThemeOLED;
	if ([name isEqual:@"blue"]) theme = D6ThemeBlue;
	D6Current = D6PaletteForTheme(theme);
	D6BaseColor = immortal(D6Current->base, 1);
	D6GroupColor = immortal(D6Current->group, 1);
	D6CellColor = immortal(D6Current->cell, 1);
	D6BarColor = immortal(D6Current->bar, 1);
	D6SeparatorColor = immortal(D6Current->separator, 1);
	D6NoColor = immortal((D6RGB){ 0, 0, 0 }, 0);
}

BOOL D6ReadColor(CGColorRef color, D6RGB *rgb, CGFloat *alpha) {
	if (!color) return NO;
	const CGFloat *c = CGColorGetComponents(color);
	switch (CGColorSpaceGetModel(CGColorGetColorSpace(color))) {
		case kCGColorSpaceModelMonochrome: *rgb = (D6RGB){ c[0], c[0], c[0] }; break;
		case kCGColorSpaceModelRGB: *rgb = (D6RGB){ c[0], c[1], c[2] }; break;
		default: return NO;
	}
	*alpha = CGColorGetAlpha(color);
	return YES;
}

static CGColorRef create(CGColorRef color, bool (*change)(const D6Palette *, D6RGB *)) {
	D6RGB rgb;
	CGFloat alpha;
	if (!D6ReadColor(color, &rgb, &alpha) || alpha <= 0 || !change(D6Current, &rgb)) return NULL;
	static CGColorSpaceRef space;
	if (!space) space = CGColorSpaceCreateDeviceRGB();
	return CGColorCreate(space, (CGFloat[]){ rgb.r, rgb.g, rgb.b, alpha });
}

static UIColor *changed(UIColor *color, bool (*change)(const D6Palette *, D6RGB *)) {
	CGColorRef new = create(color.CGColor, change);
	if (!new) return color;
	UIColor *result = [UIColor colorWithCGColor:new];
	CGColorRelease(new);
	return result;
}

CGColorRef D6CreateDarkBackground(CGColorRef color) { return create(color, D6DarkenBackground); }
CGColorRef D6CreateLightText(CGColorRef color) { return create(color, D6LightenText); }
UIColor *D6DarkBackground(UIColor *color) { return changed(color, D6DarkenBackground); }
UIColor *D6LightText(UIColor *color) { return changed(color, D6LightenText); }
UIColor *D6DarkBar(UIColor *color) { return changed(color, D6DarkenBar); }

// Recolors the blue glass of an alert and keeps its shape, gloss and transparency. The size must
// stay the same, because UIAlertView stretches the image by hand.
UIImage *D6AlertImage(UIImage *image) {
	static char key;
	if (!image) return nil;
	UIImage *dark = objc_getAssociatedObject(image, &key);
	if (dark) return dark;

	CGRect all = { CGPointZero, image.size };
	UIGraphicsBeginImageContextWithOptions(all.size, NO, image.scale);
	CGContextRef context = UIGraphicsGetCurrentContext();
	[image drawInRect:all];
	[D6CellColor setFill];
	CGContextSetBlendMode(context, kCGBlendModeColor);
	CGContextFillRect(context, all);
	[[UIColor colorWithWhite:D6Current->alert alpha:1] setFill];
	CGContextSetBlendMode(context, kCGBlendModeMultiply);
	CGContextFillRect(context, all);
	[image drawInRect:all blendMode:kCGBlendModeDestinationIn alpha:1];
	dark = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (!dark) return image;
	objc_setAssociatedObject(image, &key, dark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	return dark;
}
