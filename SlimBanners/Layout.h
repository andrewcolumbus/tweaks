// Where things go in a one-line banner. Plain C, so tests/ can run it on a Mac.
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdbool.h>

#define SLIM_HEIGHT 20 // the status bar
#define SLIM_ICON 14

typedef struct {
	CGRect icon, title, message, accessory;
} SlimLayout;

// titleWidth and messageWidth are the full widths of the text. Pass 0 for anything missing.
static inline SlimLayout SlimLayoutMake(CGSize banner, bool icon, CGFloat titleWidth, CGFloat messageWidth,
                                        CGSize accessory) {
	const CGFloat pad = 5;
	SlimLayout l;

	CGFloat left = pad;
	l.icon = CGRectZero;
	if (icon) {
		l.icon = CGRectMake(pad, floor((banner.height - SLIM_ICON) / 2), SLIM_ICON, SLIM_ICON);
		left = CGRectGetMaxX(l.icon) + pad;
	}

	CGFloat right = banner.width - pad;
	l.accessory = CGRectZero;
	if (accessory.width > 0 && accessory.height > 0) {
		CGFloat scale = fmin(1, SLIM_ICON / accessory.height);
		CGFloat w = ceil(accessory.width * scale), h = ceil(accessory.height * scale);
		l.accessory = CGRectMake(right - w, floor((banner.height - h) / 2), w, h);
		right -= w + pad;
	}

	CGFloat space = fmax(0, right - left);
	CGFloat title = fmin(ceil(titleWidth), space);
	if (messageWidth > 0) {
		// A long title keeps 45% of the line, or more if the message leaves room.
		CGFloat most = fmax(floor(space * 0.45), space - pad - ceil(messageWidth));
		title = fmin(title, most);
	}
	l.title = CGRectMake(left, 0, title, banner.height);

	CGFloat start = left + title + (title > 0 ? pad : 0);
	l.message = CGRectMake(start, 0, messageWidth > 0 ? fmax(0, right - start) : 0, banner.height);
	return l;
}
