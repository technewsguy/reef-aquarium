# Sound sources

- `ost_low_E/F.wav`, `ost_full_E/F.wav`, `ost_stab.wav`: synthesised by
  `tools/synth_shark_audio.py` (no recordings).
- `crunch.wav`: from the user's own recording, `~/crunch.wav` (7.85 s, 44.1 kHz), given 2026-12-15.
  Only the crunch was kept, 3.27 to 3.84 s:
  ```
  ffmpeg -i crunch.wav -af "atrim=start=3.27:end=3.84,asetpts=N/SR/TB,highpass=f=70,afftdn=nf=-60:nr=15,afade=t=in:d=0.004,afade=t=out:st=0.50:d=0.07,aresample=48000,volume=22.2dB" -ac 2 crunch.wav
  ```
  The settings are: 70 Hz high-pass, light noise reduction, 4 ms fade-in, 70 ms fade-out, and a
  gain that puts the peak at −1 dBFS.
- `chomp.wav` (a bite that misses): from the user's own recording, `~/chomp.wav` (1.42 s, 44.1 kHz),
  given 2026-12-15. Only the chomp was kept, 0.60 to 0.86 s; it was already at full level:
  ```
  ffmpeg -i chomp.wav -af "atrim=start=0.60:end=0.86,asetpts=N/SR/TB,highpass=f=30,afade=t=in:d=0.003,afade=t=out:st=0.18:d=0.08,aresample=48000,volume=-1dB" -ac 2 chomp.wav
  ```
- `water.ogg`, `water2.ogg`, `water3.ogg`: the bubbling-water sounds, from the user's own recordings
  `~/water.wav` (60.4 s), `~/water2.wav` (60.3 s, +3.6 dB) and `~/water3.wav` (60.4 s, +0.6 dB), given
  2026-12-20, levelled to match, 44.1 kHz stereo;
  the last 2 s of each cross-faded into its start so it loops seamlessly, Vorbis q5.
