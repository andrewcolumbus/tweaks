// Built and run by test_liveclock.py.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#import "liveclock_icon.h"

static int failures = 0;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

// Compares only the part inside the numerals, unless told to look at everything.
static int LargestDifference(const LCIcon *icon, CGContextRef a, CGContextRef b, double radius) {
	const uint8_t *p = CGBitmapContextGetData(a), *q = CGBitmapContextGetData(b);
	int largest = 0;
	for (int i = 0; i < icon->width * icon->height * 4; i++) {
		double x = (i / 4 % icon->width + 0.5) / icon->scale - icon->center.x;
		double y = (i / 4 / icon->width + 0.5) / icon->scale - icon->center.y;
		if (hypot(x, y) < radius && abs(p[i] - q[i]) > largest) largest = abs(p[i] - q[i]);
	}
	return largest;
}

static bool IsDark(const LCIcon *icon, CGContextRef c, double degrees, double radius) {
	double x = icon->center.x + radius * sin(degrees * M_PI / 180), y = icon->center.y - radius * cos(degrees * M_PI / 180);
	const uint8_t *p = CGBitmapContextGetData(c);
	return p[((int)(y * icon->scale) * icon->width + (int)(x * icon->scale)) * 4 + 1] < 90;
}

int main(void) {
	int sizes[4][2] = {{59, 60}, {118, 120}, {74, 76}, {148, 152}};
	for (int i = 0; i < 4; i++) {
		const LCIcon *icon = LCIconForSize(sizes[i][0], sizes[i][1]);
		CHECK(icon != NULL);
		size_t bytes = icon->width * 4;
		CGContextRef painted = DrawStandIn(icon, true), clean = DrawStandIn(icon, false);

		CHECK(LCEraseHands(icon, CGBitmapContextGetData(painted), bytes));
		CHECK(LargestDifference(icon, painted, clean, icon->railway ? 22 : 17) <= 3);

		// Nothing to erase: the pixels must stay exactly as they were, as with a themed icon.
		CGContextRef themed = DrawStandIn(icon, false);
		CHECK(!LCEraseHands(icon, CGBitmapContextGetData(themed), bytes));
		CHECK(LargestDifference(icon, themed, clean, 1000) == 0);

		// A theme with a dial in the same place is still a different picture.
		CGContextRef copy = DrawStandIn(icon, true), original = DrawStandIn(icon, true);
		CHECK(LCIsSamePicture(icon, CGBitmapContextGetData(original), CGBitmapContextGetData(copy)));
		CGContextSetRGBFillColor(copy, 0.2, 0.4, 0.8, 1);
		CGContextFillEllipseInRect(copy, CGRectMake(5, 5, 50, 50));
		CHECK(!LCIsSamePicture(icon, CGBitmapContextGetData(original), CGBitmapContextGetData(copy)));
		CGContextRelease(copy);
		CGContextRelease(original);

		// 4:40 in the afternoon: the minute hand is at the 8, and the hour hand is between 4 and 5.
		LCDrawHands(icon, painted, (16 * 60 + 40) * 60);
		CHECK(IsDark(icon, painted, 240, 10) && IsDark(icon, painted, 140, 10));
		CHECK(IsDark(icon, painted, 240, 15) && !IsDark(icon, painted, 307.5, 10) && !IsDark(icon, painted, 90, 10));
		CGContextRelease(painted);
		CGContextRelease(clean);
		CGContextRelease(themed);
	}
	CHECK(LCIconForSize(29, 29) == NULL && LCIconForSize(58, 58) == NULL); // Spotlight

	// Absolute time 0 was midnight in Greenwich, 7 pm in New York and 5:30 am in India.
	CHECK(LCTimeOfDay(0, 0) == 0);
	CHECK(LCTimeOfDay(0, -5 * 3600) == 19 * 3600);
	CHECK(LCTimeOfDay(0, 5.5 * 3600) == 5.5 * 3600);
	CHECK(LCTimeOfDay(86400 * 9000.0 + 61, 0) == 61);
	CHECK(LCTimeOfDay(-1, 0) == 86399); // a device with a flat battery can wake up before 2001
	CHECK(LCMinuteOnDial(0) == 0 && LCMinuteOnDial(12 * 3600) == 0 && LCMinuteOnDial(86399) == 719);
	CHECK(LCMinuteOnDial(59.9) == 0 && LCMinuteOnDial(60) == 1);
	return failures != 0;
}
