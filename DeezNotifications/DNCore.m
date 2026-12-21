#import "DNCore.h"

static const CGFloat kMinTileWidth = 62;

NSArray *DNAllTileIDs(void) {
	return @[ @"wifi", @"bluetooth", @"airplane", @"data", @"location",
	          @"rotation", @"mute", @"flashlight", @"respring", @"reboot", @"poweroff" ];
}

NSArray *DNVisibleTileIDs(id savedOrder, id savedHidden, NSSet *supported) {
	NSArray *all = DNAllTileIDs();
	NSMutableOrderedSet *order = [NSMutableOrderedSet orderedSet];
	if ([savedOrder isKindOfClass:[NSArray class]]) {
		for (id tileID in savedOrder) {
			if ([all containsObject:tileID]) [order addObject:tileID];
		}
	}
	[order addObjectsFromArray:all];
	if ([savedHidden isKindOfClass:[NSArray class]]) [order removeObjectsInArray:savedHidden];
	[order intersectSet:supported];
	return [order array];
}

NSString *DNTileTitle(NSString *tileID) {
	return @{
		@"wifi" : @"Wi-Fi",
		@"bluetooth" : @"Bluetooth",
		@"airplane" : @"Airplane",
		@"data" : @"Data",
		@"location" : @"Location",
		@"rotation" : @"Rotation Lock",
		@"mute" : @"Mute",
		@"flashlight" : @"Flashlight",
		@"respring" : @"Respring",
		@"reboot" : @"Reboot",
		@"poweroff" : @"Power Off",
	}[tileID];
}

DNLayout DNLayoutMake(NSUInteger count, CGFloat width) {
	DNLayout layout;
	layout.columns = MAX((NSUInteger)1, (NSUInteger)(MAX(width, 0) / kMinTileWidth));
	layout.pages = MAX((NSUInteger)1, (count + layout.columns - 1) / layout.columns);
	// Share the tiles out evenly, so the last page isn't left with just one.
	if (count > 0) layout.columns = (count + layout.pages - 1) / layout.pages;
	layout.tileWidth = width / layout.columns;
	return layout;
}

CGRect DNTileFrame(DNLayout layout, NSUInteger index, CGFloat pageWidth, CGFloat height) {
	NSUInteger page = index / layout.columns, column = index % layout.columns;
	return CGRectMake(page * pageWidth + column * layout.tileWidth, 0, layout.tileWidth, height);
}

NSString *DNSettingsURL(NSString *tileID) {
	return @{
		@"wifi" : @"prefs:root=WIFI",
		@"bluetooth" : @"prefs:root=Bluetooth",
		@"airplane" : @"prefs:root=AIRPLANE_MODE",
		@"data" : @"prefs:root=General&path=MOBILE_DATA_SETTINGS_ID",
		@"location" : @"prefs:root=Privacy&path=LOCATION",
		@"mute" : @"prefs:root=Sounds",
	}[tileID];
}

BOOL DNDisplayedState(BOOL actual, BOOL wanted, NSTimeInterval sinceTap) {
	return sinceTap >= 0 && sinceTap < 2 ? wanted : actual;
}

BOOL DNTurnOnOnce(id section, NSString *path) {
	if (!section) return NO;
	NSMutableDictionary *saved = [NSMutableDictionary dictionaryWithContentsOfFile:path];
	if (!saved) saved = [NSMutableDictionary dictionary];
	if (saved[@"turnedOn"]) return NO;
	saved[@"turnedOn"] = @YES;
	// Remember it first. Without that, every restart would undo the user's choice.
	if (![saved writeToFile:path atomically:YES]) return NO;
	[section setValue:@YES forKey:@"enabled"];
	return YES;
}

BOOL DNTileNeedsConfirmation(NSString *tileID) {
	return [@[ @"respring", @"reboot", @"poweroff" ] containsObject:tileID];
}
