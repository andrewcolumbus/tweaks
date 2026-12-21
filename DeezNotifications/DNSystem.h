// Reads and changes system settings from inside SpringBoard.
// Every private class and function is looked up when used, so one that is missing hides its tile.
#import <Foundation/Foundation.h>

NSSet *DNSupportedTileIDs(void);
BOOL DNTileIsOn(NSString *tileID);
void DNTileSetOn(NSString *tileID, BOOL on);
void DNTilePerformAction(NSString *tileID); // respring, reboot, poweroff

float DNBrightness(void);
void DNSetBrightness(float level);
void DNOpenSettings(NSString *url);
