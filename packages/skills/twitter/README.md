# Twitter / X

Lets Nora's agent read and work with Twitter / X.

## What it can do

- **Read a shared post** from any x.com or twitter.com link — text, author, images and video — with no login, through the public fxtwitter API.
- **Search and browse** with your own account: keyword and advanced search, a post with its replies, a user's posts and profile, your timeline, bookmarks, lists and Articles.
- **Act for you** — like, retweet, bookmark, follow, post, reply, quote, delete — only when you ask for that exact action.

## Try asking

- "What does this post say? https://x.com/…"
- "Find the most-liked posts about Swift 6 from this week."
- "Summarize the replies under this tweet."

## Sign in

Reading a shared link needs nothing. Everything else uses the x.com login in your browser (Arc, Chrome, Edge, Firefox or Brave); the first time, macOS may ask to let it read the browser's cookies. Cookies never go into the conversation.

## Requirements

[`twitter-cli`](https://github.com/jackwener/twitter-cli) by jackwener, run through [`uv`](https://docs.astral.sh/uv/) when it isn't installed. If x.com is blocked where you are, the agent uses your system proxy.
