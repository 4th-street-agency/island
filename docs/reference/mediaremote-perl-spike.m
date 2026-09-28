#import <Foundation/Foundation.h>
#include <dlfcn.h>
typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
void ProbeOnce(void) {
  void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
  GetInfoFn get = (GetInfoFn)dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
  if (!get) { printf("{\"error\":\"no symbol\"}\n"); return; }
  dispatch_semaphore_t s = dispatch_semaphore_create(0);
  get(dispatch_get_global_queue(0,0), ^(NSDictionary *info) {
    NSMutableDictionary *o = [NSMutableDictionary dictionary];
    for (NSString *k in info) { id v = info[k]; if ([v isKindOfClass:[NSString class]] || [v isKindOfClass:[NSNumber class]]) o[k] = v; else if ([v isKindOfClass:[NSData class]]) o[k] = [NSString stringWithFormat:@"<%lu bytes>", (unsigned long)[v length]]; }
    NSData *j = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
    printf("%s\n", j ? [[[NSString alloc] initWithData:j encoding:NSUTF8StringEncoding] UTF8String] : "{}");
    dispatch_semaphore_signal(s);
  });
  dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC));
}
