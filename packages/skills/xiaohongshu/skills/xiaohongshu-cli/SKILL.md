---
name: xiaohongshu-cli
description: |
  小红书 / Xiaohongshu / Rednote with the person's account: login and status, search notes, users and topics, read notes and comments, feed and hot lists, my notes, favorites and notifications; and, only when explicitly asked, like, favorite, comment, reply, follow, post image notes, or delete their own notes.
  Use for ANY 小红书 task or xiaohongshu.com link.
metadata:
  displayName: 小红书
  icon: book.closed
  color: red
  placeholder: 想在小红书上搜什么、看什么
---

# 小红书 Xiaohongshu

Uses the open-source [`xiaohongshu-cli`](https://github.com/jackwener/xiaohongshu-cli) by jackwener. Run every command through `scripts/xhs` in this skill's folder (the folder of the SKILL.md path you were given) — it finds an installed `xhs`, else runs it with `uvx`:

```bash
XHS="<this skill's folder>/scripts/xhs"
bash "$XHS" status --yaml
```

For heavy use: `uv tool install xiaohongshu-cli`.

## Rules

- One request at a time, never in parallel: the client adds pauses and captcha cool-downs to protect the account.
- Prefer `--json` / `--yaml` when you will parse the result.
- Prefer the full note URL over a bare id; it carries the `xsec_token` that `read` and `comments` need.
- Cookies are secrets: never ask the person to paste them into the chat.
- Likes, comments, follows, posts and deletes act on the person's real account. Do one only when they asked for exactly that, and show the text before posting or commenting.

## Sign-in

Check before any write and before longer reads:

```bash
bash "$XHS" status --yaml
bash "$XHS" login                       # from browser cookies
bash "$XHS" login --cookie-source arc   # a specific browser
bash "$XHS" login --qrcode              # scan with the 小红书 app
bash "$XHS" whoami --yaml
```

Errors: `not_authenticated` → `login` again; `verification_required` → ask them to finish the captcha in a browser, then retry; `ip_blocked` → suggest another network, hotspot or VPN.

## Read and discover

```bash
bash "$XHS" search "露营" --sort popular --type video --json
bash "$XHS" read "<note_url_or_id>" --json
bash "$XHS" comments "<note_url_or_id>" --all --json
bash "$XHS" sub-comments <note_id> <comment_id> --json
bash "$XHS" user <user_id> --json ; bash "$XHS" user-posts <user_id> --json
bash "$XHS" topics "旅行" --json ; bash "$XHS" search-user "摄影" --json
bash "$XHS" feed --json
bash "$XHS" hot -c food --json   # fashion food cosmetics movie career love home gaming travel fitness
```

## Interact (only on an explicit request)

```bash
bash "$XHS" like <note> [--undo] ; bash "$XHS" favorite <note> ; bash "$XHS" unfavorite <note>
bash "$XHS" comment <note> -c "好看"
bash "$XHS" reply <note> --comment-id <comment_id> -c "谢谢"
bash "$XHS" delete-comment <note_id> <comment_id>
bash "$XHS" follow <user_id> ; bash "$XHS" unfollow <user_id>
```

## My account

```bash
bash "$XHS" my-notes --json ; bash "$XHS" favorites --json
bash "$XHS" unread --json
bash "$XHS" notifications --type mentions|likes|connections --json
BODY=$(printf '第一段\n\n第二段')       # real newlines; '\n' in single quotes stays literal
bash "$XHS" post --title "标题" --body "$BODY" --images /path/a.jpg /path/b.jpg
bash "$XHS" delete <note_id> -y
```

Output is an `ok / data / error` envelope. No DMs, live streams, follower lists or media downloads; posting is for image notes.
