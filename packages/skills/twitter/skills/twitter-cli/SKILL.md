---
name: twitter-cli
description: |
  Twitter / X with the person's logged-in account: search tweets (keywords, from/to, language, dates, min likes, media), read a tweet and its replies, browse a user's posts, profile and followers, the home timeline, bookmarks, lists and Articles; and, only when explicitly asked, like, retweet, bookmark, follow, post, reply, quote or delete.
  For just reading one shared x.com link, the twitter-media skill (no login) is enough.
metadata:
  displayName: Twitter / X
  icon: bird
  color: gray
  placeholder: What to search or read on X
---

# Twitter / X

Uses the open-source [`twitter-cli`](https://github.com/jackwener/twitter-cli) by jackwener. Run every command through `scripts/twitter` in this skill's folder (the folder of the SKILL.md path you were given) — it finds an installed `twitter`, else runs it with `uvx`, and picks up the macOS proxy:

```bash
TW="<this skill's folder>/scripts/twitter"
bash "$TW" status --yaml
```

For heavy use, the person can install it once: `uv tool install twitter-cli`.

## Rules

- One request at a time; never run several in parallel. The client paces itself to keep the account safe.
- Always bound lists with `--max`.
- Prefer `--yaml` (or `--json` when you will parse with `jq`).
- Cookies are secrets: never ask the person to paste `auth_token` / `ct0` into the chat.
- Write actions act on the person's real account. Run one only when they asked for exactly that action, and show the final text before posting.

## Sign-in

X has no anonymous search; the CLI reads the person's browser session (Arc / Chrome / Edge / Firefox / Brave), or `TWITTER_AUTH_TOKEN` + `TWITTER_CT0`.

- They must be logged in to x.com in one of those browsers.
- The first read from a Chromium browser shows a Keychain prompt ("Chrome Safe Storage"): tell them to allow it, and wait — do not retry while it is open.
- Choose a browser/profile: `TWITTER_BROWSER=chrome`, `TWITTER_CHROME_PROFILE="Profile 2"`.
- Still unreachable (DNS timeout, reset)? Ask for their proxy and pass `TWITTER_PROXY=http://127.0.0.1:7890`.

Errors: `not_authenticated` → log in to x.com, retry `status`; `rate_limited` → wait a few minutes or lower `--max`; `not_found` → wrong id/handle, deleted or protected.

## Read

```bash
bash "$TW" search "AI agent" --max 30 --yaml
bash "$TW" search "AI agent" -t latest --max 50 --yaml        # top | latest | photos | videos
bash "$TW" search "python" --from elonmusk --lang en --since 2026-01-01 --yaml
bash "$TW" search "rust" --has links --min-likes 100 --yaml   # --has links|images|videos|media
bash "$TW" search --from bbc --exclude retweets --exclude replies --yaml
bash "$TW" tweet https://x.com/user/status/1234567890 --max 20 --yaml   # tweet + replies
bash "$TW" article 1234567890 --markdown
bash "$TW" user <handle> --yaml
bash "$TW" user-posts <handle> --max 20 --yaml
bash "$TW" followers <handle> --max 50 --yaml
bash "$TW" feed -t following --max 30 --yaml                  # for-you | following
bash "$TW" bookmarks --max 30 --yaml
bash "$TW" list <list-id> --yaml
```

Handles go without `@`.

## Write (only on an explicit request)

```bash
bash "$TW" post "$(printf 'line one\n\nline two')"
bash "$TW" post "Gallery" -i a.png -i b.jpg
bash "$TW" reply <id> "text" ; bash "$TW" quote <id> "text"
bash "$TW" like <id> ; bash "$TW" retweet <id> ; bash "$TW" bookmark <id>
bash "$TW" follow <handle> ; bash "$TW" delete <id>
```

## Reporting

Cite each tweet as `https://x.com/<screenName>/status/<id>`. Output is `ok / data / error` YAML or JSON:

```bash
bash "$TW" search "Nora app" -t latest --max 20 --json > "$TMPDIR/x.json"
jq -r '.data[] | "\(.id)\t\(.author.screenName)\t\(.text[0:80])"' "$TMPDIR/x.json"
```

No DMs; `likes` only for the signed-in account; X's rate limits apply, so no large crawls.
