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
	if (start > apps + 1 && target <= apps) return apps; // a hard swipe stops at the first card
	if (start > apps - 1 && target > apps) {
		return clamp(apps + roundf((target - apps) / step) * step, apps, maximum);
	}
	int page = (int)(start / pageWidth + 0.5f);
	float moved = target - start;
	if (velocity > 0.2f || moved > 0.3f * pageWidth) page++;
	else if (velocity < -0.2f || moved < -0.3f * pageWidth) page--;
	return clamp(page, 0, SX_APPS_PAGE) * pageWidth;
}

float SXDragOffset(float dy) {
	return dy > 0 ? dy : dy * 0.25f; // pushing up does nothing, so it resists
}

float SXDragAlpha(float dy, float cardHeight) {
	return dy > 0 ? 1 - 0.7f * clamp(dy / cardHeight, 0, 1) : 1;
}

bool SXShouldClose(float dy, float velocity, float cardHeight) {
	bool farEnough = dy > 0.35f * cardHeight;
	bool flicked = velocity > 600 && dy > 12;
	return (farEnough && velocity > -200) || flicked; // moving back up cancels
}
