#import "DNSystem.h"
#import "DNCore.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreLocation/CoreLocation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>

@interface NSObject (DeezNotificationsPrivate)
+ (id)sharedInstance;
+ (id)sharedTelephonyManager;
- (BOOL)wiFiEnabled;
- (void)setWiFiEnabled:(BOOL)on;
- (BOOL)isInAirplaneMode;
- (void)setIsInAirplaneMode:(BOOL)on;
- (BOOL)isLocked;
- (void)lock;
- (void)unlock;
- (BOOL)isRingerMuted;
- (void)setRingerMuted:(BOOL)on;
- (void)relaunchSpringBoard;
- (void)reboot;
- (void)powerDown;
- (void)applicationOpenURL:(NSURL *)url publicURLsOnly:(BOOL)publicOnly;
- (void)hideListViewAnimated:(BOOL)animated;
@end

// A protocol, because UIKit has its own setEnabled: with a different signature.
@protocol DNBluetoothManager <NSObject>
- (BOOL)enabled;
- (BOOL)setEnabled:(BOOL)on;
- (BOOL)setPowered:(BOOL)on;
@end

@interface CLLocationManager (DeezNotificationsPrivate)
+ (void)setLocationServicesEnabled:(BOOL)on;
@end

#define PRIVATE(name) "/System/Library/PrivateFrameworks/" name ".framework/" name

static void *Symbol(const char *library, const char *name) {
	void *handle = dlopen(library, RTLD_LAZY);
	return handle ? dlsym(handle, name) : NULL;
}

static id Shared(const char *className, SEL getter) {
	Class cls = objc_getClass(className);
	if (![cls respondsToSelector:getter]) return nil;
	return getter == @selector(sharedTelephonyManager) ? [cls sharedTelephonyManager] : [cls sharedInstance];
}

static id WiFiController(void) {
	id manager = Shared("SBWiFiManager", @selector(sharedInstance));
	return [manager respondsToSelector:@selector(setWiFiEnabled:)] ? manager : nil;
}

// Used when SpringBoard has no Wi-Fi class of its own.
static CFTypeRef WiFiClient(void) {
	static CFTypeRef client;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		CFTypeRef (*create)(CFAllocatorRef, int) = Symbol(PRIVATE("MobileWiFi"), "WiFiManagerClientCreate");
		if (create) client = create(kCFAllocatorDefault, 0);
	});
	return client;
}

static id<DNBluetoothManager> Bluetooth(void) {
	dlopen(PRIVATE("BluetoothManager"), RTLD_LAZY);
	return Shared("BluetoothManager", @selector(sharedInstance));
}

static id Telephony(void) { return Shared("SBTelephonyManager", @selector(sharedTelephonyManager)); }
static id Rotation(void) { return Shared("SBOrientationLockManager", @selector(sharedInstance)); }
static id Media(void) { return Shared("SBMediaController", @selector(sharedInstance)); }

static AVCaptureDevice *Torch(void) {
	static AVCaptureDevice *device; // the light goes out if this is released
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		AVCaptureDevice *camera = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
		if ([camera hasTorch]) device = camera;
	});
	return device;
}

#define CORETELEPHONY "/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony"

static BOOL HasCellularData(void) {
	Boolean (*capable)(void) = Symbol(PRIVATE("GraphicsServices"), "GSSystemGetCellularDataCapability");
	return capable && capable() && Symbol(CORETELEPHONY, "CTCellularDataPlanSetIsEnabled")
	    && Symbol(CORETELEPHONY, "CTCellularDataPlanGetIsEnabled");
}

NSSet *DNSupportedTileIDs(void) {
	UIApplication *app = [UIApplication sharedApplication];
	NSMutableSet *tiles = [NSMutableSet set];
	if (WiFiController() || WiFiClient()) [tiles addObject:@"wifi"];
	if ([Bluetooth() respondsToSelector:@selector(setPowered:)]) [tiles addObject:@"bluetooth"];
	if ([Telephony() respondsToSelector:@selector(setIsInAirplaneMode:)]) [tiles addObject:@"airplane"];
	if (HasCellularData()) [tiles addObject:@"data"];
	if ([CLLocationManager respondsToSelector:@selector(setLocationServicesEnabled:)]) [tiles addObject:@"location"];
	if ([Rotation() respondsToSelector:@selector(unlock)]) [tiles addObject:@"rotation"];
	if ([Media() respondsToSelector:@selector(setRingerMuted:)]) [tiles addObject:@"mute"];
	if (Torch()) [tiles addObject:@"flashlight"];
	if ([app respondsToSelector:@selector(relaunchSpringBoard)]) [tiles addObject:@"respring"];
	if ([app respondsToSelector:@selector(reboot)]) [tiles addObject:@"reboot"];
	if ([app respondsToSelector:@selector(powerDown)]) [tiles addObject:@"poweroff"];
	return tiles;
}

BOOL DNTileIsOn(NSString *tileID) {
	if ([tileID isEqual:@"wifi"]) {
		id manager = WiFiController();
		if (manager) return [manager wiFiEnabled];
		Boolean (*get)(CFTypeRef) = Symbol(PRIVATE("MobileWiFi"), "WiFiManagerClientGetPower");
		return get && WiFiClient() && get(WiFiClient());
	}
	if ([tileID isEqual:@"bluetooth"]) return [Bluetooth() enabled];
	if ([tileID isEqual:@"airplane"]) return [Telephony() isInAirplaneMode];
	if ([tileID isEqual:@"data"]) {
		Boolean (*get)(void) = Symbol(CORETELEPHONY, "CTCellularDataPlanGetIsEnabled");
		return get && get();
	}
	if ([tileID isEqual:@"location"]) return [CLLocationManager locationServicesEnabled];
	if ([tileID isEqual:@"rotation"]) return [Rotation() isLocked];
	if ([tileID isEqual:@"mute"]) return [Media() isRingerMuted];
	if ([tileID isEqual:@"flashlight"]) return Torch().torchMode == AVCaptureTorchModeOn;
	return NO;
}

void DNTileSetOn(NSString *tileID, BOOL on) {
	if ([tileID isEqual:@"wifi"]) {
		id manager = WiFiController();
		void (*set)(CFTypeRef, Boolean) = Symbol(PRIVATE("MobileWiFi"), "WiFiManagerClientSetPower");
		if (manager) [manager setWiFiEnabled:on];
		else if (set && WiFiClient()) set(WiFiClient(), on);
	} else if ([tileID isEqual:@"bluetooth"]) {
		[Bluetooth() setPowered:on];
		[Bluetooth() setEnabled:on];
	} else if ([tileID isEqual:@"airplane"]) {
		[Telephony() setIsInAirplaneMode:on];
	} else if ([tileID isEqual:@"data"]) {
		void (*set)(Boolean) = Symbol(CORETELEPHONY, "CTCellularDataPlanSetIsEnabled");
		if (set) set(on);
	} else if ([tileID isEqual:@"location"]) {
		[CLLocationManager setLocationServicesEnabled:on];
	} else if ([tileID isEqual:@"rotation"]) {
		if (on) [Rotation() lock];
		else [Rotation() unlock];
	} else if ([tileID isEqual:@"mute"]) {
		[Media() setRingerMuted:on];
	} else if ([tileID isEqual:@"flashlight"]) {
		AVCaptureDevice *torch = Torch();
		AVCaptureTorchMode mode = on ? AVCaptureTorchModeOn : AVCaptureTorchModeOff;
		if ([torch isTorchModeSupported:mode] && [torch lockForConfiguration:NULL]) {
			torch.torchMode = mode;
			[torch unlockForConfiguration];
		}
	}
}

void DNTilePerformAction(NSString *tileID) {
	id app = [UIApplication sharedApplication];
	if ([tileID isEqual:@"respring"]) [app relaunchSpringBoard];
	else if ([tileID isEqual:@"reboot"]) [app reboot];
	else if ([tileID isEqual:@"poweroff"]) [app powerDown];
}

float DNBrightness(void) {
	float (*get)(void) = Symbol(PRIVATE("BackBoardServices"), "BKSDisplayBrightnessGetCurrent");
	return get ? get() : 1;
}

void DNSetBrightness(float level) {
	// Don't use UIScreen here. It asks SpringBoard to do the work, and this is SpringBoard, so it could hang.
	level = MIN(MAX(level, 0), 1);
	void (*set)(float) = Symbol(PRIVATE("BackBoardServices"), "BKSDisplayBrightnessSetWithImplicitTransaction");
	if (set) set(level);
}

void DNOpenSettings(NSString *url) {
	id list = Shared("SBBulletinListController", @selector(sharedInstance));
	if ([list respondsToSelector:@selector(hideListViewAnimated:)]) [list hideListViewAnimated:YES];
	id app = [UIApplication sharedApplication];
	if ([app respondsToSelector:@selector(applicationOpenURL:publicURLsOnly:)]) {
		[app applicationOpenURL:[NSURL URLWithString:url] publicURLsOnly:NO];
	}
}
