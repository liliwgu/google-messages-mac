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

### Tests

`swift test` runs the unit tests (link rules, backup encryption, unread count). GitHub runs them,
plus a full build, on every pull request.

### Build it yourself instead

```sh
./scripts/build-app.sh
cp -R "build/Messages for Web.app" /Applications/
```

## Updates install themselves

You only install the app by hand once. After that it checks for a new version every 10 minutes
and downloads it in the background, then installs it by itself the next time you're away: no typing
or mouse for 3 minutes, the screen locked, or the app in the background for 3 minutes. The restart
takes a couple of seconds, you stay paired, and it never happens while a half-typed message is in the
reply box. If Touch ID is on, it asks again the next time you use the app.

When an update is waiting, a blue **Update** pill also shows at the top of the window if you'd
rather install it right now. The app menu shows when it last updated by itself.

An update is installed only if it carries the project's signature (see [SECURITY.md](SECURITY.md)),
so nobody else can push a version to your Mac.

## Setting up a new Mac, or if your Mac dies

Your messages and pinned conversations live on your phone, and the app's code and builds live in
this GitHub repo. The only thing kept on the Mac is your **To-Do list**, so back that up:

- **File > Turn On Automatic Backup** (recommended): pick a folder, ideally in iCloud Drive, and a password.
  The app then saves a password-protected copy there whenever the list changes, plus one dated copy a
  week (the last four are kept). Save the password in your password manager: it's also kept in this
  Mac's Keychain, but you won't have that if the Mac dies.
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
| Cmd-E | React with an emoji to the message under the pointer |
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
If a file can't be fetched (for example when your phone is offline) it says so and offers **Try again**.
Nothing is saved to your Mac. Turn it off under **View > Show Media Inline**.

## Peek at a message without reading it

Rest the pointer on a conversation in the list for half a second and a popover shows the sender, time
and the latest message in full. The chat isn't opened, so it stays unread and no read receipt is sent.
Only the latest message is available this way, because Google loads older messages only when a chat is opened.
Turn it off under **View > Preview on Hover**.

If you did open a chat and want it back in your unread list, press **Cmd-U**, or pick
"Mark as unread" from Google's own menu. Either way the app then closes the chat, so it doesn't turn read again
while it's on screen. Marking unread doesn't take back a read receipt the other person may already have seen.

## Menu bar icon

A speech-bubble icon in the menu bar shows how many conversations are unread, even after you close the
window (the app keeps running so notifications arrive). Click it to open Messages, start a new
conversation, see the To-Do list or quit. **View > Show in Menu Bar** turns it off.

## Moving between conversations

- **Cmd-]** next conversation, **Cmd-[** previous (the **Go** menu).
- **Cmd-1** to **Cmd-9** open the first nine conversations in the list. Pinned ones come first, so
  Cmd-1 is your first pin.
- With **Show Unread Only** on, these move through unread conversations only.
- **Window > Messages** (brings the window back) is now **Option-Cmd-0**.

## React with an emoji

Rest the pointer on a message and click Google's smiley button beside it. You can also right-click the
message and choose **React with Emoji**, or point at it and press **Cmd-E**. Pick an emoji and Google sends
it, so the other person sees it and it shows on your phone.

## Scam link check

Clicking a link in a message shows the real website before it opens in your browser. If the link
has common scam signs (a fake USPS, bank or toll site, look-alike letters, a shortened link and
so on), you get a red warning that says why, and **Don't Open** is the default. Nothing is sent
anywhere to check a link. For websites you trust you can tick **Always open … links without asking**;
**Messages for Web > Ask Before Opening Every Link Again** undoes that.

## Notifications

Clicking a notification opens that chat. By default a notification shows who wrote but not the
message itself, so it can't be read on your lock screen. To change that, use **Messages for Web >
Notification Previews**: Show Name and Message, Show Name Only, or Show No Details.

## Touch ID lock

The app asks for Touch ID (or your Mac password) once when it opens, and not again until you quit and
reopen it. To change that, use the **Messages for Web** menu (or the menu bar icon):

- **Require Touch ID** turns the lock on or off. Turning it off asks for Touch ID first.
- **Lock After** can also lock it when your Mac sleeps or locks, or after 1, 5 or 15 minutes or 1 hour unused.
- **Lock Now** (Cmd-L) locks it straight away.

New-message notifications still arrive while it's locked.

**Block Screenshots** (same menus) keeps the windows out of screenshots and screen sharing where macOS
allows it. It's on by default; turn it off when you want to take a screenshot of a chat.

## Pin conversations

Pin and unpin chats on your phone: press and hold the chat, then tap **Pin** or **Unpin**. Pinned chats
show at the top of the list here too and update within a few seconds. Google's help says pinning is done
on the phone, and Google Messages on the web doesn't offer Pin or Unpin, so the app can't do it from the Mac.
**Cmd-P** (**File > Pin or Unpin Conversation**) tries anyway, in case Google adds it, and otherwise says so.

## Mark messages "to do"

In an open chat, any of these adds a message to the **To-Do list** (the **To-Do** button at the top of the
window, Shift-Cmd-T, or **Window > To-Do List**):

- Right-click the message and choose **Add to To-Do List**.
- Rest the pointer on the message and press **Cmd-T**.
- Rest the pointer on the message and click the **+ To do** button that appears on its top edge.

The message gets a yellow bar. Do the same again to take it off.

In the To-Do list, tick **Done** when you've dealt with it, double-click a row (or **Show in Chat**) to
jump to the message, and press Delete to remove one. Google Messages has no to-do marks of its own, so
these stay on this Mac and don't show on your phone. See "Setting up a new Mac" above for backing them up.
