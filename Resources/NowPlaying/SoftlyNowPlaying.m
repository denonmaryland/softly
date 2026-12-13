// Pauses and resumes whatever is in macOS Now Playing: a video in Ardia,
// Chrome, Safari or Arc, Music, Spotify, a podcast app.
//
// Since macOS 15.4 only Apple's own programs may read Now Playing, so this
// library is loaded into /usr/bin/perl, which may (the approach of the
// open-source mediaremote-adapter). Sending commands needs no such host, but
// without reading, Softly could start something you had paused yourself.
//
//   /usr/bin/perl -e <loader> libSoftlyNowPlaying.dylib softly_np_pause
//       prints "paused <pid>" if something was playing and is now paused,
//       otherwise "idle <pid>"
//   SOFTLY_NP_PID=<pid> ... softly_np_resume
//       plays again only if that same app is still Now Playing and paused;
//       prints "resumed <pid>" or "skipped <pid>"
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

typedef void (*IsPlaying)(dispatch_queue_t, void (^)(Boolean));
typedef void (*GetPID)(dispatch_queue_t, void (^)(int));
typedef Boolean (*SendCommand)(unsigned int, CFDictionaryRef);
enum { kPlay = 0, kPause = 1 };

static IsPlaying isPlaying;
static GetPID nowPlayingPID;
static SendCommand sendCommand;

static int load(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!h) return 0;
    isPlaying = (IsPlaying)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    nowPlayingPID = (GetPID)dlsym(h, "MRMediaRemoteGetNowPlayingApplicationPID");
    sendCommand = (SendCommand)dlsym(h, "MRMediaRemoteSendCommand");
    return isPlaying && nowPlayingPID && sendCommand;
}

// Whether the Now Playing app is playing, and its pid (0: none, or no answer within 2 s).
static void state(Boolean *playing, int *pid) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_queue_t q = dispatch_queue_create("softly.nowplaying", DISPATCH_QUEUE_SERIAL);
    __block Boolean p = 0;
    __block int id = 0;
    isPlaying(q, ^(Boolean b) {
        p = b;
        nowPlayingPID(q, ^(int x) { id = x; dispatch_semaphore_signal(done); });
    });
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
    *playing = p;
    *pid = id;
}

__attribute__((visibility("default"))) void softly_np_pause(void) {
    if (!load()) { printf("unavailable 0\n"); fflush(stdout); return; }
    Boolean playing; int pid;
    state(&playing, &pid);
    if (playing && pid > 0 && sendCommand(kPause, NULL)) printf("paused %d\n", pid);
    else printf("idle %d\n", pid);
    fflush(stdout);
}

__attribute__((visibility("default"))) void softly_np_resume(void) {
    const char *want = getenv("SOFTLY_NP_PID");
    int expected = want ? atoi(want) : 0;
    if (!load() || expected <= 0) { printf("skipped 0\n"); fflush(stdout); return; }
    Boolean playing; int pid;
    state(&playing, &pid);
    if (pid == expected && !playing && sendCommand(kPlay, NULL)) printf("resumed %d\n", pid);
    else printf("skipped %d\n", pid);
    fflush(stdout);
}
