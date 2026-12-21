// DeezNotifications's own icons, drawn as shapes so they stay sharp on every screen. The grid is 24 by 24.
#import "DNIcons.h"

static void Line(CGContextRef c, const CGFloat *p, int points, BOOL closed) {
	CGContextMoveToPoint(c, p[0], p[1]);
	for (int i = 1; i < points; i++) CGContextAddLineToPoint(c, p[2 * i], p[2 * i + 1]);
	if (closed) CGContextClosePath(c);
}
#define PATH(closed, ...) do { const CGFloat p[] = { __VA_ARGS__ }; \
	Line(c, p, sizeof(p) / sizeof(*p) / 2, closed); } while (0)

static void Arc(CGContextRef c, CGFloat x, CGFloat y, CGFloat r, CGFloat from, CGFloat to) {
	CGContextMoveToPoint(c, x + r * cos(from * M_PI / 180), y + r * sin(from * M_PI / 180));
	CGContextAddArc(c, x, y, r, from * M_PI / 180, to * M_PI / 180, 0);
}
// Filling clears the current path, so draw dots before any lines.
static void Dot(CGContextRef c, CGFloat x, CGFloat y, CGFloat r) {
	CGContextFillEllipseInRect(c, CGRectMake(x - r, y - r, 2 * r, 2 * r));
}

void DNDrawIcon(NSString *tileID, CGContextRef c, CGRect rect) {
	CGContextSaveGState(c);
	CGContextTranslateCTM(c, rect.origin.x, rect.origin.y);
	CGContextScaleCTM(c, rect.size.width / 24, rect.size.height / 24);
	CGContextSetLineWidth(c, 2);
	CGContextSetLineCap(c, kCGLineCapRound);
	CGContextSetLineJoin(c, kCGLineJoinRound);

	if ([tileID isEqual:@"wifi"]) { // a mast sending to both sides
		Dot(c, 12, 9, 2.2);
		PATH(NO, 12, 11, 12, 21);
		PATH(NO, 8, 21, 16, 21);
		Arc(c, 12, 9, 5.5, -45, 45);
		Arc(c, 12, 9, 5.5, 135, 225);
		Arc(c, 12, 9, 9.5, -45, 45);
		Arc(c, 12, 9, 9.5, 135, 225);
	} else if ([tileID isEqual:@"bluetooth"]) { // two linked devices
		CGContextAddEllipseInRect(c, CGRectMake(2.5, 8, 8, 8));
		CGContextAddEllipseInRect(c, CGRectMake(13.5, 8, 8, 8));
		PATH(NO, 8, 12, 16, 12);
	} else if ([tileID isEqual:@"airplane"]) { // a paper plane
		PATH(YES, 21, 3, 3, 10.5, 10, 14, 13.5, 21);
		PATH(NO, 21, 3, 10, 14);
	} else if ([tileID isEqual:@"data"]) { // up and down
		PATH(NO, 8, 20, 8, 4);
		PATH(NO, 4, 8, 8, 4, 12, 8);
		PATH(NO, 16, 4, 16, 20);
		PATH(NO, 12, 16, 16, 20, 20, 16);
	} else if ([tileID isEqual:@"location"]) { // crosshair
		Dot(c, 12, 12, 2);
		CGContextAddEllipseInRect(c, CGRectMake(6, 6, 12, 12));
		PATH(NO, 12, 2, 12, 6);
		PATH(NO, 12, 18, 12, 22);
		PATH(NO, 2, 12, 6, 12);
		PATH(NO, 18, 12, 22, 12);
	} else if ([tileID isEqual:@"rotation"]) { // a turning arrow around a phone
		CGContextAddRect(c, CGRectMake(9.5, 7.5, 5, 9));
		Arc(c, 12, 12, 9.5, -60, 200);
		PATH(NO, 0.5, 11.5, 3, 8, 6.5, 10.5);
	} else if ([tileID isEqual:@"mute"]) { // a speaker with a cross
		PATH(YES, 3, 9, 7, 9, 12, 4.5, 12, 19.5, 7, 15, 3, 15);
		PATH(NO, 16, 9.5, 21, 14.5);
		PATH(NO, 21, 9.5, 16, 14.5);
	} else if ([tileID isEqual:@"flashlight"]) { // a torch and its beam
		PATH(YES, 7, 9, 17, 9, 14.5, 13, 14.5, 21.5, 9.5, 21.5, 9.5, 13);
		PATH(NO, 12, 2, 12, 5);
		PATH(NO, 5.5, 3, 7, 5.5);
		PATH(NO, 18.5, 3, 17, 5.5);
	} else if ([tileID isEqual:@"respring"]) { // four home screen icons
		for (int i = 0; i < 4; i++) CGContextAddRect(c, CGRectMake(i % 2 ? 14 : 4, i / 2 ? 14 : 4, 6, 6));
	} else if ([tileID isEqual:@"reboot"]) { // a circular arrow
		Arc(c, 12, 12.5, 8, 20, 320);
		PATH(NO, 19.5, 2.5, 18.5, 7.5, 13.5, 6.5);
	} else if ([tileID isEqual:@"poweroff"]) { // a plug
		PATH(YES, 6, 9, 18, 9, 18, 13, 15, 16.5, 9, 16.5, 6, 13);
		PATH(NO, 9, 9, 9, 3);
		PATH(NO, 15, 9, 15, 3);
		PATH(NO, 12, 16.5, 12, 22);
	}
	CGContextStrokePath(c);
	CGContextRestoreGState(c);
}
