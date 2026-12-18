# Messages for Web (Mac)

A small native macOS app that wraps [Google Messages for web](https://messages.google.com/web) in its own window.

## Requirements

- macOS 13 or later
- Xcode Command Line Tools (`xcode-select --install`). Full Xcode is not needed.

## Install

1. Download `Messages-for-Web.zip` from the latest [release](https://github.com/liliwgu/google-messages-mac/releases/latest).
2. Unzip it and drag **Messages for Web** into Applications.
3. Open it. The first time, macOS will say it can't verify the developer. Go to
   **System Settings > Privacy & Security**, scroll down, and click **Open Anyway**. You only do this once.

The app is ad-hoc signed for personal use (see [SECURITY.md](SECURITY.md) for Developer ID signing).

### Build it yourself instead

```sh
./scripts/build-app.sh
cp -R "build/Messages for Web.app" /Applications/
```

## Setting up a new Mac, or if your Mac dies

Nothing on your Mac needs backing up. Your messages live on your phone, and the app's code and
builds live in this GitHub repo.

1. On the new Mac, install the app from the latest release (steps above).
2. Open it and scan the QR code with your phone to pair.
3. On your phone, go to Google Messages > profile picture > **Device pairing** and remove the old computer.

Every change pushed to `main` is built automatically on GitHub and published as a new release,
so a ready-to-install copy is always there.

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

If you did open a chat and want it back in your unread list, press **Cmd-U**. This uses Google's own
"Mark as unread", so the other person may already have seen a read receipt from when you opened it.
