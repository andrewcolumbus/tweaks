// Shared by the tweak in SpringBoard and its page in Settings.
#ifndef LC_ID // the tests use their own
#define LC_ID "com.andrewcolumbus.liveclock"
#define LC_SETTINGS_PATH @"/var/mobile/Library/Preferences/com.andrewcolumbus.liveclock.plist"
#endif

// Darwin notifications. The first says that the settings file changed. The second carries one of the
// states below, which goes back to 0 when SpringBoard quits.
#define LC_SETTINGS_CHANGED LC_ID ".settings"
#define LC_STATUS LC_ID ".status"

enum {
	LCStatusNotRunning,
	LCStatusWaiting, // loaded, but SpringBoard hasn't asked for the Clock icon yet
	LCStatusWorking,
	LCStatusUnknownIcon,
};
