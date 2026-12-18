# Security design

What the app does to keep your messages safe:

| Protection | How |
| --- | --- |
| Only Google Messages loads in the window | Top-level pages are limited to `messages.google.com` (and `accounts.google.com` for Google-account pairing). Embedded frames must be Google-owned. Everything else is blocked. |
| Links open in your browser | Clicked links to other sites open in your default browser, never inside the app. Page-initiated redirects to other sites are blocked, not opened. |
| HTTPS only | Any non-HTTPS page is refused inside the app. |
| App Sandbox | The app runs in Apple's App Sandbox with only network access and read access to files you pick yourself. It can't see your other files, contacts, camera, mic or location. |
| Hardened runtime | Signed with the hardened runtime, which blocks code injection and unsigned libraries. |
| Camera and mic denied | Any page request for camera or microphone is refused. |
| No downloads | Pages can't save files to disk. |
| Notification bridge is locked | Only the main `messages.google.com` page can trigger a notification, and text length is capped. |
| Unread filter is isolated | The unread filter's script runs in a separate script world that the web page can't see or call. It only hides list items; it reads no message text and sends nothing anywhere. |
| Hover preview is read-only | The hover preview runs in the same hidden script world. It reads only the conversation-list row under the pointer (the text Google already shows there), writes it into the popover as plain text (never as HTML, so a message can't inject code), never clicks anything, and sends nothing anywhere. It can be turned off under View > Preview on Hover. |
| Inline media stays in memory | View > Show Media Inline plays videos, GIFs, voice messages and photos inside the conversation. It presses Google's own download arrow for each media attachment and catches the file before it would be saved, then plays it from memory. Nothing is written to disk, and it only uses Google's own request for the file. This script has to run in the page's own script world (the file only exists there), so it touches only media attachments in the open conversation and builds the player without HTML text, so a file name can't inject code. Files over 40 MB wait for you to click Load. |
| Mark as unread does one thing | Cmd-U runs a script only when you press it, in the hidden script world. It opens Google's own conversation menu, clicks "Mark as unread", and returns to the conversation list. It reads no message text and sends nothing anywhere. |
| No developer tools | The web inspector is turned off. |
| No data of its own | The app stores nothing besides WebKit's normal cookies and site storage, inside the sandbox container. Your messages stay on your phone. |

## Signing

By default the build is ad-hoc signed, which is fine for your own Mac. To sign with an Apple Developer ID
(proves the app hasn't been tampered with, and avoids the first-launch warning), set `SIGN_IDENTITY` before building:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-app.sh
```

## If you lose your Mac

Unpair it from your phone: Google Messages > profile picture > **Device pairing**, then remove the lost computer.
