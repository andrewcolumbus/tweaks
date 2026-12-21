#include "Clock.h"
#include <math.h>
#include <stdlib.h>

// Measured from the icons in iOS 6.1.3 and 6.1.6.
static const LCIcon kIcons[] = {
	{"icon~iphone.png", 59, 60, 1, {29.5, 29.5}, {12.7, 0, 1.8}, {17.5, 0, 1.8}, {21.5, 0, 0.9}, false, 9, 13},
	{"icon@2x~iphone.png", 118, 120, 2, {29.75, 29}, {12.7, 0, 1.8}, {16.75, 0, 1.8}, {21, 0, 0.45}, false, 19, 27},
	{"icon~ipad.png", 74, 76, 1, {37, 37}, {18.1, 4.2, 1.6}, {21.3, 4.5, 1.9}, {18.5, 8.5, 1}, true, 0, 0},
	{"icon@2x~ipad.png", 148, 152, 2, {37, 37}, {18.1, 4.2, 1.6}, {22, 4.5, 1.9}, {18.5, 8.5, 1}, true, 0, 0},
};

static const CGFloat kHubRadius = 3, kDiscRadius = 2, kShadowDrop = 1.5;
static const double kPaintedTime = (10 * 60 + 15) * 60;

const LCIcon *LCIconForSize(size_t width, size_t height) {
	for (size_t i = 0; i < sizeof(kIcons) / sizeof(*kIcons); i++) {
		if (kIcons[i].width == (int)width && kIcons[i].height == (int)height) return &kIcons[i];
	}
	return NULL;
}

double LCTimeOfDay(double now, double secondsFromGMT) {
	double time = fmod(now + secondsFromGMT, 86400); // absolute time starts at a midnight
	return time < 0 ? time + 86400 : time;
}

int LCMinuteOnDial(double time) {
	return (int)(time / 60) % 720;
}

// Clockwise from 12, in radians. The hour and minute hands step once a minute.
static double HourAngle(double time) {
	return LCMinuteOnDial(time) * 2 * M_PI / 720;
}
static double MinuteAngle(double time) {
	return LCMinuteOnDial(time) % 60 * 2 * M_PI / 60;
}
static double SecondAngle(double time) {
	return fmod(time, 60) * 2 * M_PI / 60;
}

#pragma mark - Erasing

// x and y are points from the centre of the dial.
static bool IsNear(LCHand hand, double angle, double x, double y, double margin) {
	double along = x * sin(angle) - y * cos(angle), across = x * cos(angle) + y * sin(angle);
	return along > -hand.tail - margin && along < hand.length + margin && fabs(across) < hand.width / 2 + margin;
}

static bool IsPainted(const LCIcon *icon, double x, double y) {
	double hour = HourAngle(kPaintedTime), minute = MinuteAngle(kPaintedTime);
	if (!icon->railway) {
		LCHand minuteHand = icon->minute;
		return hypot(x, y) < kHubRadius + 1 || IsNear(icon->hour, hour, x, y, 1.3) ||
		       // The 3 starts right after the minute hand, so don't go past its end.
		       (x > 0 && x < minuteHand.length && fabs(y) < minuteHand.width / 2 + 1.3) ||
		       (y < 0 && y > -icon->second.length - 0.5 && fabs(x) < 0.75);
	}
	for (int shadow = 0; shadow <= 1; shadow++) {
		double margin = shadow ? 2.8 : 0.8, up = y - shadow * kShadowDrop;
		if (IsNear(icon->hour, hour, x, up, margin) || IsNear(icon->minute, minute, x, up, margin) ||
		    IsNear(icon->second, 0, x, up, margin) ||
		    hypot(x, up + icon->second.length) < kDiscRadius + margin) return true;
	}
	return false;
}

static uint8_t *PixelAt(const LCIcon *icon, uint8_t *pixels, size_t bytesPerRow, double x, double y) {
	int column = (int)((icon->center.x + x) * icon->scale), row = (int)((icon->center.y + y) * icon->scale);
	return pixels + row * bytesPerRow + column * 4;
}

static bool HasPaintedHands(const LCIcon *icon, uint8_t *pixels, size_t bytesPerRow) {
	double hour = HourAngle(kPaintedTime);
	const uint8_t *minute = PixelAt(icon, pixels, bytesPerRow, 10, 0);
	const uint8_t *opposite = PixelAt(icon, pixels, bytesPerRow, -10, 0);
	const uint8_t *hourHand = PixelAt(icon, pixels, bytesPerRow, 8 * sin(hour), -8 * cos(hour));
	const uint8_t *second = PixelAt(icon, pixels, bytesPerRow, 0, -9);
	return minute[1] < 60 && opposite[1] > 180 && hourHand[1] < 60 && second[0] > second[1] + 80;
}

// The second hand is a see-through red line one pixel wide, so the 12 can be worked out from under it.
// The line gets fainter towards its tip. Two rows below the 12 show how quickly.
static void UncoverDigits(const LCIcon *icon, uint8_t *pixels, size_t bytesPerRow) {
	int middle = (int)(icon->center.x * icon->scale);
	double opacity[2];
	for (int i = 0; i < 2; i++) {
		const uint8_t *p = pixels + (icon->digitsBottom + 1 + 4 * i) * bytesPerRow + middle * 4;
		opacity[i] = 1 - (double)p[1] / p[1 + 3 * 4]; // against the clean face three pixels away
	}
	for (int row = icon->digitsTop; row <= icon->digitsBottom; row++) {
		uint8_t *p = pixels + row * bytesPerRow + middle * 4;
		double line = opacity[0] + (opacity[1] - opacity[0]) * (row - icon->digitsBottom - 1) / 4;
		p[0] = p[1] = p[2] = fmin(255, p[1] / (1 - line));
		for (int side = -4; side <= 4; side += 8) p[side + 1] = p[side + 2] = p[side]; // a pink tint
	}
}

bool LCEraseHands(const LCIcon *icon, uint8_t *pixels, size_t bytesPerRow) {
	if (!HasPaintedHands(icon, pixels, bytesPerRow)) return false;
	int width = icon->width, height = icon->height;
	bool *painted = calloc(width * height, sizeof(bool));
	if (!painted) return false;

	if (icon->digitsTop) UncoverDigits(icon, pixels, bytesPerRow);
	for (int row = 0; row < height; row++) {
		if (icon->digitsTop && row >= icon->digitsTop && row <= icon->digitsBottom) continue;
		for (int column = 0; column < width; column++) {
			double x = (column + 0.5) / icon->scale - icon->center.x, y = (row + 0.5) / icon->scale - icon->center.y;
			painted[row * width + column] = IsPainted(icon, x, y);
		}
	}

	// Both dials are symmetrical, so copy from the other side where that side is clean. The 9 and the 3
	// aren't, so on the iPhone's dial stop short of the 9. The face is plain between it and the middle.
	int mirror = (int)(icon->center.x * icon->scale * 2) - 1;
	int nearest = icon->railway ? 0 : (int)((icon->center.x - 12) * icon->scale);
	for (int row = 0; row < height; row++) {
		uint32_t *line = (uint32_t *)(pixels + row * bytesPerRow);
		bool *mark = painted + row * width;
		for (int column = 0; column <= mirror / 2; column++) {
			int other = mirror - column;
			if (other >= width || mark[column] == mark[other]) continue;
			if (mark[column]) line[column] = line[other];
			else line[other] = line[column > nearest ? column : nearest];
			mark[column] = mark[other] = false;
		}
	}

	// Blend across what is left, which is only the middle of the dial.
	for (int row = 0; row < height; row++) {
		uint8_t *line = pixels + row * bytesPerRow;
		bool *mark = painted + row * width;
		for (int start = 1; start < width; start++) {
			if (!mark[start]) continue;
			int end = start;
			while (end < width - 1 && mark[end]) end++;
			const uint8_t *from = line + (start - 1) * 4, *to = line + end * 4;
			for (int column = start; column < end; column++) {
				double t = (double)(column - start + 1) / (end - start + 1);
				for (int c = 0; c < 4; c++) line[column * 4 + c] = lround(from[c] + (to[c] - from[c]) * t);
			}
			start = end;
		}
	}
	free(painted);
	return true;
}

bool LCIsSamePicture(const LCIcon *icon, const uint8_t *a, const uint8_t *b) {
	int bytes = icon->width * icon->height * 4;
	long difference = 0;
	for (int i = 0; i < bytes; i++) difference += abs(a[i] - b[i]);
	return difference < 4L * bytes;
}

#pragma mark - Drawing

static void StrokeHand(CGContextRef context, LCHand hand, double angle) {
	CGContextMoveToPoint(context, -hand.tail * sin(angle), hand.tail * cos(angle));
	CGContextAddLineToPoint(context, hand.length * sin(angle), -hand.length * cos(angle));
	CGContextStrokePath(context);
}

// Core Graphics shadows point a different way in UIKit's contexts, so build a soft one from strokes.
static void DrawShadow(CGContextRef context, LCHand hand, double angle, bool disc) {
	static const CGFloat opacity[] = {0.04, 0.07, 0.11, 0.14, 0.10};
	CGContextSaveGState(context);
	CGContextTranslateCTM(context, 0, kShadowDrop);
	CGContextSetLineCap(context, kCGLineCapRound);
	for (int i = 0; i < 5; i++) {
		CGFloat spread = 2 - 0.5 * i; // from the outside in
		CGContextSetRGBStrokeColor(context, 0, 0, 0, opacity[i]);
		CGContextSetLineWidth(context, hand.width / 2 + 2 * spread);
		StrokeHand(context, hand, angle);
		if (!disc) continue;
		CGFloat radius = kDiscRadius - 1 + spread;
		CGContextSetRGBFillColor(context, 0, 0, 0, opacity[i]);
		CGContextFillEllipseInRect(context, CGRectMake(hand.length * sin(angle) - radius,
		                                               -hand.length * cos(angle) - radius, 2 * radius, 2 * radius));
	}
	CGContextRestoreGState(context);
}

void LCDrawHands(const LCIcon *icon, CGContextRef context, double time) {
	double hour = HourAngle(time), minute = MinuteAngle(time);
	CGContextSaveGState(context);
	CGContextTranslateCTM(context, icon->center.x, icon->center.y);
	if (icon->railway) {
		DrawShadow(context, icon->hour, hour, false);
		DrawShadow(context, icon->minute, minute, false);
	}
	CGContextSetRGBStrokeColor(context, 0, 0, 0, 1);
	CGContextSetLineWidth(context, icon->hour.width);
	StrokeHand(context, icon->hour, hour);
	CGContextSetLineWidth(context, icon->minute.width);
	StrokeHand(context, icon->minute, minute);
	if (!icon->railway) {
		CGFloat radius = kHubRadius - 0.4;
		CGRect hub = CGRectMake(-radius, -radius, 2 * radius, 2 * radius);
		CGContextSetRGBFillColor(context, 0.95, 0.95, 0.95, 1);
		CGContextFillEllipseInRect(context, hub);
		CGContextSetLineWidth(context, 0.8);
		CGContextStrokeEllipseInRect(context, hub);
	}
	CGContextRestoreGState(context);
}

static void FillCircle(CGContextRef context, CGFloat radius) {
	CGContextFillEllipseInRect(context, CGRectMake(-radius, -radius, 2 * radius, 2 * radius));
}

void LCDrawSecondHand(const LCIcon *icon, CGContextRef context, double time) {
	LCHand hand = icon->second;
	double angle = SecondAngle(time);
	CGContextSaveGState(context);
	CGContextTranslateCTM(context, icon->center.x, icon->center.y);
	if (icon->railway) {
		DrawShadow(context, hand, angle, true);
		CGContextSetRGBStrokeColor(context, 0.80, 0.10, 0.10, 1);
		CGContextSetLineWidth(context, hand.width);
		StrokeHand(context, hand, angle);
		CGContextSetRGBFillColor(context, 0.76, 0.47, 0.47, 1); // the pin
		FillCircle(context, 0.55);
		CGContextTranslateCTM(context, hand.length * sin(angle), -hand.length * cos(angle));
		CGContextSetRGBFillColor(context, 0.82, 0.13, 0.13, 1);
		FillCircle(context, kDiscRadius);
	} else {
		CGContextRotateCTM(context, angle);
		CGContextSetRGBFillColor(context, 0.87, 0, 0, 1);
		CGContextMoveToPoint(context, -hand.width / 2, 0);
		CGContextAddLineToPoint(context, -hand.width * 0.3, -hand.length);
		CGContextAddLineToPoint(context, hand.width * 0.3, -hand.length);
		CGContextAddLineToPoint(context, hand.width / 2, 0);
		CGContextFillPath(context);
		CGContextSetRGBFillColor(context, 0.95, 0.15, 0.15, 1);
		FillCircle(context, 0.8);
	}
	CGContextRestoreGState(context);
}
