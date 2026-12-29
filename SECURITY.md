# Security design

What the app does to keep your messages safe:

| Protection | How |
| --- | --- |
| Touch ID lock | The app asks for Touch ID when it opens. By default that's the only time; under **Messages for Web > Lock After** it can also lock when your Mac sleeps or locks its screen, or after 1 to 60 minutes unused. **Require Touch ID** (also in the menu bar icon's menu) turns it on or off. Unlocking takes Touch ID or your Mac password. While locked, the conversations are hidden (not just covered), the To-Do list is closed, and menu actions that show or change messages are off. Turning the lock off also asks for Touch ID. Notifications still arrive while it's locked. |
| Hidden from screenshots and screen sharing | Both windows ask macOS to leave them out of screenshots, recordings and screen sharing. On by default; **Messages for Web > Block Screenshots** (also in the menu bar icon's menu) turns it off and on. On macOS 15.4 and later Apple no longer guarantees this for every capture tool, so treat it as an extra layer, not a promise; use **Lock Now** (Cmd-L) before sharing your screen. |
| Only Google Messages loads in the window | Top-level pages are limited to `messages.google.com` (and `accounts.google.com` for Google-account pairing). Embedded frames must be Google-owned. Everything else is blocked. |
| Scam link check | Before a link from a message opens, the app shows the real website and checks the address for common scam signs: look-alike letters, a company's name on a site that isn't theirs (USPS, banks, PayPal, Apple, toll agencies and more), shortened links, bare number addresses, "@" tricks, cheap web endings scams favour, and toll or delivery bait words. A link with scam signs gets a red warning with **Don't Open** as the default. The check runs on this Mac from the address alone; links are never sent anywhere to be checked. You can let a website's links open without asking, but only links with no scam signs; **Ask Before Opening Every Link Again** undoes that. Safari's own scam-site warning is also on for anything that loads inside the window. |
| Links open in your browser | Clicked links to other sites open in your default browser, never inside the app. Page-initiated redirects to other sites are blocked, not opened. |
| HTTPS only | Any non-HTTPS page is refused inside the app. |
| App Sandbox | The app runs in Apple's App Sandbox with only network access and access to files you pick yourself in an Open or Save dialog (photo attachments and the to-do backup). It can't see your other files, contacts, camera, mic or location. |
| Hardened runtime | Signed with the hardened runtime, which blocks code injection and unsigned libraries. |
| Camera and mic denied | Any page request for camera or microphone is refused. |
| No downloads | Pages can't save files to disk. |
| Notification bridge is locked | Only the main `messages.google.com` page can trigger a notification, and text length is capped. |
| Message text kept off notifications | By default a notification shows only who wrote ("New message"), not what they wrote, so it can't be read on the lock screen or over your shoulder. **Messages for Web > Notification Previews** can show the message too, or hide the name as well. |
| Unread filter is isolated | The unread filter's script runs in a separate script world that the web page can't see or call. It only hides list items; it reads no message text and sends nothing anywhere. |
| Hover preview is read-only | The hover preview runs in the same hidden script world. It reads only the conversation-list row under the pointer (the text Google already shows there), writes it into the popover as plain text (never as HTML, so a message can't inject code), never clicks anything, and sends nothing anywhere. It can be turned off under View > Preview on Hover. |
| Mark as unread and Pin do one thing | Cmd-U and Cmd-P run a script only when you press them, in the hidden script world. It opens Google's own conversation menu and clicks "Mark as unread", or "Pin"/"Unpin". It reads no message text and sends nothing anywhere. |
| Moving between chats clicks a row | Cmd-[, Cmd-] and Cmd-1 to 9 run a script in the hidden script world only when pressed. It clicks one row in the conversation list, as you would, and reads no message text. |
| Reactions are Google's own | React with Emoji (right-click a message, or Cmd-E) runs a script in the hidden script world only when you choose it. It presses the reaction button Google puts beside that message and stops; you pick the emoji, so the app never sends a reaction itself. It reads no message text and sends nothing anywhere. |
| Right-click only opens Google's menu | Right-clicking a conversation runs a script in the hidden script world that presses that row's own "more options" button, nothing else. It reads no message text and sends nothing anywhere. |
| To-do marks are fenced off | The "+ To do" button runs in the hidden script world, inside a closed shadow root. The bridge it talks to is registered only in that world, so Google's page can't call it, and it only accepts requests from the main `messages.google.com` page over HTTPS. A message's text is read only when you click its button, every field is length-capped, and nothing is sent anywhere. |
| To-do list stays private | The list is a file in the app's sandbox folder (`~/Library/Containers/…/Application Support/Messages for Web/todos.json`) that only your user account can read. It's protected by FileVault when your disk is encrypted. |
| To-do backup is encrypted | File > Export To-Dos encrypts the list with AES-256-GCM using a key made from your password (PBKDF2-SHA256, random salt, 600,000 rounds). The password is never stored. Without it the file can't be read, and a changed file is refused on import. |
| Inline media stays in memory | View > Show Media Inline plays videos, GIFs, voice messages and photos inside the conversation. When Google's page builds a media file with no file type, the script reads its first 12 bytes and labels it (for example video/mp4) so WebKit will play it in Google's own player. If Google still shows a download chip, the script presses Google's own download arrow, takes the file from the message Google sends to its hidden save frame (so nothing is saved), and plays it from memory. Nothing is written to disk, and it only uses Google's own request for the file. This script has to run in the page's own script world (the file only exists there), so it touches only media attachments in the open conversation and builds the player without HTML text, so a file name can't inject code. Files over 40 MB wait for you to click Load. |
| Automatic to-do backups are encrypted | **File > Turn On Automatic Backup** writes the same encrypted file as Export To-Dos to one folder you pick, after each change. The password is kept in this Mac's Keychain, readable only while you're logged in and never synced; the app can reach only that one folder (a sandbox bookmark). Old weekly copies it made are the only files it ever removes there. |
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

Because the certificate has no Apple Team ID, macOS would refuse to load the bundled updater
(Sparkle) into the app. So builds signed with it also carry `com.apple.security.cs.disable-library-validation`,
which turns off that one same-developer check. The frameworks the app loads all live inside its own signed
bundle, and the sandbox and the hardened runtime's other protections stay on. Ad-hoc and Developer ID builds
don't get this entitlement. A Developer ID would remove the need for it.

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
