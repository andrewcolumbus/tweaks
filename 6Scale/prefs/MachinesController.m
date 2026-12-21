#import "Headers.h"
#import <QuartzCore/QuartzCore.h>
#import "Daemon.h"

@interface SSMachinesController : PSViewController <UITableViewDataSource, UITableViewDelegate, UIActionSheetDelegate>
@end

static UIImage *Dot(BOOL online) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(14, 14), NO, 0);
	CGContextRef c = UIGraphicsGetCurrentContext();
	CGFloat top[4] = {0.45, 0.85, 0.35, 1}, bottom[4] = {0.15, 0.6, 0.1, 1}, both[8], places[2] = {0, 1};
	for (int i = 0; i < 4; i++) { both[i] = online ? top[i] : i == 3 ? 1 : 0.85; both[4 + i] = online ? bottom[i] : i == 3 ? 1 : 0.65; }
	CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
	CGGradientRef g = CGGradientCreateWithColorComponents(rgb, both, places, 2);
	CGContextAddEllipseInRect(c, CGRectMake(1, 1, 12, 12));
	CGContextClip(c);
	CGContextDrawLinearGradient(c, g, CGPointMake(0, 1), CGPointMake(0, 13), 0);
	CGGradientRelease(g);
	CGColorSpaceRelease(rgb);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@implementation SSMachinesController {
	UITableView *_table;
	NSArray *_machines;
	NSDictionary *_chosen;
	NSTimer *_timer;
}

- (void)loadView {
	_table = [[UITableView alloc] initWithFrame:[UIScreen mainScreen].applicationFrame style:UITableViewStylePlain];
	_table.dataSource = self;
	_table.delegate = self;
	self.view = _table;
	self.title = @"Machines";
}

- (void)refresh {
	SSAsk(@{@"cmd": @"status"}, ^(NSDictionary *status) {
		NSArray *sorted = [status[@"peers"] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
			NSComparisonResult r = [b[@"online"] compare:a[@"online"]];   // online first
			return r ? r : [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
		}];
		if ([sorted isEqual:_machines] || _table.dragging || _table.decelerating) return;
		_machines = sorted;
		[_table reloadData];
	});
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _machines.count; }

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
	UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"machine"];
	if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"machine"];
	NSDictionary *m = _machines[path.row];
	BOOL online = [m[@"online"] boolValue];
	NSMutableArray *details = [NSMutableArray arrayWithObject:m[@"ip"]];
	if ([m[@"os"] length]) [details addObject:m[@"os"]];
	if ([m[@"path"] length]) [details addObject:[m[@"path"] hasPrefix:@"direct"] ? @"direct" : m[@"path"]];
	cell.textLabel.text = m[@"name"];
	cell.textLabel.textColor = online ? [UIColor blackColor] : [UIColor grayColor];
	cell.detailTextLabel.text = [details componentsJoinedByString:@"  \u00b7  "];
	cell.imageView.image = Dot(online);
	return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
	[table deselectRowAtIndexPath:path animated:YES];
	_chosen = _machines[path.row];
	UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:_chosen[@"full_name"] delegate:self cancelButtonTitle:@"Cancel"
		destructiveButtonTitle:nil otherButtonTitles:@"Copy Address", @"Copy Name", @"Check Connection", nil];
	[sheet showInView:self.view.window];
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)index {
	NSDictionary *m = _chosen;
	if (index == 0) [UIPasteboard generalPasteboard].string = m[@"ip"];
	if (index == 1) [UIPasteboard generalPasteboard].string = m[@"full_name"];
	if (index != 2) return;
	UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
	[spinner startAnimating];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:spinner];
	SSAsk(@{@"cmd": @"ping", @"who": m[@"ip"]}, ^(NSDictionary *reply) {
		self.navigationItem.rightBarButtonItem = nil;
		NSString *via = reply[@"via"], *text = reply[@"error"] ?: @"The 6Scale service isn't running.";
		if (via) {
			NSString *how = [via hasPrefix:@"direct"] ? @"over a direct connection" : @"through a Tailscale relay";
			text = [NSString stringWithFormat:@"It answered in %d ms, %@.", [reply[@"ms"] intValue], how];
		}
		[[[UIAlertView alloc] initWithTitle:m[@"name"] message:text delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
	});
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self refresh];
	_timer = [NSTimer scheduledTimerWithTimeInterval:3 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[_timer invalidate];
	_timer = nil;
}

@end
