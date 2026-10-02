#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include "IslandMediaBridge.h"

typedef void (*MRGetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*MRGetIsPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRGetPIDFn)(dispatch_queue_t, void (^)(int));
typedef void (*MRRegisterFn)(dispatch_queue_t);
typedef Boolean (*MRSendCommandFn)(int, NSDictionary *);
typedef void (*MRSetElapsedFn)(double);

// MediaRemote command ids.
enum { kCommandPlay = 0, kCommandPause = 1, kCommandTogglePlayPause = 2, kCommandNextTrack = 4, kCommandPreviousTrack = 5 };

static void *mediaRemote;
static MRGetInfoFn getInfo;
static MRGetIsPlayingFn getIsPlaying;
static MRGetPIDFn getPID;
static MRSendCommandFn sendCommand;
static MRSetElapsedFn setElapsed;
static NSString *lastLine;
static dispatch_source_t refreshTimer;

/// Resolves a string constant exported by MediaRemote; falls back to its conventional value.
static NSString *constant(const char *symbol) {
    CFStringRef *pointer = (CFStringRef *)dlsym(mediaRemote, symbol);
    if (pointer && *pointer) return (__bridge NSString *)*pointer;
    return [NSString stringWithUTF8String:symbol];
}

static id stringOrEmpty(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static id numberOrZero(id value) { return [value isKindOfClass:NSNumber.class] ? value : @0; }

static void emitLine(NSString *line) {
    if (line == nil || [line isEqualToString:lastLine]) return;
    lastLine = line;
    fputs(line.UTF8String, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static void emitError(const char *message) {
    printf("{\"type\":\"error\",\"message\":\"%s\"}\n", message);
    fflush(stdout);
}

static void emitState(void) {
    getInfo(dispatch_get_main_queue(), ^(NSDictionary *info) {
        if (info.count == 0) { emitLine(@"{\"type\":\"clear\"}"); return; }
        getIsPlaying(dispatch_get_main_queue(), ^(Boolean playing) {
            getPID(dispatch_get_main_queue(), ^(int pid) {
                NSMutableDictionary *out = [NSMutableDictionary dictionary];
                out[@"type"] = @"state";
                out[@"title"] = stringOrEmpty(info[constant("kMRMediaRemoteNowPlayingInfoTitle")]);
                out[@"artist"] = stringOrEmpty(info[constant("kMRMediaRemoteNowPlayingInfoArtist")]);
                out[@"album"] = stringOrEmpty(info[constant("kMRMediaRemoteNowPlayingInfoAlbum")]);
                out[@"duration"] = numberOrZero(info[constant("kMRMediaRemoteNowPlayingInfoDuration")]);
                out[@"elapsed"] = numberOrZero(info[constant("kMRMediaRemoteNowPlayingInfoElapsedTime")]);
                out[@"rate"] = numberOrZero(info[constant("kMRMediaRemoteNowPlayingInfoPlaybackRate")]);
                id timestamp = info[constant("kMRMediaRemoteNowPlayingInfoTimestamp")];
                NSDate *date = [timestamp isKindOfClass:NSDate.class] ? timestamp : [NSDate date];
                out[@"timestamp"] = @(date.timeIntervalSince1970);
                out[@"playing"] = playing ? @YES : @NO;
                out[@"pid"] = @(pid);
                id artwork = info[constant("kMRMediaRemoteNowPlayingInfoArtworkData")];
                if ([artwork isKindOfClass:NSData.class] && [(NSData *)artwork length] > 0) {
                    out[@"artwork"] = [(NSData *)artwork base64EncodedStringWithOptions:0];
                }
                NSData *json = [NSJSONSerialization dataWithJSONObject:out options:NSJSONWritingSortedKeys error:nil];
                if (json) emitLine([[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]);
            });
        });
    });
}

static void handleCommand(NSString *line) {
    if ([line isEqualToString:@"toggle"]) sendCommand(kCommandTogglePlayPause, nil);
    else if ([line isEqualToString:@"play"]) sendCommand(kCommandPlay, nil);
    else if ([line isEqualToString:@"pause"]) sendCommand(kCommandPause, nil);
    else if ([line isEqualToString:@"next"]) sendCommand(kCommandNextTrack, nil);
    else if ([line isEqualToString:@"previous"]) sendCommand(kCommandPreviousTrack, nil);
    else if ([line hasPrefix:@"seek "]) setElapsed([[line substringFromIndex:5] doubleValue]);
    else if ([line isEqualToString:@"refresh"]) lastLine = nil;
    emitState();
}

void IslandMediaStream(void) {
    @autoreleasepool {
        mediaRemote = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (!mediaRemote) { emitError("MediaRemote did not load"); return; }
        getInfo = (MRGetInfoFn)dlsym(mediaRemote, "MRMediaRemoteGetNowPlayingInfo");
        getIsPlaying = (MRGetIsPlayingFn)dlsym(mediaRemote, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
        getPID = (MRGetPIDFn)dlsym(mediaRemote, "MRMediaRemoteGetNowPlayingApplicationPID");
        sendCommand = (MRSendCommandFn)dlsym(mediaRemote, "MRMediaRemoteSendCommand");
        setElapsed = (MRSetElapsedFn)dlsym(mediaRemote, "MRMediaRemoteSetElapsedTime");
        MRRegisterFn registerForNotifications = (MRRegisterFn)dlsym(mediaRemote, "MRMediaRemoteRegisterForNowPlayingNotifications");
        if (!getInfo || !getIsPlaying || !getPID || !sendCommand || !setElapsed || !registerForNotifications) {
            emitError("MediaRemote symbols missing");
            return;
        }

        registerForNotifications(dispatch_get_main_queue());
        NSArray *names = @[constant("kMRMediaRemoteNowPlayingInfoDidChangeNotification"),
                           constant("kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"),
                           constant("kMRMediaRemoteNowPlayingApplicationDidChangeNotification")];
        for (NSString *name in names) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                                        usingBlock:^(NSNotification *note) { emitState(); }];
        }

        // Safety net for missed notifications.
        refreshTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(refreshTimer, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), 5 * NSEC_PER_SEC, NSEC_PER_SEC);
        dispatch_source_set_event_handler(refreshTimer, ^{ emitState(); });
        dispatch_resume(refreshTimer);

        [NSThread detachNewThreadWithBlock:^{
            char buffer[512];
            while (fgets(buffer, sizeof buffer, stdin)) {
                NSString *raw = [NSString stringWithUTF8String:buffer];
                NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (line.length == 0) continue;
                dispatch_async(dispatch_get_main_queue(), ^{ handleCommand(line); });
            }
            exit(0); // Island closed stdin: it quit or crashed.
        }];

        emitState();
    }
    CFRunLoopRun();
}
