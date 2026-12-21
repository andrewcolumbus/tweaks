#import "Headers.h"
#import "Daemon.h"

@interface SSRootListController : PSListController <UIAlertViewDelegate>
@end

@implementation SSRootListController {
	NSDictionary *_status;
	NSString *_shown;        // describes what is on screen, so that it only reloads for a real change
	NSTimer *_timer;
	BOOL _answered;
}

- (NSString *)state { return _status[@"state"] ?: @""; }

- (NSString *)mainFooter {
	if (!_answered) return @" ";
	if (!_status) return @"The 6Scale service isn't running. Restart the device.";
	NSString *state = self.state, *error = _status[@"error"];
	if ([state isEqual:@"on"]) {
		NSString *who = _status[@"user"] ? [NSString stringWithFormat:@"Connected as %@.", _status[@"user"]] : @"Connected.";
		return [_status[@"relay_up"] boolValue] ? who : [who stringByAppendingString:@" Reconnecting to the relay\u2026"];
	}
	if ([state isEqual:@"login"]) return @"Log in to connect.";
	if ([state isEqual:@"approval"]) return @"Waiting for an admin to approve this device.";
	if ([_status[@"wanted"] boolValue]) return error ?: @"Connecting\u2026";
	return @"Connects this device to your Tailscale network. 6Scale isn't made by Tailscale.";
}

- (NSString *)dnsFooter {
	NSString *full = _status[@"full_name"], *example = nil;
	for (NSDictionary *peer in _status[@"peers"]) if ([peer[@"name"] length]) { full = peer[@"full_name"]; example = peer[@"name"]; break; }
	if ([self.state isEqual:@"on"] && ![_status[@"magic_dns"] boolValue]) return @"MagicDNS is turned off for your network. You can turn it on in Tailscale's admin console.";
	if (example) return [NSString stringWithFormat:@"Reach machines by name, such as %@ or %@.", example, full];
	return @"Reach machines by name instead of by address.";
}

- (NSArray *)specifiers {
	if (!_specifiers) {
		NSMutableArray *list = [NSMutableArray array];
		BOOL on = [self.state isEqual:@"on"];
		for (PSSpecifier *s in [self loadSpecifiersFromPlistName:@"Root" target:self]) {
			NSString *when = [s propertyForKey:@"when"];
			if ([when isEqual:@"login"] && !_status[@"auth_url"]) continue;
			if ([when isEqual:@"on"] && !on) continue;
			if ([when isEqual:@"known"] && ![_status[@"logged_in"] boolValue]) continue;
			if ([when isEqual:@"running"] && !_status) continue;
			if ([s.identifier isEqual:@"main"]) [s setProperty:self.mainFooter forKey:@"footerText"];
			if ([s.identifier isEqual:@"names"]) [s setProperty:self.dnsFooter forKey:@"footerText"];
			[list addObject:s];
		}
		_specifiers = list;
	}
	return _specifiers;
}

- (id)readSetting:(PSSpecifier *)s { return _status[[s propertyForKey:@"key"]] ?: @NO; }
- (id)readText:(PSSpecifier *)s { return [_status[[s propertyForKey:@"key"]] description] ?: @""; }

- (void)changeSetting:(id)value specifier:(PSSpecifier *)s {
	NSString *key = [s propertyForKey:@"key"];
	NSMutableDictionary *status = [_status mutableCopy];
	status[key] = value;      // so the switch doesn't jump back before the daemon catches up
	_status = status;
	NSString *name = [key isEqual:@"wanted"] ? @"on" : key;
	SSAsk(@{@"cmd": @"set", name: @([value boolValue])}, ^(NSDictionary *reply) { [self refresh]; });
}

- (void)refresh {
	SSAsk(@{@"cmd": @"status"}, ^(NSDictionary *status) {
		_status = status;
		_answered = YES;
		NSArray *parts = @[self.mainFooter, self.dnsFooter, self.state, _status[@"auth_url"] ?: @"", _status[@"ip"] ?: @"", _status[@"name"] ?: @"",
			_status[@"wanted"] ?: @"", _status[@"dns"] ?: @"", _status[@"shields"] ?: @"", _status[@"logged_in"] ?: @""];
		NSString *now = [parts componentsJoinedByString:@"\n"];
		if ([now isEqual:_shown]) return;
		_shown = now;
		[self reloadSpecifiers];
	});
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self refresh];
	_timer = [NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[_timer invalidate];      // the timer keeps this object alive until then
	_timer = nil;
}

- (void)askLogOut {
	[[[UIAlertView alloc] initWithTitle:@"Log Out of Tailscale?" message:@"This device leaves your network until you log in again."
		delegate:self cancelButtonTitle:@"Cancel" otherButtonTitles:@"Log Out", nil] show];
}

- (void)alertView:(UIAlertView *)alert clickedButtonAtIndex:(NSInteger)index {
	if (index != alert.cancelButtonIndex) SSAsk(@{@"cmd": @"logout"}, ^(NSDictionary *reply) { [self refresh]; });
}

@end
