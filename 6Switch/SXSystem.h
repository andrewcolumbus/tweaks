// Everything 6Switch asks SpringBoard to do.
#import <UIKit/UIKit.h>

NSString *SXAppName(NSString *identifier);
UIImage *SXAppIcon(NSString *identifier);
UIImage *SXAppPreview(NSString *identifier, CGSize size); // nil if iOS has none
void SXOpenApp(NSString *identifier);
void SXQuitApp(NSString *identifier);

NSString *SXNowPlayingApp(void);
NSString *SXNowPlayingTitle(void);
NSString *SXNowPlayingArtist(void);
BOOL SXIsPlaying(void);
void SXPlayPause(void);
void SXChangeTrack(int direction);

float SXVolume(void);
void SXSetVolume(float volume);
float SXBrightness(void);
void SXSetBrightness(float brightness);

typedef enum { SXToggleWiFi, SXToggleBluetooth, SXToggleAirplane, SXToggleRotationLock, SXToggleCount } SXToggle;
NSString *SXToggleName(SXToggle toggle);
BOOL SXToggleIsOn(SXToggle toggle);
void SXSetToggle(SXToggle toggle, BOOL on);
