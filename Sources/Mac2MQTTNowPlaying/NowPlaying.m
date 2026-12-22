// Now Playing helper for the service (mac2mqtt-had).
// Seit macOS 15.4 liefert MediaRemote nur noch Apple-Plattformprozessen echte Daten.
// The service therefore starts /usr/bin/perl, which loads this library and calls mac2mqtt_np_stream().
// Ausgabe: eine JSON-Zeile pro Änderung (und alle 30 s als Lebenszeichen), z. B.
//   {"playing":true,"pid":123,"bundle":"com.apple.Music","title":"…","artist":"…"}
// macOS meldet Änderungen von sich aus; regelmäßig nachgefragt wird nur mit dem Lebenszeichen.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <signal.h>
#include <unistd.h>
#include "Mac2MQTTNowPlaying.h"

typedef void (*MRRegister)(dispatch_queue_t);
typedef void (*MRGetInfo)(dispatch_queue_t, void (^)(CFDictionaryRef));
typedef void (*MRGetPid)(dispatch_queue_t, void (^)(int));
typedef void (*MRGetPlaying)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetClient)(dispatch_queue_t, void (^)(CFTypeRef));
typedef CFStringRef (*MRClientString)(CFTypeRef);

static MRGetInfo getInfo;
static MRGetPid getPid;
static MRGetPlaying getPlaying;
static MRGetClient getClient;
static MRClientString getBundle, getParentBundle;

/// Wartet höchstens 1,5 s auf eine Antwort von MediaRemote.
static void ask(void (^request)(dispatch_queue_t queue, dispatch_block_t done)) {
    dispatch_semaphore_t s = dispatch_semaphore_create(0);
    request(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ dispatch_semaphore_signal(s); });
    dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)));
}

static NSString *currentState(void) {
    NSMutableDictionary *state = [NSMutableDictionary dictionary];
    __block NSDictionary *info = nil;
    __block int playing = -1;
    __block int pid = -1;
    __block NSString *bundle = nil;

    ask(^(dispatch_queue_t q, dispatch_block_t done) {
        getInfo(q, ^(CFDictionaryRef d) { info = [(__bridge NSDictionary *)d copy]; done(); });
    });
    ask(^(dispatch_queue_t q, dispatch_block_t done) {
        getPlaying(q, ^(Boolean b) { playing = b ? 1 : 0; done(); });
    });
    if (getPid) ask(^(dispatch_queue_t q, dispatch_block_t done) {
        getPid(q, ^(int p) { pid = p; done(); });
    });
    if (getClient && getBundle) ask(^(dispatch_queue_t q, dispatch_block_t done) {
        getClient(q, ^(CFTypeRef client) {
            // Browser spielen in einem Hilfsprozess ab; gemeint ist dann die App, zu der er gehört.
            CFStringRef name = client && getParentBundle ? getParentBundle(client) : NULL;
            if (client && !name) name = getBundle(client);
            bundle = [(__bridge NSString *)name copy];
            done();
        });
    });

    // Rate ist am verlässlichsten; ohne Rate gilt der „isPlaying“-Wert der Now-Playing-App.
    id rate = info[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
    BOOL isPlaying = [rate respondsToSelector:@selector(doubleValue)] ? [rate doubleValue] > 0.01 : playing == 1;
    state[@"playing"] = isPlaying ? @YES : @NO;
    if (pid > 0) state[@"pid"] = @(pid);
    if (bundle) state[@"bundle"] = bundle;
    id title = info[@"kMRMediaRemoteNowPlayingInfoTitle"], artist = info[@"kMRMediaRemoteNowPlayingInfoArtist"];
    if ([title isKindOfClass:NSString.class]) state[@"title"] = title;
    if ([artist isKindOfClass:NSString.class]) state[@"artist"] = artist;

    NSData *json = [NSJSONSerialization dataWithJSONObject:state options:NSJSONWritingSortedKeys error:NULL];
    return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
}

void mac2mqtt_np_stream(void) {
    signal(SIGPIPE, SIG_DFL);   // service ends -> pipe closed -> the helper ends at its next write at the latest
    void *fw = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    MRRegister registerNotifications = fw ? (MRRegister)dlsym(fw, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
    getInfo = fw ? (MRGetInfo)dlsym(fw, "MRMediaRemoteGetNowPlayingInfo") : NULL;
    getPid = fw ? (MRGetPid)dlsym(fw, "MRMediaRemoteGetNowPlayingApplicationPID") : NULL;
    getPlaying = fw ? (MRGetPlaying)dlsym(fw, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
    getClient = fw ? (MRGetClient)dlsym(fw, "MRMediaRemoteGetNowPlayingClient") : NULL;
    getBundle = fw ? (MRClientString)dlsym(fw, "MRNowPlayingClientGetBundleIdentifier") : NULL;
    getParentBundle = fw ? (MRClientString)dlsym(fw, "MRNowPlayingClientGetParentAppBundleIdentifier") : NULL;
    if (!getInfo || !getPlaying) { printf("{\"error\":\"mediaremote\"}\n"); fflush(stdout); return; }

    dispatch_queue_t queue = dispatch_queue_create("mac2mqtt.nowplaying", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_UTILITY, 0));
    __block NSString *last = nil;
    __block BOOL scheduled = NO;

    void (^write)(BOOL) = ^(BOOL always) {
        @autoreleasepool {
            NSString *line = currentState();
            if (!line || (!always && [line isEqualToString:last])) return;
            if (printf("%s\n", line.UTF8String) < 0 || fflush(stdout) != 0) exit(0);
            last = line;
        }
    };

    // Zu einer Änderung gehören viele Meldungen kurz hintereinander: sammeln, dann einmal nachsehen.
    if (registerNotifications) {
        NSArray *names = @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                           @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                           @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"];
        for (NSString *name in names) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
                dispatch_async(queue, ^{
                    if (scheduled) return;
                    scheduled = YES;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), queue, ^{ scheduled = NO; write(NO); });
                });
            }];
        }
        registerNotifications(queue);
    }

    // Endet der Dienst, endet auch der Helfer.
    dispatch_source_t parent = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)getppid(), DISPATCH_PROC_EXIT, queue);
    dispatch_source_set_event_handler(parent, ^{ exit(0); });
    dispatch_resume(parent);

    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    uint64_t interval = (registerNotifications ? 30 : 1) * NSEC_PER_SEC;
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, interval, interval / 10);
    dispatch_source_set_event_handler(timer, ^{ write(YES); });
    dispatch_resume(timer);
    dispatch_semaphore_wait(dispatch_semaphore_create(0), DISPATCH_TIME_FOREVER);
}
