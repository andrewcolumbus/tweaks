#import "Daemon.h"
#include "../daemon/ipc.h"

void SSAsk(NSDictionary *request, void (^reply)(NSDictionary *)) {
	static dispatch_queue_t queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ queue = dispatch_queue_create("com.andrewcolumbus.6scale.settings", NULL); });
	NSData *data = [NSJSONSerialization dataWithJSONObject:request options:0 error:NULL];
	NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
	dispatch_async(queue, ^{
		char *raw = ipc_call(IPC_PATH, text.UTF8String);
		NSDictionary *answer = nil;
		if (raw) {
			NSData *bytes = [NSData dataWithBytesNoCopy:raw length:strlen(raw) freeWhenDone:YES];
			answer = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
		}
		dispatch_async(dispatch_get_main_queue(), ^{ if (reply) reply(answer); });
	});
}
