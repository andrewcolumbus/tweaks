// The decisions behind the swipe. Plain C, so tests/ can run it on a Mac.
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdbool.h>

#define EDGE_WIDTH 24    // how close to the left edge a swipe must start
#define FLICK_SPEED 300  // points per second that counts as a flick

static inline bool SwipeStartsAtEdge(CGFloat x) {
	return x >= 0 && x <= EDGE_WIDTH;
}

// Rightwards, and more sideways than up or down, so scrolling still works at the edge.
static inline bool SwipeIsBackwards(CGPoint moved) {
	return moved.x > 0 && moved.x > fabs(moved.y);
}

static inline CGFloat SwipeProgress(CGFloat moved, CGFloat width) {
	return width > 0 ? fmin(1, fmax(0, moved / width)) : 0;
}

// A flick decides by direction. Otherwise the screen must be past halfway.
static inline bool SwipeShouldFinish(CGFloat progress, CGFloat speed) {
	if (speed > FLICK_SPEED) return true;
	if (speed < -FLICK_SPEED) return false;
	return progress > 0.5;
}

// Carries on at the finger's speed, but never drags or jumps.
static inline double SwipeSettleTime(CGFloat distance, CGFloat speed) {
	return fmin(0.3, fmax(0.1, fabs(distance) / fmax(fabs(speed), 600)));
}
