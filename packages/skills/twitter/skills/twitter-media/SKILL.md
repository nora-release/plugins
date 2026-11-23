---
name: twitter-media
description: |
  Read a shared Twitter / X post without logging in: its text, author, images, videos and thumbnails, via the public fxtwitter API.
  Use whenever the person shares an x.com or twitter.com link, or asks "what's in this tweet / what did they post".
metadata:
  displayName: Tweet Reader
  icon: link
  color: cyan
  placeholder: Paste an x.com link
---

# Tweet Reader

X blocks plain scraping; the free fxtwitter API returns a post as JSON with no account.

## Fetch

```bash
URL='https://x.com/someone/status/1234567890?s=20'
CLEAN=$(printf '%s' "$URL" | sed -E 's/[?#].*//; s:/*$::')
USER=$(printf '%s' "$CLEAN" | sed -E 's#^https?://(www\.|mobile\.)?(x|twitter|fxtwitter|vxtwitter)\.com/([^/]+)/.*#\3#')
ID=$(printf '%s' "$CLEAN" | sed -E 's#.*/status(es)?/([0-9]+).*#\2#')

curl -fsSL "https://api.fxtwitter.com/$USER/status/$ID" | jq '{
  author: .tweet.author.name, handle: .tweet.author.screen_name,
  text: .tweet.text, created: .tweet.created_at,
  likes: .tweet.likes, retweets: .tweet.retweets,
  quote: .tweet.quote.text,
  media: [.tweet.media.all[]? | {type, url, thumbnail_url}]
}'
```

If fxtwitter fails, `https://api.vxtwitter.com/$USER/status/$ID` has a similar shape.

## Look at the media

```bash
DIR=$(mktemp -d "${TMPDIR:-/tmp}/nora-tweet-XXXXXX")
curl -fsSL -o "$DIR/photo.jpg" "<photo url>"            # then read it
curl -fsSL -o "$DIR/thumb.jpg" "<thumbnail_url>"        # a video's still
curl -fsSL -o "$DIR/video.mp4" "<video url>"            # best: highest-bitrate mp4 in .tweet.media.videos[].variants
```

For what happens in a video, use the video-reader skill on `video.mp4` when the Media Reader plugin is installed; otherwise describe the thumbnail and say the video itself was not watched. If the person wants to keep a file, move it to `~/Downloads` and give the path.

## Reply

Author and handle, the text (translated if it is not in the person's language, with the original kept), what the images or video show, and the link. `possibly_sensitive: true` posts still load; mention it.

For searching, timelines, or anything needing a login, use the twitter-cli skill.
