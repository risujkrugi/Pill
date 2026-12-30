#import "AudioMeter.h"
#import "ProcessTap.h"
#import <math.h>
#import <stdatomic.h>

enum { kPillBandCount = 6 };

typedef struct {
  float alpha[kPillBandCount];
  float lp[kPillBandCount];
  float bassAlpha;
  float bassLP;
  float peakLevel;
  float peakBass;
  float peakBands[kPillBandCount];
  _Atomic float level;
  _Atomic float bass;
  _Atomic float bands[kPillBandCount];
} MeterState;

static inline float smoothStep(float prev, float target, float attack, float release) {
  float k = target > prev ? attack : release;
  return prev + (target - prev) * k;
}

// Auto-gain normalization so effects react identically whether Spotify volume is 15% or 100%.
static inline float agcNormalize(float rms, float *peak, float curve) {
  if (rms < 0.00018f) {
    *peak = fmaxf(*peak * 0.996f, 0.001f);
    return 0.0f;
  }
  if (rms > *peak) {
    *peak += (rms - *peak) * 0.35f;
  } else {
    *peak = fmaxf(*peak * 0.9965f, 0.001f);
  }
  float norm = rms / fmaxf(*peak * 0.90f, 0.001f);
  if (norm < 0.0f) norm = 0.0f;
  if (norm > 1.0f) norm = 1.0f;
  return powf(norm, curve);
}

static OSStatus meterCapture(AudioDeviceID device, const AudioTimeStamp *now,
                             const AudioBufferList *in, const AudioTimeStamp *inputTime,
                             AudioBufferList *out, const AudioTimeStamp *outputTime, void *data) {
  MeterState *s = data;
  if (!in || in->mNumberBuffers == 0) return noErr;
  const AudioBuffer *b0 = &in->mBuffers[0];
  if (!b0->mData || b0->mDataByteSize == 0) return noErr;

  UInt32 frames = 0;
  BOOL interleaved = (in->mNumberBuffers == 1 && b0->mNumberChannels >= 2);
  const float *lPtr = b0->mData;
  const float *rPtr = interleaved ? NULL : (in->mNumberBuffers > 1 ? in->mBuffers[1].mData : lPtr);
  if (interleaved) {
    frames = b0->mDataByteSize / (b0->mNumberChannels * sizeof(float));
  } else {
    frames = b0->mDataByteSize / sizeof(float);
  }
  if (frames == 0) return noErr;

  double sumSq = 0.0;
  double bassSq = 0.0;
  double bandSq[kPillBandCount] = {0};
  float bassLP = s->bassLP;
  float lp[kPillBandCount];
  for (int i = 0; i < kPillBandCount; i++) lp[i] = s->lp[i];

  UInt32 ch = b0->mNumberChannels;
  for (UInt32 n = 0; n < frames; n++) {
    float x;
    if (interleaved) {
      x = 0.5f * (lPtr[n * ch] + lPtr[n * ch + 1]);
    } else {
      x = rPtr ? 0.5f * (lPtr[n] + rPtr[n]) : lPtr[n];
    }
    sumSq += (double)x * x;

    bassLP += s->bassAlpha * (x - bassLP);
    bassSq += (double)bassLP * bassLP;

    float prevLP = 0.0f;
    for (int i = 0; i < kPillBandCount; i++) {
      lp[i] += s->alpha[i] * (x - lp[i]);
      float bp = lp[i] - prevLP;
      prevLP = lp[i];
      bandSq[i] += (double)bp * bp;
    }
  }
  s->bassLP = bassLP;
  for (int i = 0; i < kPillBandCount; i++) s->lp[i] = lp[i];

  float inv = 1.0f / (float)frames;
  float levelT = agcNormalize(sqrtf((float)(sumSq * inv)), &s->peakLevel, 1.15f);
  float bassT = agcNormalize(sqrtf((float)(bassSq * inv)), &s->peakBass, 1.45f);
  atomic_store(&s->level, smoothStep(atomic_load(&s->level), levelT, 0.65f, 0.16f));
  atomic_store(&s->bass, smoothStep(atomic_load(&s->bass), bassT, 0.80f, 0.18f));

  for (int i = 0; i < kPillBandCount; i++) {
    float bt = agcNormalize(sqrtf((float)(bandSq[i] * inv)), &s->peakBands[i], 1.35f);
    atomic_store(&s->bands[i], smoothStep(atomic_load(&s->bands[i]), bt, 0.72f, 0.20f));
  }
  return noErr;
}

@implementation PillAudioMeter {
  AudioObjectID _tap, _device;
  AudioDeviceIOProcID _proc;
  MeterState _state;
}

- (BOOL)running {
  return _tap != kAudioObjectUnknown && _proc != NULL;
}

- (void)readLevel:(float *)level bass:(float *)bass bands:(float *)bands {
  if (level) *level = atomic_load(&_state.level);
  if (bass) *bass = atomic_load(&_state.bass);
  if (bands) {
    for (int i = 0; i < kPillBandCount; i++) bands[i] = atomic_load(&_state.bands[i]);
  }
}

- (BOOL)startWithProcesses:(NSArray<NSNumber *> *)processes {
  [self stop];
  if (!PillOpenTap(processes, @"Pill Audio Meter", NO, &_tap, &_device)) {
    [self stop];
    return NO;
  }
  AudioObjectPropertyAddress addr = {kAudioTapPropertyFormat, kAudioObjectPropertyScopeGlobal, 0};
  AudioStreamBasicDescription format = {0};
  UInt32 size = sizeof(format);
  double sr = 48000.0;
  if (AudioObjectGetPropertyData(_tap, &addr, 0, NULL, &size, &format) == noErr &&
      format.mSampleRate > 1000.0) {
    sr = format.mSampleRate;
  }

  _state.bassLP = 0.0f;
  _state.peakLevel = 0.004f;
  _state.peakBass = 0.004f;
  _state.bassAlpha = 1.0f - expf((float)(-2.0 * M_PI * 150.0 / sr));
  static const double cutoffs[kPillBandCount] = {110.0, 240.0, 520.0, 1200.0, 2800.0, 6500.0};
  for (int i = 0; i < kPillBandCount; i++) {
    _state.lp[i] = 0.0f;
    _state.peakBands[i] = 0.004f;
    _state.alpha[i] = 1.0f - expf((float)(-2.0 * M_PI * cutoffs[i] / sr));
    atomic_store(&_state.bands[i], 0.0f);
  }
  atomic_store(&_state.level, 0.0f);
  atomic_store(&_state.bass, 0.0f);

  if (AudioDeviceCreateIOProcID(_device, meterCapture, &_state, &_proc) != noErr ||
      AudioDeviceStart(_device, _proc) != noErr) {
    [self stop];
    return NO;
  }
  return YES;
}

- (void)stop {
  PillCloseTap(&_tap, &_device, &_proc);
  atomic_store(&_state.level, 0.0f);
  atomic_store(&_state.bass, 0.0f);
  for (int i = 0; i < kPillBandCount; i++) atomic_store(&_state.bands[i], 0.0f);
}

- (void)dealloc {
  [self stop];
}

@end
