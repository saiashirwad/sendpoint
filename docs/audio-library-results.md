# Audio evaluation results

Written by `tools/audio-eval` at commit `a138747`. Fixtures: 32 `say` clips, fingerprint `17dd2d84b6fc6a64`. Machine: Apple M5.

## Resampling to 16 kHz

**Tone level out, dB, from 48000 Hz. Through 7.5 kHz 0 is ideal; from 8.5 kHz up everything is alias and lower is better**

| resampler | 1.0 kHz | 4.0 kHz | 6.0 kHz | 7.0 kHz | 7.5 kHz | 8.5 kHz | 9.0 kHz | 10.0 kHz | 12.0 kHz | 15.0 kHz | 20.0 kHz |
|---|---|---|---|---|---|---|---|---|---|---|---|
| AVAudioConverter (today) | 0.0 | -0.1 | -2.1 | -5.2 | -7.5 | -14.1 | -18.6 | -31.1 | -90.3 | -94.2 | -108.2 |
| AVAudioConverter, best quality | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | -150.8 | -151.2 | -155.4 | -175.2 | -156.8 | -156.1 |
| webaudio resample | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| webaudio resample per buffer | -31.7 | -31.7 | -31.7 | -31.7 | -30.5 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| MoonSRC Balanced | 0.0 | 0.0 | 0.0 | -0.1 | -5.5 | -75.6 | -83.3 | -95.6 | -110.6 | -123.9 | -136.7 |
| MoonSRC HighQuality | 0.0 | 0.0 | 0.0 | 0.0 | -0.1 | -83.3 | -95.6 | -110.5 | -127.1 | -141.0 | -158.6 |

**Tone level out, dB, from 44100 Hz. Through 7.5 kHz 0 is ideal; from 8.5 kHz up everything is alias and lower is better**

| resampler | 1.0 kHz | 4.0 kHz | 6.0 kHz | 7.0 kHz | 7.5 kHz | 8.5 kHz | 9.0 kHz | 10.0 kHz | 12.0 kHz | 15.0 kHz | 20.0 kHz |
|---|---|---|---|---|---|---|---|---|---|---|---|
| AVAudioConverter (today) | 0.0 | 0.0 | -1.7 | -5.0 | -7.7 | -15.8 | -21.7 | -38.8 | -91.8 | -93.7 | -97.7 |
| AVAudioConverter, best quality | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | -151.1 | -151.1 | -151.8 | -151.5 | -151.5 | -151.9 |
| webaudio resample | 0.0 | 0.0 | -0.1 | -0.1 | -0.1 | -0.2 | -0.3 | -0.4 | -0.7 | -1.5 | -2.9 |
| webaudio resample per buffer | -7.1 | -18.8 | -30.3 | -23.9 | -30.5 | -0.2 | -0.3 | -0.4 | -0.7 | -1.5 | -2.9 |
| MoonSRC Balanced | 0.0 | 0.0 | 0.0 | 0.0 | -5.4 | -78.5 | -94.9 | -99.6 | -145.2 | -138.8 | -143.9 |
| MoonSRC HighQuality | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | -94.9 | -99.7 | -141.7 | -129.1 | -142.5 | -158.3 |

**Synthetic speech, 48 kHz**

| resampler | extra samples | lag, samples | difference from today, dB | ms per minute of audio |
|---|---|---|---|---|
| AVAudioConverter (today) | 0 | 0 | identical | 30.4 |
| AVAudioConverter, best quality | 0 | 0 | -25.4 | 305.8 |
| webaudio resample | 0 | 0 | -17.9 | 3.1 |
| webaudio resample per buffer | 2683 | 13 | 3.0 | 4.8 |
| MoonSRC Balanced | 0 | 0 | -27.8 | 137.7 |
| MoonSRC HighQuality | 0 | 0 | -26.9 | 263.4 |

**Does the size of the tap buffer change the output?**

| resampler | 512 against 1024 frames | 4800 against 1024 frames |
|---|---|---|
| AVAudioConverter (today) | identical | identical |
| MoonSRC Balanced | identical | identical |

## Levels

**Voice tab level per 1024-frame buffer, 4024 buffers**

| how | worst bar difference from today (0 to 1) | µs per buffer |
|---|---|---|
| AnalyserNode samples, then RMS here | 0.0000000 | 18.8 |
| RMS in MoonBit, no library | 0.0000000 | 1.0 |

20 ms frame levels: a nine-line MoonBit function differs from capture.m by at most 7.105427357601002e-15 dB over 4292 frames, takes 0.31 µs per frame, and gives a different release tail in 0 of 605 releases. AnalyserNode cannot do this one: its window must be a power of two and the frame is 320 samples.

## WAV reading

**Worst sample error against what was written (first channel)**

| file | AVAudioFile (today) | WebAudio.decode_wav_bytes | WebAudioPcm.decode_wav | sherpa ReadWave |
|---|---|---|---|---|
| PCM16 | -96 dBFS | -96 dBFS | -96 dBFS | -96 dBFS |
| PCM24 | -144 dBFS | -144 dBFS | -90 dBFS | refused |
| PCM32 | -200 dBFS | -200 dBFS | -90 dBFS | wrong samples |
| float32 | 15349 of 16000 frames, exact | exact | -96 dBFS | exact |
| PCM8 | -48 dBFS | -48 dBFS | -48 dBFS | -48 dBFS |
| PCM16 stereo, right silent | -96 dBFS | -96 dBFS | -96 dBFS | -96 dBFS |
| PCM16 after an odd-sized LIST chunk | -96 dBFS | -96 dBFS | -96 dBFS | refused |
| PCM16, WAVE_FORMAT_EXTENSIBLE header | -96 dBFS | refused | refused | refused |
| float64 | exact | refused | refused | refused |
| PCM16, streamed size 0xFFFFFFFF | -96 dBFS | refused | refused | refused |
| PCM16, size field past the end | -96 dBFS | -96 dBFS | -96 dBFS | refused |
| AIFF | reads | refused | refused | refused |
| AAC in M4A | reads | refused | refused | refused |

One minute of 16 kHz PCM16: AVAudioFile 0.9 ms, WebAudio 1.4 ms (bytes already in memory), sherpa 1.0 ms.

## Voice detection and cuts

moon-silero-vad refuses (`model signature: status=2 (native status 2)`) the Silero file Sendpoint ships, k2-fsa's export. Its rows use the upstream v4.0 export of the same network.

**Speech segments found / overlap with today's (1 is the same audio)**

| take | sherpa (today) | moon-silero-vad defaults | moon-silero-vad matched | its scorer, sherpa's rules |
|---|---|---|---|---|
| Samantha, pauses 200 to 1200 ms | 6 | 4 / 0.890 | 6 / 0.996 | 6 / 1.000 |
| Samantha, loud room | 6 | 3 / 0.895 | 6 / 0.994 | 6 / 1.000 |
| Samantha, 30 dB quieter | 6 | 3 / 0.893 | 6 / 0.996 | 6 / 0.998 |
| Daniel, pauses 200 to 1200 ms | 6 | 4 / 0.901 | 6 / 0.998 | 6 / 1.000 |
| Karen, pauses 200 to 1200 ms | 6 | 4 / 0.898 | 6 / 1.000 | 6 / 1.000 |
| Rishi, pauses 200 to 1200 ms | 6 | 3 / 0.904 | 6 / 0.998 | 6 / 1.000 |
| four voices, about 80 s, cut off while talking | 31 | 9 / 0.917 | 31 / 0.999 | 31 / 1.000 |
| two voices, about 40 s without a pause | 1 | 1 / 0.986 | 1 / 0.993 | 1 / 1.000 |
| keyboard only, 8 s | 1 | 1 / 0.956 | 1 / 0.952 | 1 / 0.952 |
| room floor only, 8 s | 0 | 0 / 1.000 | 0 / 1.000 | 0 / 1.000 |

**Where 244 user marks end up after snapping to a pause**

| detector | cuts inside the intended pause | cuts over 10 ms from today's | furthest from today's, ms |
|---|---|---|---|
| sherpa (today) | 240 of 244 | 0 | 0 |
| moon-silero-vad defaults | 92 of 244 | 244 | 6344 |
| moon-silero-vad matched | 240 of 244 | 44 | 16 |
| its scorer, sherpa's rules | 240 of 244 | 4 | 16 |

**One minute of speech**

| detector | ms |
|---|---|
| sherpa (today) | 99 |
| moon-silero-vad defaults | 117 |
| moon-silero-vad matched | 118 |
| its scorer, sherpa's rules | 115 |

## Effect on transcripts

**parakeet-unified-en-0.6b-int8: 280 words in 32 clips. Word errors / transcripts that differ from today's / transcripts with no right word, left out of the errors**

| resampler | clean | hiss, 15 dB SNR | hiss, 5 dB SNR | 15 kHz whine, -30 dBFS |
|---|---|---|---|---|
| AVAudioConverter (today) | 11 / 0 / 0 | 8 / 0 / 0 | 11 / 0 / 0 | 11 / 0 / 0 |
| today, one sample later | 11 / 0 / 0 | 8 / 0 / 0 | 11 / 0 / 0 | 11 / 0 / 0 |
| AVAudioConverter, best quality | 12 / 1 / 0 | 8 / 0 / 0 | 13 / 1 / 0 | 12 / 1 / 0 |
| webaudio resample | 12 / 1 / 0 | 7 / 3 / 0 | 13 / 2 / 0 | 12 / 1 / 0 |
| webaudio resample per buffer | 10 / 2 / 0 | 8 / 1 / 0 | 14 / 6 / 0 | 12 / 3 / 0 |
| MoonSRC Balanced | 11 / 0 / 0 | 8 / 0 / 0 | 13 / 1 / 0 | 11 / 0 / 0 |

**parakeet-unified-en-0.6b-int8: 139 parts**

| detector | word errors of 1184 in marked takes | of 140 in 40 s without a pause | parts that differ from today's | words from takes with no speech |
|---|---|---|---|---|
| sherpa (today) | 60 | 0 | 0 | 0 |
| moon-silero-vad defaults | 1322 | 0 | 111 | 0 |
| moon-silero-vad matched | 62 | 0 | 2 | 0 |
| its scorer, sherpa's rules | 60 | 0 | 0 | 0 |

**qwen3-asr-0.6b-int8: 280 words in 32 clips. Word errors / transcripts that differ from today's / transcripts with no right word, left out of the errors**

| resampler | clean | hiss, 15 dB SNR | hiss, 5 dB SNR | 15 kHz whine, -30 dBFS |
|---|---|---|---|---|
| AVAudioConverter (today) | 10 / 0 / 0 | 10 / 0 / 0 | 13 / 0 / 1 | 14 / 0 / 0 |
| today, one sample later | 12 / 2 / 0 | 10 / 1 / 1 | 11 / 5 / 0 | 9 / 3 / 0 |
| AVAudioConverter, best quality | 10 / 0 / 0 | 11 / 1 / 0 | 13 / 7 / 0 | 10 / 2 / 0 |
| webaudio resample | 13 / 3 / 0 | 9 / 3 / 0 | 13 / 8 / 0 | 13 / 2 / 1 |
| webaudio resample per buffer | 9 / 1 / 0 | 11 / 3 / 0 | 14 / 13 / 1 | 8 / 6 / 1 |
| MoonSRC Balanced | 13 / 1 / 0 | 7 / 1 / 0 | 17 / 8 / 0 | 7 / 4 / 0 |

**qwen3-asr-0.6b-int8: 139 parts**

| detector | word errors of 1184 in marked takes | of 140 in 40 s without a pause | parts that differ from today's | words from takes with no speech |
|---|---|---|---|---|
| sherpa (today) | 58 | 140 | 0 | 0 |
| moon-silero-vad defaults | 1326 | 140 | 111 | 0 |
| moon-silero-vad matched | 56 | 140 | 2 | 0 |
| its scorer, sherpa's rules | 58 | 140 | 0 | 0 |
