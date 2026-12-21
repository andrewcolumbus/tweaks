#import "SXSystem.h"
#import <dlfcn.h>
#import "SXLayout.h"
#import "SXShots.h"
#import "SpringBoard6.h"

#define SHARED(name) ((name *)[NSClassFromString(@#name) sharedInstance])

static SBApplication *app(NSString *identifier) {
	return [SHARED(SBApplicationController) applicationWithDisplayIdentifier:identifier];
}

NSString *SXAppName(NSString *identifier) {
	return [app(identifier) displayName];
}

UIImage *SXAppIcon(NSString *identifier) {
	SBIconModel *model = [(SBIconViewMap *)[NSClassFromString(@"SBIconViewMap") homescreenMap] iconModel];
	return [[model leafIconForIdentifier:identifier] getIconImage:2]; // 2 is the Home screen size
}

// The picture that iOS saved when the app was last open. Many apps only have a launch image, which
// isn't a real screenshot, so this leaves those out.
static UIImage *savedByiOS(SBApplication *application) {
	int orientations[] = {UIInterfaceOrientationPortrait, UIInterfaceOrientationLandscapeRight, UIInterfaceOrientationLandscapeLeft};
	BOOL real = NO;
	for (int i = 0; i < 3 && !real; i++) real = [application isSnapshotPresentForLaunchingInterfaceOrientation:orientations[i]];
	if (!real) return nil;
	BOOL isDefault = NO;
	int original = 0, current = 0;
	UIImage *image = [application defaultImage:&isDefault
	                            preferredScale:[UIScreen mainScreen].scale
	                       originalOrientation:&original
	                        currentOrientation:&current
	                           canUseIOSurface:NO];
	return [image isKindOfClass:[UIImage class]] ? image : nil;
}

UIImage *SXAppPreview(NSString *identifier, CGSize size) {
	UIImage *shot = SXShotLoad(identifier);
	if (shot) return shot;
	// A copy at card size: a full-screen picture for every app would run SpringBoard out of memory.
	return SXShotPrepare(savedByiOS(app(identifier)), UIInterfaceOrientationPortrait, size, [UIScreen mainScreen].scale);
}

// Only the app itself should be in the picture.
static BOOL appFillsScreen(void) {
	if ([SHARED(SBUIController) isSwitcherShowing]) return NO;
	if ([(SBAwayController *)[NSClassFromString(@"SBAwayController") sharedAwayController] isLocked]) return NO;
	return ![SHARED(SBBulletinListController) listViewIsActive];
}

void SXCaptureFrontApp(void) {
	static NSString *last;
	static CFAbsoluteTime when;
	static CFTypeRef (*createScreenImage)(void);
	if (!createScreenImage) createScreenImage = (CFTypeRef (*)(void))dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage");

	SBApplication *front = [(SpringBoard *)[UIApplication sharedApplication] _accessibilityFrontMostApplication];
	NSString *identifier = [front displayIdentifier];
	if (!identifier || !createScreenImage || !appFillsScreen()) return;
	// Leaving an app gets here more than once. The first picture is the one from before anything moved.
	CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
	if ([identifier isEqualToString:last] && now - when < 1.5) return;
	last = identifier;
	when = now;

	CGSize screen = [UIScreen mainScreen].bounds.size;
	SXMetrics metrics = SXMetricsForScreen(screen.width, screen.height, false);
	UIImage *image = CFBridgingRelease(createScreenImage());
	if (image) SXShotSave(identifier, image, [front statusBarOrientation], CGSizeMake(metrics.cardWidth, metrics.cardHeight));
}

void SXOpenApp(NSString *identifier) {
	SBApplication *application = app(identifier);
	if (application) [SHARED(SBUIController) activateApplicationFromSwitcher:application];
}

void SXQuitApp(NSString *identifier) {
	SBApplication *application = app(identifier);
	if (!application) return;
	SXShotDelete(identifier);
	[SHARED(SBAppSwitcherController) _removeApplicationFromRecents:application];
	if ([application isRunning] && [application bundleIdentifier]) {
		BKSTerminateApplicationForReasonAndReportWithDescription([application bundleIdentifier], 5, NO, nil);
	}
}

NSString *SXNowPlayingApp(void) { return [[SHARED(SBMediaController) nowPlayingApplication] displayIdentifier]; }
NSString *SXNowPlayingTitle(void) { return [SHARED(SBMediaController) nowPlayingTitle]; }
NSString *SXNowPlayingArtist(void) { return [SHARED(SBMediaController) nowPlayingArtist]; }
UIImage *SXNowPlayingArtwork(void) {
	NSData *data = [SHARED(SBMediaController) _nowPlayingInfo][@"artworkData"];
	return [data isKindOfClass:[NSData class]] ? [UIImage imageWithData:data] : nil;
}
BOOL SXIsPlaying(void) { return [SHARED(SBMediaController) isPlaying]; }
void SXPlayPause(void) { [SHARED(SBMediaController) togglePlayPause]; }
void SXChangeTrack(int direction) { [SHARED(SBMediaController) changeTrack:direction]; }

float SXVolume(void) { return [SHARED(SBMediaController) volume]; }
void SXSetVolume(float volume) { [SHARED(SBMediaController) setVolume:volume]; }
float SXBrightness(void) { return [UIScreen mainScreen].brightness; }
void SXSetBrightness(float brightness) {
	[(SBBrightnessController *)[NSClassFromString(@"SBBrightnessController") sharedBrightnessController] _setBrightnessLevel:brightness showHUD:NO];
}

NSString *SXToggleName(SXToggle toggle) {
	switch (toggle) {
		case SXToggleWiFi: return @"Wi-Fi";
		case SXToggleBluetooth: return @"Bluetooth";
		case SXToggleAirplane: return @"Airplane";
		case SXToggleRotationLock: return @"Rotation Lock";
		default: return nil;
	}
}

BOOL SXToggleIsOn(SXToggle toggle) {
	switch (toggle) {
		case SXToggleWiFi: return [SHARED(SBWiFiManager) wiFiEnabled];
		case SXToggleBluetooth: return [SHARED(BluetoothManager) enabled];
		case SXToggleAirplane: return [(SBTelephonyManager *)[NSClassFromString(@"SBTelephonyManager") sharedTelephonyManager] isInAirplaneMode];
		case SXToggleRotationLock: return [SHARED(SBOrientationLockManager) isLocked];
		default: return NO;
	}
}

void SXSetToggle(SXToggle toggle, BOOL on) {
	switch (toggle) {
		case SXToggleWiFi:
			[SHARED(SBWiFiManager) setWiFiEnabled:on];
			break;
		case SXToggleBluetooth:
			[SHARED(BluetoothManager) setPowered:on];
			[SHARED(BluetoothManager) setEnabled:on];
			break;
		case SXToggleAirplane: {
			RadiosPreferences *radios = [[NSClassFromString(@"RadiosPreferences") alloc] init];
			[radios setAirplaneMode:on];
			[radios synchronize];
			break;
		}
		case SXToggleRotationLock:
			if (on) [SHARED(SBOrientationLockManager) lock];
			else [SHARED(SBOrientationLockManager) unlock];
			break;
		default: break;
	}
}
