// Checks the plain C parts of the tweaks on a Mac. Built and run by test_logic.py.
#include <stdio.h>
#include "../SlimBanners/Layout.h"
#include "../SwipeBack/Gesture.h"

static int failures;
#define CHECK(x) do { if (!(x)) { printf("line %d: %s\n", __LINE__, #x); failures++; } } while (0)

static void checkFits(CGSize banner, bool icon, CGFloat title, CGFloat message, CGSize accessory) {
	SlimLayout l = SlimLayoutMake(banner, icon, title, message, accessory);
	CGRect all = CGRectMake(0, 0, banner.width, banner.height);
	CHECK(CGRectContainsRect(all, l.icon));
	CHECK(CGRectContainsRect(all, l.title));
	CHECK(CGRectContainsRect(all, l.message));
	CHECK(CGRectGetMaxX(l.icon) <= CGRectGetMinX(l.title));
	CHECK(CGRectGetMaxX(l.title) <= CGRectGetMinX(l.message));
	if (accessory.width > 0) {
		CHECK(CGRectContainsRect(all, l.accessory));
		CHECK(CGRectGetMaxX(l.message) <= CGRectGetMinX(l.accessory));
	}
}

int main(void) {
	CGFloat widths[] = {320, 480, 568}, texts[] = {0, 1, 40, 150, 5000};
	CGSize none = CGSizeZero, star = CGSizeMake(16, 30);
	for (int w = 0; w < 3; w++)
		for (int t = 0; t < 5; t++)
			for (int m = 0; m < 5; m++) {
				for (int icon = 0; icon < 2; icon++) {
					checkFits(CGSizeMake(widths[w], SLIM_HEIGHT), icon, texts[t], texts[m], none);
					checkFits(CGSizeMake(widths[w], SLIM_HEIGHT), icon, texts[t], texts[m], star);
				}
			}

	CGSize phone = CGSizeMake(320, SLIM_HEIGHT);
	CHECK(SlimLayoutMake(phone, true, 60, 500, none).title.size.width == 60);     // short titles aren't cut
	CHECK(SlimLayoutMake(phone, true, 900, 500, none).message.size.width > 140);  // long ones leave room
	CHECK(SlimLayoutMake(phone, true, 900, 0, none).title.size.width == 291);     // no message: whole line
	CHECK(SlimLayoutMake(phone, true, 200, 30, none).title.size.width == 200);    // short message: title grows
	CHECK(SlimLayoutMake(phone, true, 0, 100, none).message.origin.x == 24); // no title: no gap
	CHECK(SlimLayoutMake(phone, false, 60, 500, none).title.origin.x == 5);  // no icon: no gap

	CHECK(SwipeStartsAtEdge(0) && SwipeStartsAtEdge(24) && !SwipeStartsAtEdge(25));
	CHECK(SwipeIsBackwards(CGPointMake(10, 3)) && SwipeIsBackwards(CGPointMake(10, -9)));
	CHECK(!SwipeIsBackwards(CGPointMake(3, 10)) && !SwipeIsBackwards(CGPointMake(-10, 0)));
	CHECK(SwipeProgress(-50, 320) == 0 && SwipeProgress(160, 320) == 0.5 && SwipeProgress(999, 320) == 1);
	CHECK(SwipeProgress(10, 0) == 0);
	CHECK(SwipeShouldFinish(0.6, 0) && !SwipeShouldFinish(0.4, 0));
	CHECK(SwipeShouldFinish(0.1, 800) && !SwipeShouldFinish(0.9, -800));
	CHECK(SwipeSettleTime(320, 0) == 0.3 && SwipeSettleTime(5, 5000) == 0.1);
	return failures != 0;
}
