#import "StreamAudio.h"
#import "StereoRing.h"
#import "ProcessTap.h"

typedef struct {
  StereoRing ring;
  _Atomic float gain;
} StreamAudioState;

static OSStatus capture(AudioDeviceID device, const AudioTimeStamp *now,
                        const AudioBufferList *in, const AudioTimeStamp *inputTime,
                        AudioBufferList *out, const AudioTimeStamp *outputTime, void *data) {
  StreamAudioState *state = data;
  pushAudio(&state->ring, in);
  return noErr;
}

static OSStatus render(void *data, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                       UInt32 bus, UInt32 n, AudioBufferList *out) {
  if (!out || out->mNumberBuffers != 1 || !out->mBuffers[0].mData ||
      out->mBuffers[0].mDataByteSize < n * 2 * sizeof(float)) return kAudio_ParamError;
  StreamAudioState *state = data;
  pullAudioGain(&state->ring, out->mBuffers[0].mData, n, atomic_load(&state->gain));
  return noErr;
}

@implementation PillStreamAudio {
  AudioObjectID _tap, _device;
  AudioDeviceIOProcID _proc;
  AudioUnit _output;
  StreamAudioState _state;
}

- (instancetype)init {
  self = [super init];
  if (self) atomic_init(&_state.gain, 0.5f);
  return self;
}

- (float)volume {
  return atomic_load(&_state.gain);
}

- (void)setVolume:(float)volume {
  float clamped = volume < 0.0f ? 0.0f : (volume > 1.0f ? 1.0f : volume);
  atomic_store(&_state.gain, clamped);
}

- (BOOL)startWithProcesses:(NSArray<NSNumber *> *)processes {
  [self stop];
  if (!PillOpenTap(processes, @"Pill Stream", YES, &_tap, &_device) || ![self connect]) {
    [self stop];
    return NO;
  }
  return YES;
}

- (BOOL)connect {
  AudioObjectPropertyAddress addr = {kAudioTapPropertyFormat, kAudioObjectPropertyScopeGlobal, 0};
  AudioStreamBasicDescription format = {0};
  UInt32 size = sizeof(format);
  if (AudioObjectGetPropertyData(_tap, &addr, 0, NULL, &size, &format) ||
      format.mFormatID != kAudioFormatLinearPCM || !(format.mFormatFlags & kAudioFormatFlagIsFloat) ||
      format.mBitsPerChannel != 32 || format.mChannelsPerFrame != 2 || format.mSampleRate <= 0) return NO;
  format.mFormatFlags = kAudioFormatFlagsNativeFloatPacked;
  format.mBytesPerPacket = format.mBytesPerFrame = sizeof(float)*2;
  format.mFramesPerPacket = 1;
  AudioComponentDescription desc = {kAudioUnitType_Output, kAudioUnitSubType_DefaultOutput,
                                    kAudioUnitManufacturer_Apple, 0, 0};
  AudioComponent component = AudioComponentFindNext(NULL, &desc);
  if (!component || AudioComponentInstanceNew(component, &_output)) return NO;
  AURenderCallbackStruct callback = {render, &_state};
  if (AudioUnitSetProperty(_output, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
                           0, &format, sizeof(format)) ||
      AudioUnitSetProperty(_output, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input,
                           0, &callback, sizeof(callback)) ||
      AudioUnitInitialize(_output) || AudioOutputUnitStart(_output) ||
      AudioDeviceCreateIOProcID(_device, capture, &_state, &_proc) ||
      AudioDeviceStart(_device, _proc)) return NO;
  return YES;
}

- (BOOL)takeSignal { return atomic_exchange(&_state.ring.signal, false); }

- (void)stop {
  PillCloseTap(&_tap, &_device, &_proc);
  if (_output) {
    AudioOutputUnitStop(_output);
    AudioUnitUninitialize(_output);
    AudioComponentInstanceDispose(_output);
    _output = NULL;
  }
  memset(&_state.ring, 0, sizeof(_state.ring));
}
- (void)dealloc { [self stop]; }
@end
