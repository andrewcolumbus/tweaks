#import <objc/runtime.h>
#import "SXLayout.h"
#import "SXSystem.h"
#import "SXTray.h"
#import "SpringBoard6.h"

static SXTray *tray;

static float trayHeight(int orientation) {
	CGSize screen = [UIScreen mainScreen].bounds.size;
	return SXMetricsForScreen(screen.width, screen.height, UIInterfaceOrientationIsLandscape(orientation)).trayHeight;
}

static UIView *viewIvar(id object, const char *name) {
	Ivar ivar = class_getInstanceVariable([object class], name);
	return ivar ? object_getIvar(object, ivar) : nil;
}

%hook SBAppSwitcherBarView

+ (CGSize)viewSize:(int)orientation {
	CGSize size = %orig;
	size.height = trayHeight(orientation);
	return size;
}

- (void)layoutSubviews {
	%orig;
	if (tray.superview != self) return;
	viewIvar(self, "_scrollView").hidden = YES; // the stock icons
	tray.frame = self.bounds;
	[self bringSubviewToFront:tray];
}

%end

%hook SBAppSwitcherController

- (float)bottomBarHeight {
	Ivar ivar = class_getInstanceVariable([self class], "_orientation");
	if (!ivar) return %orig;
	return trayHeight(*(int *)((char *)(__bridge void *)self + ivar_getOffset(ivar)));
}

- (void)viewWillAppear {
	%orig;
	UIView *bar = viewIvar(self, "_bottomBar");
	if (!bar) return;
	if (!tray) tray = [[SXTray alloc] initWithFrame:bar.bounds];
	if (tray.superview != bar) [bar addSubview:tray];
	tray.frame = bar.bounds;
	[bar setNeedsLayout];
	[tray showApps:[self _bundleIdentifiersForViewDisplay]];
}

- (void)viewDidDisappear {
	%orig;
	[tray unload];
}

%end

// Three ways out of an app. Each takes its picture before anything on screen moves.
%hook SBUIController

- (BOOL)clickedMenuButton {
	SXCaptureFrontApp();
	return %orig;
}

- (BOOL)_activateSwitcher:(double)duration fromSystemGesture:(BOOL)gesture {
	SXCaptureFrontApp();
	return %orig;
}

%end

%hook SBApplication

- (void)willDeactivateForEventsOnly:(BOOL)eventsOnly {
	if (!eventsOnly) SXCaptureFrontApp();
	%orig;
}

%end

%hook SBMediaController

- (void)_nowPlayingInfoChanged {
	%orig;
	[tray refreshControls];
}

- (void)_nowPlayingAppIsPlayingDidChange {
	%orig;
	[tray refreshControls];
}

%end
