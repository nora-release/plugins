# GitHub

Brings GitHub into Nora: go through your notifications, follow pull requests, reviews and checks in a native panel, and let the agent work with your repositories.

## What it can do

- **An inbox for your notifications**: every issue and pull request that is still open, read or not, and whatever else is unread, by repository, with what it is about beside it. It stays until it is over or you mark it done. Filter, search, pin what you want to keep, mute a thread, or mark it done, from the keyboard too: <kbd>J</kbd> and <kbd>K</kbd> move, <kbd>E</kbd> marks as done, <kbd>S</kbd> pins, <kbd>M</kbd> mutes, <kbd>O</kbd> opens it on GitHub, <kbd>R</kbd> refreshes, <kbd>/</kbd> searches.
- **Less noise**: workflow runs, closed and merged threads, dependency updates, new commits and older releases are folded away. **Clean Up** shows what each rule finds and clears it from GitHub once you say so, or on its own from then on if you turn that on. What was cleared stays listed.
- **Details beside the list**: read the discussion, reviews and changed files of an issue or pull request, see commits and CI/CD checks, comment, and merge, without leaving the inbox.
- **At home in Nora**: the notifications are in a sidebar like that of your chats, which you can widen or fold away, and the panel wears the theme you picked in Nora, down to the highlighted code.
- **Give to Nora**: hand any issue or pull request to Nora with its discussion, in a new chat.
- **Agent tools**: the agent works on GitHub as the account you connected here. It can read issues, pull requests, diffs, checks, your notifications and anything else GitHub's API offers, and comment, open issues and pull requests, review, merge, and mark notifications as done. Nora asks before it changes anything, as with any tool that can make changes.

## Set up

1. Install the plugin and approve its extension in macOS when asked.
2. Open the **GitHub** panel and choose **Continue with GitHub**.
3. Enter the code Nora shows on GitHub and approve the request. It asks for your repositories, private ones too, and your notifications.

You can also connect with a personal access token. GitHub shows notifications only to a classic one with the `notifications` scope, and private repositories only with `repo`; a fine-grained token cannot read notifications.

Some organizations approve each app before it sees their private repositories. The inbox says which ones are out of sight and opens the page on GitHub where you can ask for access; until then their finished issues and pull requests are not folded away.

A notification cleared or marked as done leaves GitHub and cannot be brought back. The inbox looks for new ones while the panel is open.

## Permissions

| Permission | Why |
| --- | --- |
| Network: `api.github.com`, `github.com`, `avatars.githubusercontent.com` | Reads and updates your notifications, pull requests, issues and repositories |
| Network: `private-user-images.githubusercontent.com`, `user-images.githubusercontent.com`, `camo.githubusercontent.com` | Shows the pictures in issues, pull requests and comments, from where GitHub serves them |
| Credentials | Keeps your GitHub sign-in on this Mac |
| Open links | Opens a pull request or issue in your browser |
| Chat | Sends a pull request or issue to a Nora chat |
