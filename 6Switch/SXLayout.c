#include "SXLayout.h"

static float clamp(float value, float low, float high) {
	return value < low ? low : value > high ? high : value;
}

SXMetrics SXMetricsForScreen(float width, float height, bool landscape) {
	float shortSide = width < height ? width : height;
	float longSide = width < height ? height : width;

	SXMetrics metrics;
	metrics.trayHeight = (int)clamp((landscape ? shortSide : longSide) * 0.48f, 176, 300);
	metrics.cardHeight = metrics.trayHeight - SX_STRIP_HEIGHT - SX_TITLE_HEIGHT - 2 * SX_PADDING;
	metrics.cardWidth = (int)(metrics.cardHeight * shortSide / longSide);
	return metrics;
}

float SXCardX(int index, SXMetrics metrics) {
	return SX_CARD_GAP + index * (metrics.cardWidth + SX_CARD_GAP);
}

float SXContentWidth(int count, SXMetrics metrics) {
	return SXCardX(count, metrics);
}

float SXDragOffset(float dy) {
	return dy < 0 ? dy : dy * 0.25f; // pulling down does nothing, so it resists
}

float SXDragAlpha(float dy, float cardHeight) {
	return dy < 0 ? 1 - 0.7f * clamp(-dy / cardHeight, 0, 1) : 1;
}

bool SXShouldClose(float dy, float velocity, float cardHeight) {
	bool farEnough = dy < -0.35f * cardHeight;
	bool flicked = velocity < -600 && dy < -12;
	return (farEnough && velocity < 200) || flicked; // moving back down cancels
}
