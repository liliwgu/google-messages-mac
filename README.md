# Messages for Web (Mac)

A small native macOS app that wraps [Google Messages for web](https://messages.google.com/web) in its own window.

## Requirements

- macOS 13 or later
- Xcode Command Line Tools (`xcode-select --install`). Full Xcode is not needed.

## Install

1. Download `Messages-for-Web.zip` from the [known-good release](https://github.com/liliwgu/google-messages-mac/releases/tag/known-good),
   the newest version confirmed to work. (The [latest release](https://github.com/liliwgu/google-messages-mac/releases/latest) is newer but may not have been tried yet.)
2. Unzip it and drag **Messages for Web** into Applications.
3. Open it. The first time, macOS will say it can't verify the developer. Go to
   **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**. You only do this once.

The app is signed with its own certificate for personal use (see [SECURITY.md](SECURITY.md)), not an Apple
Developer ID, which is why macOS asks once. **Messages for Web > About** shows which version you have.

## Updates install themselves

You only install the app by hand once. After that it checks for a new version every hour,
downloads it in the background, and installs it when the app has been in the background for
10 minutes (it restarts quietly behind your other windows and stays paired), or when you quit it.
To get an update right away, choose **Messages for Web > Check for Updates…**.

An update is installed only if it carries the project's signature (see [SECURITY.md](SECURITY.md)),
so nobody else can push a version to your Mac.

### Build it yourself instead

```sh
./scripts/build-app.sh
cp -R "build/Messages for Web.app" /Applications/
```

## Setting up a new Mac, or if your Mac dies

Your messages and pinned conversations live on your phone, and the app's code and builds live in
this GitHub repo. The only thing kept on the Mac is your **To-Do list**, so back that up:

- **File > Export To-Dos** saves a password-protected copy. Keep it somewhere you'll still have if the
  Mac dies (iCloud Drive, a USB stick, your password manager's file storage), and export again now and then.
- Migration Assistant and Time Machine also carry the list across, since it lives in the app's folder in your Library.

1. On the new Mac, install the app from the **known-good** release (steps above).
2. Open it and scan the QR code with your phone to pair.
3. **File > Import To-Dos**, pick your backup and type its password.
4. On your phone, go to Google Messages > profile picture > **Device pairing** and remove the old computer.

Every change pushed to `main` is built automatically on GitHub and published as a new release,
so a ready-to-install copy is always there, and installed copies pick it up on their own.

### Marking a version as known good

Once a new version has been used for a while and works, mark it so it becomes the one to install on a
new Mac: on GitHub go to **Actions > Mark known good > Run workflow**, type the version (shown in
**Messages for Web > About**, like `0.1.30` → `v0.1.30`), and run it. Or ask Claude to do it.

## Pairing

Open the app, then on your phone go to Google Messages > profile picture > **Device pairing** > **QR code scanner**
and scan the code in the window. Pairing is remembered across restarts.

## Roadmap

- [x] Project setup, window that loads Google Messages
- [x] Native notifications, unread count on the Dock icon, links open in your browser
- [x] Security lockdown (see [SECURITY.md](SECURITY.md))
- [x] Keep running when the window is closed, shortcuts, launch at login, app icon

## Shortcuts

| Shortcut | Action |
| --- | --- |
| Cmd-N | New conversation |
| Cmd-U | Mark the open conversation as unread again |
| Cmd-P | Pin or unpin the open conversation (same pins as your phone) |
| Cmd-T | Add the message under the pointer to the To-Do list (or take it off) |
| Shift-Cmd-T | Show the To-Do list |
| Shift-Cmd-U | Show unread conversations only (also the **All / Unread** switch in the title bar) |
| Cmd-R | Reload |
| Shift-Cmd-R | Clear cache and reload (fixes wrong emoji or stale page files; keeps you signed in) |
| Cmd-= / Cmd-- / Cmd-0 | Zoom in / out / reset |
| Cmd-W | Close window (app keeps running, click the Dock icon to reopen) |
| Cmd-1 | Show the Messages window |
| Cmd-Q | Quit |

Turn on **Open at Login** from the app menu.

## Videos and media play in the conversation

Videos, GIFs, voice messages and photos that Google shows only as a file with a download arrow now play
right under that file in the chat. Files over 40 MB show a **Load** button instead of loading by themselves.
Nothing is saved to your Mac. Turn it off under **View > Show Media Inline**.

## Peek at a message without reading it

Rest the pointer on a conversation in the list for half a second and a popover shows the sender, time
and the latest message in full. The chat isn't opened, so it stays unread and no read receipt is sent.
Only the latest message is available this way, because Google loads older messages only when a chat is opened.
Turn it off under **View > Preview on Hover**.

If you did open a chat and want it back in your unread list, press **Cmd-U**, or pick
"Mark as unread" from Google's own menu. Either way the app then closes the chat, so it doesn't turn read again
while it's on screen. Marking unread doesn't take back a read receipt the other person may already have seen.

## Pin conversations

Right-click a conversation in the list and choose **Pin** or **Unpin**, like pressing and holding on
your phone. The chat isn't opened, so it stays unread. Or press **Cmd-P** (**File > Pin or Unpin
Conversation**) in an open chat. This uses Google's own Pin,
so it's the same list of pinned chats you see on your phone, and pinning or unpinning on either one
shows up on the other. Google Messages pins whole conversations, not single messages.

## Mark messages "to do"

In an open chat, any of these adds a message to the **To-Do list** (Shift-Cmd-T, or **Window > To-Do List**):

- Right-click the message and choose **Add to To-Do List**.
- Rest the pointer on the message and press **Cmd-T**.
- Rest the pointer on the message and click the **+ To do** button that appears beside it.

The message gets a yellow bar. Do the same again to take it off.

In the To-Do list, tick **Done** when you've dealt with it, double-click a row (or **Show in Chat**) to
jump to the message, and press Delete to remove one. Google Messages has no to-do marks of its own, so
these stay on this Mac and don't show on your phone. See "Setting up a new Mac" above for backing them up.
