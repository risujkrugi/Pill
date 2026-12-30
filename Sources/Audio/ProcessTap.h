#pragma once
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>

// A private aggregate with only the named process tap, never a hardware input.
// The caller owns partial results and must call PillCloseTap even on failure.
static inline BOOL PillOpenTap(NSArray<NSNumber *> *processes, NSString *name, BOOL reroute,
                               AudioObjectID *tapID, AudioObjectID *device) {
  if (!processes.count) return NO;
  CATapDescription *tap = [[CATapDescription alloc] initStereoMixdownOfProcesses:processes];
  tap.name = name;
  tap.privateTap = YES;
  tap.processRestoreEnabled = YES;
  tap.muteBehavior = reroute ? CATapMutedWhenTapped : CATapUnmuted;
  if (AudioHardwareCreateProcessTap(tap, tapID) != noErr) return NO;
  NSDictionary *config = @{
    @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
    @kAudioAggregateDeviceNameKey: name,
    @kAudioAggregateDeviceIsPrivateKey: @YES,
    @kAudioAggregateDeviceTapAutoStartKey: @YES,
    @kAudioAggregateDeviceTapListKey: @[@{ @kAudioSubTapUIDKey: tap.UUID.UUIDString }]
  };
  return AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)config, device) == noErr;
}

static inline void PillCloseTap(AudioObjectID *tap, AudioObjectID *device, AudioDeviceIOProcID *proc) {
  if (*device && *proc) {
    AudioDeviceStop(*device, *proc);
    AudioDeviceDestroyIOProcID(*device, *proc);
  }
  if (*device) AudioHardwareDestroyAggregateDevice(*device);
  if (*tap) AudioHardwareDestroyProcessTap(*tap);
  *proc = NULL;
  *tap = *device = kAudioObjectUnknown;
}
