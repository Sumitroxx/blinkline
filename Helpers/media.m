// blinkline-media: Now Playing for the notch. macOS only lets Apple-signed tools read Now Playing,
// so the app loads this into /usr/bin/perl (Apple's own) and talks to it over pipes.
// stdout: one JSON line whenever something changes. stdin: toggle | next | prev | seek <sec>.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
@interface NSObject (MediaRemote)
- (id)initWithPlayerPath:(id)p;
- (void)requestNowPlayingItemArtworkOnQueue:(dispatch_queue_t)q completion:(void (^)(id, id))b;
- (NSData *)imageData;
@end
typedef Boolean (*SendCmd)(int, NSDictionary *);
typedef void (*SetElapsed)(double);
typedef void (*Register)(dispatch_queue_t);
static id call(id o, NSString *sel) {
  SEL s = NSSelectorFromString(sel);
  if (!o || ![o respondsToSelector:s]) return nil;
  #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
  return [o performSelector:s];
}
static void work(void) {
  void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
  SendCmd send = (SendCmd)dlsym(h, "MRMediaRemoteSendCommand");
  SetElapsed seek = (SetElapsed)dlsym(h, "MRMediaRemoteSetElapsedTime");
  Register reg = (Register)dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
  Class R = NSClassFromString(@"MRNowPlayingRequest");
  const char *own = getenv("BLINKLINE_SHARE");
  NSString *dir = own ? @(own) : [NSHomeDirectory() stringByAppendingPathComponent:@".local/share/usagecard"], *file = [dir stringByAppendingPathComponent:@"nowplaying-art"];
  dispatch_semaphore_t wake = dispatch_semaphore_create(0);
  dispatch_queue_t q = dispatch_queue_create("blinkline.media", DISPATCH_QUEUE_SERIAL);
  if (reg) reg(q);     // macOS wakes us on changes; the slow loop below is only a safety net
  for (NSString *n in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification", @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification", @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"])
    [NSNotificationCenter.defaultCenter addObserverForName:n object:nil queue:nil usingBlock:^(NSNotification *x) { dispatch_semaphore_signal(wake); }];
  dispatch_async(dispatch_get_global_queue(0, 0), ^{
    char buf[256];
    while (fgets(buf, sizeof buf, stdin)) {
      NSString *c = [[NSString stringWithUTF8String:buf] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
      if ([c isEqual:@"toggle"]) send(2, nil);
      else if ([c isEqual:@"next"]) send(4, nil);
      else if ([c isEqual:@"prev"]) send(5, nil);
      else if ([c hasPrefix:@"seek "] && seek) seek([[c substringFromIndex:5] doubleValue]);
      dispatch_semaphore_signal(wake);
    }
    exit(0);   // the app quit
  });
  __block NSString *artFor = @"", *asked = @""; NSString *last = @"";
  for (;;) {
    @autoreleasepool {
      id item = call(R, @"localNowPlayingItem"), path = call(R, @"localNowPlayingPlayerPath");
      NSDictionary *d = call(item, @"nowPlayingInfo");
      NSString *app = [[path valueForKeyPath:@"client.bundleIdentifier"] description] ?: @"", *title = d[@"kMRMediaRemoteNowPlayingInfoTitle"] ?: @"";
      NSString *artId = [NSString stringWithFormat:@"%@|%@", [d[@"kMRMediaRemoteNowPlayingInfoArtworkIdentifier"] description] ?: @"", title];
      if (title.length && path && ![artId isEqual:asked]) {
        asked = artId; NSString *mine = artId;
        id r = [[R alloc] initWithPlayerPath:path];
        [r requestNowPlayingItemArtworkOnQueue:q completion:^(id a, id e) {
          NSData *img = [a respondsToSelector:@selector(imageData)] ? [a imageData] : nil;
          if (img.length) { [img writeToFile:file atomically:YES]; artFor = mine; } else if ([asked isEqual:mine]) { dispatch_after(dispatch_time(0, 3e9), q, ^{ if ([asked isEqual:mine]) asked = @""; }); }
          dispatch_semaphore_signal(wake);
        }];
      }
      NSDate *ts = d[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
      NSDictionary *o = @{ @"title": title, @"artist": d[@"kMRMediaRemoteNowPlayingInfoArtist"] ?: @"",
        @"app": app, @"rate": d[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] ?: @0,
        @"elapsed": d[@"kMRMediaRemoteNowPlayingInfoElapsedTime"] ?: @0, @"duration": d[@"kMRMediaRemoteNowPlayingInfoDuration"] ?: @0,
        @"ts": @(ts ? ts.timeIntervalSince1970 : 0), @"art": title.length && [artFor isEqual:artId] ? file : @"", @"artId": artId };
      NSData *j = [NSJSONSerialization isValidJSONObject:o] ? [NSJSONSerialization dataWithJSONObject:o options:NSJSONWritingSortedKeys error:nil] : nil;
      NSString *s = j ? [[NSString alloc] initWithData:j encoding:NSUTF8StringEncoding] : last;
      if (![s isEqual:last]) { printf("%s\n", s.UTF8String); fflush(stdout); last = s; }
    }
    dispatch_semaphore_wait(wake, dispatch_time(0, 2e9)); usleep(60000);
    while (dispatch_semaphore_wait(wake, DISPATCH_TIME_NOW) == 0) {}
  }
}
// The work runs on its own thread: doing it right here would hold the loader's lock, and artwork would never arrive.
__attribute__((constructor)) static void start(void) {
  if (getenv("USAGECARD_MEDIA")) [NSThread detachNewThreadWithBlock:^{ work(); }];
}
