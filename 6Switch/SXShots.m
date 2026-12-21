#import "SXShots.h"

#ifndef SX_SHOTS_FOLDER
#define SX_SHOTS_FOLDER @"/var/mobile/Library/Caches/com.andrewcolumbus.6switch"
#endif

static NSCache *cache(void) { // empties itself when memory runs low
	static NSCache *shots;
	if (!shots) shots = [[NSCache alloc] init];
	return shots;
}

static dispatch_queue_t queue(void) { // one at a time, so a delete always follows an earlier save
	static dispatch_queue_t shots;
	if (!shots) shots = dispatch_queue_create("com.andrewcolumbus.6switch.shots", DISPATCH_QUEUE_SERIAL);
	return shots;
}

static NSString *file(NSString *identifier) {
	NSString *name = [identifier stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
	return [[SX_SHOTS_FOLDER stringByAppendingPathComponent:name] stringByAppendingPathExtension:@"jpg"];
}

static BOOL isBlank(UIImage *image) {
	enum { Side = 12 };
	unsigned char pixels[Side * Side * 4] = {0};
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixels, Side, Side, 8, Side * 4, space, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(space);
	if (!context) return YES;
	CGContextDrawImage(context, CGRectMake(0, 0, Side, Side), image.CGImage);
	CGContextRelease(context);
	for (int i = 0; i < Side * Side * 4; i++) {
		if (i % 4 != 3 && pixels[i] > 4) return NO;
	}
	return YES;
}

UIImage *SXShotPrepare(UIImage *screen, int orientation, CGSize size, CGFloat scale) {
	if (!screen.CGImage || isBlank(screen)) return nil;
	// The screen is always captured as if held upright.
	UIImageOrientation turn = UIImageOrientationUp;
	if (orientation == UIInterfaceOrientationPortraitUpsideDown) turn = UIImageOrientationDown;
	else if (orientation == UIInterfaceOrientationLandscapeRight) turn = UIImageOrientationLeft;
	else if (orientation == UIInterfaceOrientationLandscapeLeft) turn = UIImageOrientationRight;
	UIImage *upright = [UIImage imageWithCGImage:screen.CGImage scale:1 orientation:turn];

	CGFloat fit = MAX(size.width / upright.size.width, size.height / upright.size.height);
	CGSize fill = CGSizeMake(upright.size.width * fit, upright.size.height * fit);
	UIGraphicsBeginImageContextWithOptions(size, YES, scale);
	CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationHigh);
	[upright drawInRect:CGRectMake((size.width - fill.width) / 2, 0, fill.width, fill.height)];
	UIImage *shot = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return shot;
}

void SXShotSave(NSString *identifier, UIImage *screen, int orientation, CGSize size) {
	CGFloat scale = [UIScreen mainScreen].scale;
	dispatch_async(queue(), ^{
		UIImage *shot = SXShotPrepare(screen, orientation, size, scale);
		if (!shot) return;
		dispatch_async(dispatch_get_main_queue(), ^{ [cache() setObject:shot forKey:identifier]; });
		[[NSFileManager defaultManager] createDirectoryAtPath:SX_SHOTS_FOLDER withIntermediateDirectories:YES attributes:nil error:NULL];
		[UIImageJPEGRepresentation(shot, 0.8) writeToFile:file(identifier) atomically:YES];
	});
}

UIImage *SXShotLoad(NSString *identifier) {
	UIImage *shot = [cache() objectForKey:identifier];
	if (shot) return shot;
	shot = [UIImage imageWithContentsOfFile:file(identifier)];
	if (shot) [cache() setObject:shot forKey:identifier];
	return shot;
}

void SXShotDelete(NSString *identifier) {
	[cache() removeObjectForKey:identifier];
	dispatch_async(queue(), ^{
		[[NSFileManager defaultManager] removeItemAtPath:file(identifier) error:NULL];
		dispatch_async(dispatch_get_main_queue(), ^{ [cache() removeObjectForKey:identifier]; });
	});
}
