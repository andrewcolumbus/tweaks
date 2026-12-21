// Tile order, paging and settings links. Uses nothing from iOS, so tests/ can run it on a Mac.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

typedef struct {
	NSUInteger columns;
	NSUInteger pages;
	CGFloat tileWidth;
} DNLayout;

// Written by the settings page and read each time Notification Center opens.
// Keys: order and hidden (arrays of tile IDs), brightness (whether to show the slider),
// turnedOn (set once the widget has been switched on after installing).
#ifndef DN_PREFERENCES_PATH // tests use their own file
#define DN_PREFERENCES_PATH @"/var/mobile/Library/Preferences/com.andrewcolumbus.deeznotifications.plist"
#endif

// Every tile, in the default order.
NSArray *DNAllTileIDs(void);

// The tiles to show. The saved values come from a preferences file, so they may be missing or wrong.
// Tiles that the saved order doesn't mention, such as new ones in an update, go at the end.
NSArray *DNVisibleTileIDs(id savedOrder, id savedHidden, NSSet *supported);

NSString *DNTileTitle(NSString *tileID);

DNLayout DNLayoutMake(NSUInteger count, CGFloat width);
CGRect DNTileFrame(DNLayout layout, NSUInteger index, CGFloat pageWidth, CGFloat height);

// The Settings page that a long press opens, or nil.
NSString *DNSettingsURL(NSString *tileID);

// Radios take a moment to change. Show what the user asked for at first, then the real state,
// so a tile never claims a change that didn't happen.
BOOL DNDisplayedState(BOOL actual, BOOL wanted, NSTimeInterval sinceTap);

// Switches on a widget's section the first time only, so turning it off in Settings lasts.
// Returns YES if it changed the section. path is the preferences file that remembers this.
BOOL DNTurnOnOnce(id section, NSString *path);

// YES for tiles that interrupt the user, which need a second tap.
BOOL DNTileNeedsConfirmation(NSString *tileID);
