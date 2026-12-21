// Sizes and swipe rules. Plain C with no UIKit, so tests/test_6switch_layout.py can run it on a Mac.
#pragma once
#include <stdbool.h>

typedef struct {
	float trayHeight;
	float cardWidth;
	float cardHeight;
} SXMetrics;

#define SX_STRIP_HEIGHT 52.0f // toggles, media and sliders
#define SX_TITLE_HEIGHT 18.0f // app name under a card
#define SX_PADDING 10.0f      // above the cards and below their titles
#define SX_CARD_GAP 14.0f     // beside every card

// Takes the screen size either way round. The height must stay the same for one orientation,
// because SpringBoard asks for it before the tray exists.
SXMetrics SXMetricsForScreen(float width, float height, bool landscape);

float SXCardX(int index, SXMetrics metrics);
float SXContentWidth(int count, SXMetrics metrics);

// dy and velocity are negative when the finger moves up.
float SXDragOffset(float dy);
float SXDragAlpha(float dy, float cardHeight);
bool SXShouldClose(float dy, float velocity, float cardHeight);
