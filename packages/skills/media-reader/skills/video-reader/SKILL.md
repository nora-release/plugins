---
name: video-reader
description: |
  Watch and listen to a video or audio file locally: transcript of what is said, contact sheets of the picture, and full-size frames for details. Nothing is uploaded.
  Use when the person sends a video or audio file and asks what is in it, what someone said, to summarize it, or to find a moment.
metadata:
  displayName: Video Reader
  icon: film
  color: purple
  placeholder: Drop in a video and ask about it
---

# Video Reader

A local pipeline: transcript to find *when*, contact sheets to see *what*, single frames for *details*. Nothing leaves this Mac.

Needs `ffmpeg`. If it is missing, say so and offer `brew install ffmpeg`; do not install without a yes.

```bash
WORK=$(mktemp -d "${TMPDIR:-/tmp}/nora-video-XXXXXX")
ffprobe -v error -show_entries format=duration:stream=codec_type,codec_name,width,height -of json "$VIDEO"
```

No audio stream → skip the transcript. Audio-only question or file → do only the transcript.

## 1. Transcript

```bash
ffmpeg -v error -i "$VIDEO" -vn -ac 1 -ar 16000 "$WORK/audio.wav"
command -v whisper whisper-cli whisper-cpp mlx_whisper mlx-qwen3-asr faster-whisper 2>/dev/null
```

Use a tool that is already installed (or one memory says the person uses), with timestamped output:

```bash
whisper "$WORK/audio.wav" --model turbo --output_format srt --output_dir "$WORK"
```

None installed → tell the person, suggest one (`uv tool install openai-whisper`, or an MLX build on Apple Silicon), and ask before installing. Meanwhile the frames may still answer the question.

- A hint (`--initial_prompt "<names, jargon>"`) helps with names, especially in Chinese — but on a silent video it can make whisper "hear" on-topic speech. If a hinted transcript looks suspiciously on-topic, re-run without it.
- Near-empty transcript on a music-only video means the information is on screen: read the frames.

## 2. Contact sheets

About 48 frames in three 4×4 sheets, each stamped with its time:

```bash
DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$VIDEO")
STEP=$(awk -v d="$DUR" 'BEGIN{s=d/48; if(s<1)s=1; printf "%.2f", s}')
ffmpeg -v error -i "$VIDEO" -vf "fps=1/$STEP,scale=480:-1,drawtext=text='%{pts\:hms}':x=8:y=8:fontsize=28:fontcolor=white:box=1:boxcolor=black@0.6,tile=4x4" -q:v 3 "$WORK/sheet-%02d.jpg"
ls "$WORK"/sheet-*.jpg
```

`read` each sheet. If this ffmpeg lacks `drawtext`, drop that filter: cell n (from 0) of sheet k (from 1) is at `((k-1)*16 + n) * STEP` seconds. For short or fast videos, lower `STEP`.

## 3. Detail frames

For a moment the transcript or a sheet points at:

```bash
ffmpeg -v error -ss 83.5 -i "$VIDEO" -frames:v 1 -vf scale=1500:-1 "$WORK/at-83.5.jpg"
```

Use these for on-screen text, code, UI, small objects.

## Answer

Cite times (`01:23`) for what you describe. Say plainly what you could not tell — motion between frames is a guess from stills, and without a transcript you do not know what was said.

```bash
rm -rf "$WORK"
```
