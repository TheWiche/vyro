#ifndef RUNNER_VYRO_WAVEFORM_DECODER_H_
#define RUNNER_VYRO_WAVEFORM_DECODER_H_

#include <string>
#include <vector>

// Decodes the audio file at |path| with Media Foundation and reduces it to
// |buckets| amplitudes in 0..1. Blocking; call from a worker thread only.
// Initializes/uninitializes COM and Media Foundation for the calling thread.
// Returns false (and leaves |out| empty) when the file cannot be decoded.
bool ComputeWaveformPeaks(const std::wstring& path, int buckets,
                          std::vector<double>* out);

#endif  // RUNNER_VYRO_WAVEFORM_DECODER_H_
