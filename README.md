# Messages for Web (Mac)

A small native macOS app that wraps [Google Messages for web](https://messages.google.com/web) in its own window.

## Requirements

- macOS 13 or later
- Xcode Command Line Tools (`xcode-select --install`). Full Xcode is not needed.

## Build and install

```sh
./scripts/build-app.sh
cp -R "build/Messages for Web.app" /Applications/
```

The app is ad-hoc signed for personal use. The first time you open it, macOS may block it:
right-click the app in Finder, choose **Open**, then confirm.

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
| Cmd-R | Reload |
| Cmd-= / Cmd-- / Cmd-0 | Zoom in / out / reset |
| Cmd-W | Close window (app keeps running, click the Dock icon to reopen) |
| Cmd-1 | Show the Messages window |
| Cmd-Q | Quit |

Turn on **Open at Login** from the app menu.
