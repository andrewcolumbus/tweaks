// Takes the painted hands off Apple's Clock icon and draws new ones. Plain C and Core Graphics,
// so tests/ can run it on a Mac.
#import <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <stdint.h>

// All in points. The tail is the part behind the centre.
typedef struct {
	CGFloat length, tail, width;
} LCHand;

// One of Apple's icons, and where its hands are.
typedef struct {
	const char *file;  // in the Clock app
	int width, height; // pixels
	CGFloat scale;
	CGPoint center;    // points from the top left
	LCHand hour, minute, second;
	bool railway;      // the iPad's dial: flat hands with shadows, and a disc on the second hand
	int digitsTop, digitsBottom; // pixel rows where the second hand crosses the 12, or 0
} LCIcon;

// Returns NULL for any other size, such as the small icon in Spotlight.
const LCIcon *LCIconForSize(size_t width, size_t height);

// Erases the hands. The pixels are RGBA, four bytes each, top row first. Returns false and changes
// nothing if there are no hands at 10:15, which means a theme has replaced the icon.
bool LCEraseHands(const LCIcon *icon, uint8_t *pixels, size_t bytesPerRow);

// Whether two bitmaps of this size show the same picture, give or take rounding.
bool LCIsSamePicture(const LCIcon *icon, const uint8_t *a, const uint8_t *b);

// These draw in points with the origin at the top left, as UIKit does. Time is in seconds since midnight.
void LCDrawHands(const LCIcon *icon, CGContextRef context, double time);
// The second hand can stand between two seconds, so round the time down to make it tick.
void LCDrawSecondHand(const LCIcon *icon, CGContextRef context, double time);

// now is a CFAbsoluteTime.
double LCTimeOfDay(double now, double secondsFromGMT);

// The minute that the hands show, from 0 to 719.
int LCMinuteOnDial(double time);
