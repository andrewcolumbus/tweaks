// Sizes and swipe rules. Plain C with no UIKit, so tests/test_6switch_layout.py can run it on a Mac.
#pragma once
#include <stdbool.h>

typedef struct {
	float trayHeight;
	float cardWidth;
	float cardHeight;
} SXMetrics;

#define SX_TITLE_HEIGHT 20.0f // app name under a card
#define SX_PADDING 14.0f      // above the cards and below their titles
#define SX_CARD_GAP 16.0f     // beside every card
#define SX_APPS_PAGE 2        // after the toggles and the music

// Takes the screen size either way round. The height must stay the same for one orientation,
// because SpringBoard asks for it before the tray exists.
SXMetrics SXMetricsForScreen(float width, float height, bool landscape);

float SXCardX(int index, SXMetrics metrics); // from the start of the apps page
float SXContentWidth(int count, SXMetrics metrics);

// Where a swipe should come to rest. The toggles and music are whole pages. The cards scroll freely
// and line up with the edge. step is the distance between cards, maximum the furthest offset.
float SXSnapOffset(float start, float target, float velocity, float pageWidth, float step, float maximum);

// Decides early whether a finger is scrolling or swiping a card. Thumbs move in arcs, so only a
// clearly vertical start counts as a card swipe.
typedef enum { SXUndecided, SXSideways, SXVertical } SXDirection;
SXDirection SXDragDirection(float dx, float dy);

// Swiping a card up or down quits its app. dy and velocity are negative when the finger moves up.
float SXDragAlpha(float dy, float cardHeight);
bool SXShouldClose(float dy, float velocity, float cardHeight);
