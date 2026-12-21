// The parts of iOS 6's SpringBoard that 6Switch uses, checked against class dumps of 6.0 and 6.1.
#import <UIKit/UIKit.h>

@interface SBApplication : NSObject
- (NSString *)displayIdentifier;
- (NSString *)bundleIdentifier;
- (NSString *)displayName;
- (BOOL)isRunning;
- (int)statusBarOrientation;
- (BOOL)isSnapshotPresentForLaunchingInterfaceOrientation:(int)orientation;
- (id)defaultImage:(BOOL *)isDefault preferredScale:(float)scale originalOrientation:(int *)original currentOrientation:(int *)current canUseIOSurface:(BOOL)surface;
@end

@interface SBApplicationController : NSObject
+ (instancetype)sharedInstance;
- (SBApplication *)applicationWithDisplayIdentifier:(NSString *)identifier;
@end

@interface SBIcon : NSObject
- (UIImage *)getIconImage:(int)format;
@end

@interface SBIconModel : NSObject
- (SBIcon *)leafIconForIdentifier:(NSString *)identifier;
@end

@interface SBIconViewMap : NSObject
+ (instancetype)homescreenMap;
- (SBIconModel *)iconModel;
@end

@interface SBUIController : NSObject
+ (instancetype)sharedInstance;
- (void)activateApplicationFromSwitcher:(SBApplication *)application;
- (BOOL)isSwitcherShowing;
@end

@interface SpringBoard : UIApplication
- (SBApplication *)_accessibilityFrontMostApplication;
@end

@interface SBAwayController : NSObject
+ (instancetype)sharedAwayController;
- (BOOL)isLocked;
@end

@interface SBBulletinListController : NSObject // Notification Center
+ (instancetype)sharedInstance;
- (BOOL)listViewIsActive;
@end

@interface SBAppSwitcherBarView : UIView
@end

@interface SBAppSwitcherController : NSObject
+ (instancetype)sharedInstance;
- (NSArray *)_bundleIdentifiersForViewDisplay;
- (void)_removeApplicationFromRecents:(SBApplication *)application;
@end

@interface SBMediaController : NSObject
+ (instancetype)sharedInstance;
- (SBApplication *)nowPlayingApplication;
- (NSString *)nowPlayingTitle;
- (NSString *)nowPlayingArtist;
- (NSDictionary *)_nowPlayingInfo;
- (BOOL)isPlaying;
- (BOOL)togglePlayPause;
- (BOOL)changeTrack:(int)direction;
- (float)volume;
- (void)setVolume:(float)volume;
@end

@interface SBBrightnessController : NSObject
+ (instancetype)sharedBrightnessController;
- (void)_setBrightnessLevel:(float)level showHUD:(BOOL)showHUD;
@end

@interface SBOrientationLockManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isLocked;
- (void)lock;
- (void)unlock;
@end

@interface SBTelephonyManager : NSObject
+ (instancetype)sharedTelephonyManager;
- (BOOL)isInAirplaneMode;
@end

@interface SBWiFiManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)wiFiEnabled;
- (void)setWiFiEnabled:(BOOL)enabled;
@end

@interface BluetoothManager : NSObject // BluetoothManager.framework
+ (instancetype)sharedInstance;
- (BOOL)enabled;
- (BOOL)setEnabled:(BOOL)enabled;
- (BOOL)setPowered:(BOOL)powered;
@end

@interface RadiosPreferences : NSObject // AppSupport.framework
- (void)setAirplaneMode:(BOOL)enabled;
- (void)synchronize;
@end

// BackBoardServices.framework
void BKSTerminateApplicationForReasonAndReportWithDescription(NSString *bundleIdentifier, int reason, BOOL report, NSString *description);
