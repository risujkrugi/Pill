#pragma once
#include <stdatomic.h>
#include <stdbool.h>
#include <math.h>
#include <string.h>
#include <CoreAudio/CoreAudio.h>

// One Core Audio producer and one output consumer. Indices count stereo frames.
enum { RingCapacity = 16384 };
typedef struct {
  float frames[RingCapacity][2];
  atomic_uint read, write;
  atomic_bool signal;
} StereoRing;

static inline void pushAudio(StereoRing *r, const AudioBufferList *input) {
  if (!input || !input->mNumberBuffers) return;
  const AudioBuffer *a = input->mBuffers;
  unsigned stride = a->mNumberChannels;
  if (!a->mData || (stride != 1 && stride != 2)) return;
  const float *left = a->mData;
  const float *right = left + 1;
  unsigned n = a->mDataByteSize / (sizeof(float) * stride);
  if (stride == 1) {
    if (input->mNumberBuffers != 2 || !a[1].mData || a[1].mNumberChannels != 1 ||
        a[1].mDataByteSize != a->mDataByteSize) return;
    right = a[1].mData;
  }
  unsigned w = atomic_load(&r->write), used = w - atomic_load(&r->read);
  if (n > RingCapacity - used) return;
  for (unsigned i = 0; i < n; i++) {
    float *frame = r->frames[(w+i) % RingCapacity];
    frame[0] = left[i*stride];
    frame[1] = right[i*stride];
  }
  atomic_store(&r->write, w+n);
}

static inline void pullAudioGain(StereoRing *r, float *out, unsigned n, float gain) {
  unsigned pos = atomic_load(&r->read), available = atomic_load(&r->write) - pos;
  if (available > 8192 && n <= 4096) {
    pos += available - 4096;
    available = 4096;
  }
  unsigned count = n < available ? n : available;
  bool audible = false;
  for (unsigned i = 0; i < count; i++) {
    const float *frame = r->frames[(pos+i) % RingCapacity];
    float l = frame[0];
    float rr = frame[1];
    audible |= fabsf(l) > 0.0001f || fabsf(rr) > 0.0001f;
    out[i*2] = l * gain;
    out[i*2+1] = rr * gain;
  }
  memset(out+count*2, 0, (n-count)*2*sizeof(float));
  atomic_store(&r->read, pos+count);
  if (audible) atomic_store(&r->signal, true);
}

static inline void pullAudio(StereoRing *r, float *out, unsigned n) {
  pullAudioGain(r, out, n, 1.0f);
}
