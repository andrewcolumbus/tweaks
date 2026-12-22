#import "SXGlyphs.h"

#ifndef SX_SYSTEM_ROOT // the tests use a folder of their own
#define SX_SYSTEM_ROOT @""
#endif

@interface UIImage (SXPrivate)
+ (UIImage *)kitImageNamed:(NSString *)name; // UIKit's own images
@end

static UIImage *systemImage(NSString *path) {
	NSString *base = [SX_SYSTEM_ROOT stringByAppendingString:path];
	for (NSString *ending in @[@"@2x~iphone", @"@2x", @"@2x~ipad", @"~iphone", @"", @"~ipad"]) {
		NSString *file = [NSString stringWithFormat:@"%@%@.png", base, ending];
		if (![[NSFileManager defaultManager] fileExistsAtPath:file]) continue;
		UIImage *image = [UIImage imageWithContentsOfFile:file];
		if (image) return image;
	}
	return nil;
}

// Keeps the bright pixels as a white shape and drops the dark shadow that iOS's images carry.
// Looks only at the part from left, a fraction of the width, then trims the edges.
static UIImage *shape(UIImage *image, CGFloat left) {
	size_t width = CGImageGetWidth(image.CGImage), height = CGImageGetHeight(image.CGImage);
	if (!width || !height || width > 1024 || height > 1024) return nil;
	NSMutableData *data = [NSMutableData dataWithLength:width * height * 4];
	unsigned char *pixels = data.mutableBytes;
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(space);
	if (!context) return nil;
	CGContextDrawImage(context, CGRectMake(0, 0, width, height), image.CGImage);

	size_t minX = width, maxX = 0, minY = height, maxY = 0;
	for (size_t y = 0; y < height; y++) {
		for (size_t x = 0; x < width; x++) {
			unsigned char *p = pixels + (y * width + x) * 4;
			float light = MAX(p[0], MAX(p[1], p[2])) / 255.0f;
			float cover = x < left * width ? 0 : MIN(1, MAX(0, (light - 0.15f) / 0.55f));
			p[0] = p[1] = p[2] = p[3] = (unsigned char)(cover * 255);
			if (cover < 0.2f) continue;
			minX = MIN(minX, x), maxX = MAX(maxX, x), minY = MIN(minY, y), maxY = MAX(maxY, y);
		}
	}
	UIImage *result = nil;
	if (maxX > minX && maxY > minY) {
		CGImageRef whole = CGBitmapContextCreateImage(context);
		CGImageRef part = CGImageCreateWithImageInRect(whole, CGRectMake(minX, minY, maxX - minX + 1, maxY - minY + 1));
		result = [UIImage imageWithCGImage:part];
		CGImageRelease(part);
		CGImageRelease(whole);
	}
	CGContextRelease(context);
	return result;
}

static UIImage *dot(void) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(20, 20), NO, 0);
	[[UIColor whiteColor] setFill];
	[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(4, 4, 12, 12)] fill];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

UIImage *SXToggleGlyph(SXToggle toggle) {
	// The largest clean copy in iOS 6, then the small one from the status bar.
	NSString *large = nil, *small = nil;
	CGFloat left = 0;
	switch (toggle) {
		case SXToggleWiFi:
			large = @"/System/Library/PreferenceBundles/AirPortSettings.bundle/Wi-Fi White 3";
			small = @"WhiteOnBlackEtch_3_WifiBars.png";
			break;
		case SXToggleBluetooth: // a speaker with the Bluetooth symbol to its right
			large = @"/System/Library/PrivateFrameworks/Conference.framework/barBluetooth";
			small = @"WhiteOnBlackEtch_BluetoothConnected.png";
			left = 0.48;
			break;
		case SXToggleAirplane:
			large = @"/Applications/Setup.app/AirplaneMode";
			small = @"WhiteOnBlackEtch_Airplane.png";
			break;
		case SXToggleRotationLock:
			large = @"/System/Library/CoreServices/AssistiveTouch.app/IconRotationLock";
			small = @"WhiteOnBlackEtch_RotationLock.png";
			break;
		default: return dot();
	}
	UIImage *glyph = shape(systemImage(large), left);
	if (!glyph && [UIImage respondsToSelector:@selector(kitImageNamed:)]) glyph = shape([UIImage kitImageNamed:small], 0);
	return glyph ?: dot();
}
