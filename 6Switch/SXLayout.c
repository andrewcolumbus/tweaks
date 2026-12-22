#include "SXLayout.h"
#include <math.h>

static float clamp(float value, float low, float high) {
	return value < low ? low : value > high ? high : value;
}

SXMetrics SXMetricsForScreen(float width, float height, bool landscape) {
	float shortSide = width < height ? width : height;
	float longSide = width < height ? height : width;

	SXMetrics metrics;
	metrics.trayHeight = (int)clamp((landscape ? shortSide : longSide) * 0.42f, 176, 290);
	metrics.cardHeight = metrics.trayHeight - SX_TITLE_HEIGHT - 2 * SX_PADDING;
	metrics.cardWidth = (int)(metrics.cardHeight * shortSide / longSide);
	return metrics;
}

float SXCardX(int index, SXMetrics metrics) {
	return SX_CARD_GAP + index * (metrics.cardWidth + SX_CARD_GAP);
}

float SXContentWidth(int count, SXMetrics metrics) {
	return SXCardX(count, metrics);
}

float SXSnapOffset(float start, float target, float velocity, float pageWidth, float step, float maximum) {
	float apps = SX_APPS_PAGE * pageWidth;
	float moved = target - start;
	if (start > apps + 1 && target <= apps) return apps; // a hard swipe stops at the first card
	if (start > apps - 1 && target > apps) {
		// Even a short swipe moves on by a card.
		float from = (start - apps) / step, card = roundf((target - apps) / step);
		if (velocity > 0.05f || moved > 0.12f * step) card = fmaxf(card, floorf(from + 0.01f) + 1);
		else if (velocity < -0.05f || moved < -0.12f * step) card = fminf(card, ceilf(from - 0.01f) - 1);
		return clamp(apps + card * step, apps, maximum);
	}
	int page = (int)(start / pageWidth + 0.5f);
	if (velocity > 0.05f || moved > 0.12f * pageWidth) page++;
	else if (velocity < -0.05f || moved < -0.12f * pageWidth) page--;
	return clamp(page, 0, SX_APPS_PAGE) * pageWidth;
}

SXDirection SXDragDirection(float dx, float dy) {
	float across = fabsf(dx), along = fabsf(dy);
	// A scroll view waits for 10 points, so deciding by 4 never holds it up.
	if (across >= 4 && along < 2 * across) return SXSideways;
	if (along >= 10 && along >= 2 * across) return SXVertical;
	return SXUndecided;
}

float SXDragAlpha(float dy, float cardHeight) {
	return 1 - 0.7f * clamp(fabsf(dy) / cardHeight, 0, 1);
}

bool SXShouldClose(float dy, float velocity, float cardHeight) {
	float distance = fabsf(dy);
	float outward = dy < 0 ? -velocity : velocity; // below zero when the finger is on its way back
	bool farEnough = distance > 0.35f * cardHeight;
	bool flicked = outward > 600 && distance > 12;
	return (farEnough && outward > -200) || flicked;
}
