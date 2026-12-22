// A stand-in for Apple's Clock icon, which isn't ours to publish: a dial with something at each hour.
#import "Clock.h"
#include <math.h>

// Returns a new bitmap context, in points from the top left. iOS leaves a clear point above and below.
static CGContextRef DrawStandIn(const LCIcon *icon, bool hands) {
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef c = CGBitmapContextCreate(NULL, icon->width, icon->height, 8, icon->width * 4, space,
	                                       (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	CGContextTranslateCTM(c, 0, icon->height);
	CGContextScaleCTM(c, icon->scale, -icon->scale);
	CGContextSetRGBFillColor(c, 0.1, 0.1, 0.1, 1);
	CGContextFillRect(c, CGRectMake(0, 1, 100, icon->height / icon->scale - 2));
	CGFloat x = icon->center.x, y = icon->center.y;
	CGContextSetRGBFillColor(c, 0.95, 0.95, 0.95, 1);
	CGContextFillEllipseInRect(c, CGRectMake(x - 25, y - 25, 50, 50));
	CGContextSetRGBFillColor(c, 0, 0, 0, 1);
	for (int hour = 0; hour < 12; hour++) {
		double angle = hour * M_PI / 6, radius = icon->railway ? 23.5 : 19;
		CGContextFillEllipseInRect(c, CGRectMake(x + radius * sin(angle) - 1, y - radius * cos(angle) - 1, 2, 2));
	}
	if (hands) {
		LCDrawHands(icon, c, 36900); // 10:15:00
		LCDrawSecondHand(icon, c, 36900);
	}
	return c;
}
