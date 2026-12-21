# Security design

What the app does to keep your messages safe:

| Protection | How |
| --- | --- |
| Only Google Messages loads in the window | Top-level pages are limited to `messages.google.com` (and `accounts.google.com` for Google-account pairing). Embedded frames must be Google-owned. Everything else is blocked. |
| Links open in your browser | Clicked links to other sites open in your default browser, never inside the app. Page-initiated redirects to other sites are blocked, not opened. |
| HTTPS only | Any non-HTTPS page is refused inside the app. |
| App Sandbox | The app runs in Apple's App Sandbox with only network access and access to files you pick yourself in an Open or Save dialog (photo attachments and the to-do backup). It can't see your other files, contacts, camera, mic or location. |
| Hardened runtime | Signed with the hardened runtime, which blocks code injection and unsigned libraries. |
| Camera and mic denied | Any page request for camera or microphone is refused. |
| No downloads | Pages can't save files to disk. |
| Notification bridge is locked | Only the main `messages.google.com` page can trigger a notification, and text length is capped. |
| Unread filter is isolated | The unread filter's script runs in a separate script world that the web page can't see or call. It only hides list items; it reads no message text and sends nothing anywhere. |
| Hover preview is read-only | The hover preview runs in the same hidden script world. It reads only the conversation-list row under the pointer (the text Google already shows there), writes it into the popover as plain text (never as HTML, so a message can't inject code), never clicks anything, and sends nothing anywhere. It can be turned off under View > Preview on Hover. |
| Mark as unread and Pin do one thing | Cmd-U and Cmd-P run a script only when you press them, in the hidden script world. It opens Google's own conversation menu and clicks "Mark as unread", or "Pin"/"Unpin". It reads no message text and sends nothing anywhere. |
| Right-click only opens Google's menu | Right-clicking a conversation runs a script in the hidden script world that presses that row's own "more options" button, nothing else. It reads no message text and sends nothing anywhere. |
| To-do marks are fenced off | The "+ To do" button runs in the hidden script world, inside a closed shadow root. The bridge it talks to is registered only in that world, so Google's page can't call it, and it only accepts requests from the main `messages.google.com` page over HTTPS. A message's text is read only when you click its button, every field is length-capped, and nothing is sent anywhere. |
| To-do list stays private | The list is a file in the app's sandbox folder (`~/Library/Containers/…/Application Support/Messages for Web/todos.json`) that only your user account can read. It's protected by FileVault when your disk is encrypted. |
| To-do backup is encrypted | File > Export To-Dos encrypts the list with AES-256-GCM using a key made from your password (PBKDF2-SHA256, random salt, 600,000 rounds). The password is never stored. Without it the file can't be read, and a changed file is refused on import. |
| Inline media stays in memory | View > Show Media Inline plays videos, GIFs, voice messages and photos inside the conversation. It presses Google's own download arrow for each media attachment and catches the file before it would be saved, then plays it from memory. Nothing is written to disk, and it only uses Google's own request for the file. This script has to run in the page's own script world (the file only exists there), so it touches only media attachments in the open conversation and builds the player without HTML text, so a file name can't inject code. Files over 40 MB wait for you to click Load. |
| Updates must be signed | The app updates itself with [Sparkle](https://sparkle-project.org), pinned to one exact version and checked by checksum when it's built. It only installs a download whose EdDSA (Ed25519) signature matches the public key built into the app, and it checks that signature before unpacking anything. The private key exists only as the `SPARKLE_PRIVATE_KEY` secret in this repo's GitHub settings, where GitHub Actions uses it to sign each release. Updates come over HTTPS from this repo's GitHub releases. |
| Updater has one small opening in the sandbox | A sandboxed app can't replace itself in Applications, so the app may contact Sparkle's own installer service (two named services, nothing else) to swap in a verified update. Sparkle's separate download service is removed; the app downloads with its existing network access. |
| No developer tools | The web inspector is turned off. |
| Little data of its own | Besides WebKit's normal cookies and site storage, the app stores only your to-do list (above), all inside the sandbox container. Your messages stay on your phone. |

## Signing

GitHub signs every build with the app's own certificate, kept in the `SIGNING_CERT_P12` and
`SIGNING_CERT_PASSWORD` repository secrets and loaded only into a throwaway keychain during the build.
Because the signature is the same every time, macOS treats each update as the same app: notification
permission, Open at Login and the app's data carry over, and a build signed by anyone else is a different
app that can't read this one's data. Make the certificate once with `scripts/make-signing-cert.sh` and keep
the copy it saves, with its password, in your password manager. If it's lost, run the script again; the
only cost is that macOS asks for permissions once more after the next update. Without the secrets the
build falls back to ad-hoc signing, which changes with every build.

The certificate is self-made, not an Apple Developer ID, so macOS still asks you to click **Open Anyway**
the first time you open a downloaded copy. To sign with an Apple Developer ID instead (removes that
warning, needs a paid Apple developer account), set `SIGN_IDENTITY` before building:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-app.sh
```

## Update signing key

The `SPARKLE_PRIVATE_KEY` secret can't be read back out of GitHub, and no other copy is kept. If it's ever
lost or you think it leaked: make a new key pair, put the new public key in `SUPublicEDKey` in
`Resources/Info.plist`, save the new private key (base64 of the 32-byte Ed25519 seed) as the secret, and
install the next build by hand once. Builds signed with the old key are then refused.

## If you lose your Mac

Unpair it from your phone: Google Messages > profile picture > **Device pairing**, then remove the lost computer.
