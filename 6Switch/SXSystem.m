#import "SXSystem.h"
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

UIImage *SXAppPreview(NSString *identifier, CGSize size) {
	BOOL isDefault = NO;
	int original = 0, current = 0;
	UIImage *image = [app(identifier) defaultImage:&isDefault
	                                preferredScale:[UIScreen mainScreen].scale
	                           originalOrientation:&original
	                            currentOrientation:&current
	                               canUseIOSurface:NO];
	if (![image isKindOfClass:[UIImage class]] || image.size.width <= 0 || image.size.height <= 0) return nil;

	// Keep a copy at card size: a full-screen picture for every app would run SpringBoard out of memory.
	CGFloat scale = MAX(size.width / image.size.width, size.height / image.size.height);
	CGSize fill = CGSizeMake(image.size.width * scale, image.size.height * scale);
	UIGraphicsBeginImageContextWithOptions(size, YES, 0);
	[image drawInRect:CGRectMake((size.width - fill.width) / 2, 0, fill.width, fill.height)];
	UIImage *preview = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return preview;
}

void SXOpenApp(NSString *identifier) {
	SBApplication *application = app(identifier);
	if (application) [SHARED(SBUIController) activateApplicationFromSwitcher:application];
}

void SXQuitApp(NSString *identifier) {
	SBApplication *application = app(identifier);
	if (!application) return;
	[SHARED(SBAppSwitcherController) _removeApplicationFromRecents:application];
	if ([application isRunning] && [application bundleIdentifier]) {
		BKSTerminateApplicationForReasonAndReportWithDescription([application bundleIdentifier], 5, NO, nil);
	}
}

NSString *SXNowPlayingApp(void) { return [[SHARED(SBMediaController) nowPlayingApplication] displayIdentifier]; }
NSString *SXNowPlayingTitle(void) { return [SHARED(SBMediaController) nowPlayingTitle]; }
NSString *SXNowPlayingArtist(void) { return [SHARED(SBMediaController) nowPlayingArtist]; }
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
