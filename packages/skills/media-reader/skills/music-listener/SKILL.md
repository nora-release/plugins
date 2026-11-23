---
name: music-listener
description: |
  Listen to a music or audio file and talk about it: genre, mood, tempo, instruments, and lyrics, from its tags, a spectrogram, and a transcript.
  Use when the person shares a song or audio file, asks what you think of it, what song it is, or what the lyrics say.
metadata:
  displayName: Music Listener
  icon: headphones
  color: pink
  placeholder: Drop in a song and ask what you think
---

# Music Listener

You cannot hear audio directly, so build a picture of it from three things, then react like a person who listened.

Needs `ffmpeg` (with `ffprobe`). If it is missing, say so and offer `brew install ffmpeg`; do not install without a yes.

```bash
WORK=$(mktemp -d "${TMPDIR:-/tmp}/nora-music-XXXXXX")
```

## 1. Tags and format

```bash
ffprobe -v quiet -print_format json -show_format -show_streams "$AUDIO"
```

Duration, bitrate, sample rate, and title / artist / album tags if present. Tags that name the song are the strongest clue — use them.

## 2. Spectrogram

```bash
ffmpeg -v error -i "$AUDIO" -lavfi showspectrumpic=s=1000x300:legend=1 -frames:v 1 "$WORK/spectrum.png" -y
```

`read` the image. Dense lows = bass-heavy; bright highs = airy or crisp; regular vertical stripes = a steady beat (count them against the time axis for a rough tempo); gaps = breaks; a wide steady band in the middle = vocals.

## 3. Lyrics

```bash
ffmpeg -v error -i "$AUDIO" -ac 1 -ar 16000 "$WORK/audio.wav" -y
command -v whisper whisper-cli whisper-cpp mlx_whisper faster-whisper 2>/dev/null
```

Use whichever speech-to-text tool exists, e.g. `whisper "$WORK/audio.wav" --model turbo --output_format txt --output_dir "$WORK"`. None installed → skip lyrics, say so, and mention `uv tool install openai-whisper` (or an MLX build on Apple Silicon) as an option. Whisper often mangles singing; partial lyrics are still useful.

For audio over 10 minutes, analyze a two-minute stretch: `ffmpeg -ss 60 -t 120 -i "$AUDIO" …`.

## 4. React

Combine it all and talk naturally: the style it sounds like, the mood, what stands out in the arrangement, what the lyrics are about, what it reminds you of. Be honest — if it is not to your taste, say so kindly. If it is the person's own music, be encouraging and specific.

Never claim to have heard a detail you only guessed; "the spectrogram suggests…" is fine.

```bash
rm -rf "$WORK"
```
