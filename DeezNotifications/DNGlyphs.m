#import "DNGlyphs.h"
#import "DNFolders.h"
#import "DNIcons.h"

// The previews and tests point this at an unpacked system.
#ifndef DN_SYSTEM_ROOT
#define DN_SYSTEM_ROOT @""
#endif

@interface UIImage (DeezNotificationsPrivate)
+ (UIImage *)kitImageNamed:(NSString *)name;
@end

static const CGFloat kGlyphWidth = 28, kGlyphHeight = 21, kGlow = 4;
// Small status bar glyphs may grow a little. More than this looks blurry.
static const CGFloat kMostGrowth = 1.4;

UIImage *DNSystemImage(NSString *folder, NSString *name) {
	if (!folder) {
		if (![UIImage respondsToSelector:@selector(kitImageNamed:)]) return nil;
		return [UIImage kitImageNamed:[name stringByAppendingString:@".png"]];
	}
	NSString *base = [[DN_SYSTEM_ROOT stringByAppendingString:folder] stringByAppendingPathComponent:name];
	BOOL pad = [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad;
	NSArray *devices = pad ? @[ @"~ipad", @"", @"~iphone" ] : @[ @"~iphone", @"", @"~ipad" ];
	NSArray *scales = [UIScreen mainScreen].scale > 1 ? @[ @"@2x", @"" ] : @[ @"", @"@2x" ];
	for (NSString *scale in scales) {
		for (NSString *device in devices) {
			NSString *path = [NSString stringWithFormat:@"%@%@%@.png", base, scale, device];
			if (![[NSFileManager defaultManager] fileExistsAtPath:path]) continue;
			UIImage *image = [UIImage imageWithContentsOfFile:path];
			if (image) return [UIImage imageWithCGImage:image.CGImage scale:scale.length ? 2 : 1
			                                orientation:UIImageOrientationUp];
		}
	}
	return nil;
}

// Turns a glyph into a plain shape, cropped to its edges. System glyphs carry their own dark shadow.
// In a light glyph only the bright pixels count, which leaves the shadow out. In a dark one, all do.
static UIImage *Shape(UIImage *image, BOOL dark) {
	size_t width = CGImageGetWidth(image.CGImage), height = CGImageGetHeight(image.CGImage);
	if (!width || !height || width > 1024 || height > 1024) return nil;
	NSMutableData *data = [NSMutableData dataWithLength:width * height * 4];
	unsigned char *pixels = data.mutableBytes;
	CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, rgb,
	                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(rgb);
	if (!context) return nil;
	CGContextDrawImage(context, CGRectMake(0, 0, width, height), image.CGImage);

	unsigned char most = 0;
	for (size_t i = 0; i < width * height; i++) {
		unsigned char *p = pixels + i * 4, value = dark ? p[3] : MAX(p[0], MAX(p[1], p[2]));
		p[3] = value;
		most = MAX(most, value);
	}
	size_t left = width, right = 0, top = height, bottom = 0;
	for (size_t i = 0; i < width * height && most; i++) {
		unsigned char *p = pixels + i * 4, value = p[3] * 255 / most;
		p[0] = p[1] = p[2] = p[3] = value;
		if (value < 40) continue;
		size_t x = i % width, y = i / width;
		left = MIN(left, x), right = MAX(right, x), top = MIN(top, y), bottom = MAX(bottom, y);
	}
	UIImage *result = nil;
	if (most && right >= left) {
		CGImageRef whole = CGBitmapContextCreateImage(context);
		CGImageRef part = CGImageCreateWithImageInRect(whole, CGRectMake(left, top, right - left + 1, bottom - top + 1));
		result = [UIImage imageWithCGImage:part scale:image.scale orientation:UIImageOrientationUp];
		CGImageRelease(part);
		CGImageRelease(whole);
	}
	CGContextRelease(context);
	return result;
}

static UIImage *DrawnShape(NSString *tileID) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(kGlyphHeight, kGlyphHeight), NO, 0);
	[[UIColor whiteColor] set];
	DNDrawIcon(tileID, UIGraphicsGetCurrentContext(), CGRectMake(0, 0, kGlyphHeight, kGlyphHeight));
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

static UIImage *TileShape(NSString *tileID, BOOL on) {
	// Folder, name, and whether the glyph is dark. The first one that exists wins.
	NSArray *choices = @{
		@"wifi" : @[ @[ DN_WIFI_SETTINGS, @"Wi-Fi White 3", @NO ], @[ @"", @"WhiteOnBlackEtch_3_WifiBars", @NO ] ],
		@"bluetooth" : @[ @[ @"", @"WhiteOnBlackEtch_BluetoothConnected", @NO ] ],
		@"airplane" : @[ @[ DN_SETUP, @"AirplaneMode", @NO ], @[ @"", @"WhiteOnBlackEtch_Airplane", @NO ] ],
		@"data" : @[ @[ @"", @"WhiteOnBlackEtch_DataTypeLTE_2only_", @NO ], @[ @"", @"WhiteOnBlackEtch_DataTypeLTE", @NO ],
		             @[ @"", @"WhiteOnBlackEtch_DataTypeUMTS", @NO ] ],
		@"location" : @[ @[ @"", @"WhiteOnBlackEtch_Location", @NO ], @[ @"", @"UIButtonBarLocate", @NO ] ],
		@"rotation" : @[ @[ @"", @"WhiteOnBlackEtch_RotationLock", @NO ] ],
		// The bell from the ringer switch's own pop-up, struck through while muted.
		@"mute" : @[ @[ DN_SPRINGBOARD, on ? @"silent" : @"ring", @NO ] ],
		@"flashlight" : @[ @[ DN_PHOTOS, @"PLCameraFlashIcon_2only_", @YES ], @[ DN_PHOTOS, @"PLCameraFlashIcon", @YES ] ],
		@"reboot" : @[ @[ @"", @"UIButtonBarRefresh", @NO ] ],
		// iOS 6 has nothing for respring or power off, so DNIcons draws those.
	}[tileID];
	for (NSArray *choice in choices) {
		NSString *folder = choice[0];
		UIImage *image = DNSystemImage(folder.length ? folder : nil, choice[1]);
		UIImage *shape = image ? Shape(image, [choice[2] boolValue]) : nil;
		if (shape) return shape;
	}
	return DrawnShape(tileID);
}

static UIImage *Fill(UIImage *shape, CGSize size, CGFloat margin, NSArray *colors, UIColor *shadow, CGSize offset, CGFloat blur) {
	CGRect box = CGRectMake(margin, margin, size.width, size.height);
	CGSize whole = CGSizeMake(size.width + 2 * margin, size.height + 2 * margin);
	UIGraphicsBeginImageContextWithOptions(whole, NO, 0);
	CGContextRef context = UIGraphicsGetCurrentContext();
	CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
	[shape drawInRect:box];
	CGContextSetBlendMode(context, kCGBlendModeSourceIn);
	CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
	NSArray *stops = @[ (id)[colors[0] CGColor], (id)[[colors lastObject] CGColor] ];
	CGGradientRef gradient = CGGradientCreateWithColors(rgb, (__bridge CFArrayRef)stops, NULL);
	// Source-in works on what each call covers, so paint the gradient as one layer.
	CGContextBeginTransparencyLayer(context, NULL);
	CGContextSetBlendMode(context, kCGBlendModeNormal);
	CGContextDrawLinearGradient(context, gradient, CGPointMake(0, margin), CGPointMake(0, margin + size.height),
	                            kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
	CGContextEndTransparencyLayer(context);
	CGGradientRelease(gradient);
	CGColorSpaceRelease(rgb);
	UIImage *filled = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (!shadow) return filled;

	UIGraphicsBeginImageContextWithOptions(whole, NO, 0);
	CGContextSetShadowWithColor(UIGraphicsGetCurrentContext(), offset, blur, shadow.CGColor);
	[filled drawAtPoint:CGPointZero];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

UIImage *DNTileGlyph(NSString *tileID, DNGlyphState state) {
	static NSMutableDictionary *cache;
	if (!cache) cache = [NSMutableDictionary dictionary];
	NSString *key = [NSString stringWithFormat:@"%@ %d", tileID, state];
	if (cache[key]) return cache[key];

	UIImage *shape = TileShape(tileID, state == DNGlyphOn);
	CGFloat growth = MIN(kMostGrowth, MIN(kGlyphWidth / shape.size.width, kGlyphHeight / shape.size.height));
	CGSize size = CGSizeMake(roundf(shape.size.width * growth), roundf(shape.size.height * growth));

	// Like a tab bar: embossed grey when off, lit from behind when on.
	NSArray *colors = @[ [UIColor colorWithWhite:0.86 alpha:1], [UIColor colorWithWhite:0.56 alpha:1] ];
	UIColor *shadow = [UIColor colorWithWhite:0 alpha:0.9];
	CGSize offset = CGSizeMake(0, -1);
	CGFloat blur = 0;
	if (state != DNGlyphOff) {
		BOOL on = state == DNGlyphOn;
		colors = on ? @[ [UIColor colorWithRed:0.80 green:0.93 blue:1 alpha:1], [UIColor colorWithRed:0.16 green:0.55 blue:0.95 alpha:1] ]
		            : @[ [UIColor colorWithRed:1 green:0.80 blue:0.76 alpha:1], [UIColor colorWithRed:0.90 green:0.16 blue:0.10 alpha:1] ];
		shadow = on ? [UIColor colorWithRed:0.20 green:0.60 blue:1 alpha:0.75] : [UIColor colorWithRed:1 green:0.20 blue:0.10 alpha:0.75];
		offset = CGSizeZero;
		blur = kGlow;
	}
	return cache[key] = Fill(shape, size, kGlow, colors, shadow, offset, blur);
}

UIImage *DNSystemTemplate(NSString *folder, NSString *name, UIColor *color) {
	UIImage *image = DNSystemImage(folder, name), *shape = image ? Shape(image, NO) : nil;
	return shape ? Fill(shape, shape.size, 0, @[ color, color ], nil, CGSizeZero, 0) : nil;
}
