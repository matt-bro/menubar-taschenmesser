# Menubar Taschenmesser

Taschenmesser (German for pocketknife) is one menu bar app for macOS with four tools:

| Tool | What it does |
|---|---|
| Scrolling | Direction, sideways direction and wheel step, set separately for each mouse and trackpad |
| Clipboard | Searchable history with pinning, for text, images and files |
| Windows | Shortcuts, and snapping by dragging to a screen edge |
| Keep Awake | Keeps the Mac awake until you turn it off, for a set time, or until the battery runs low |

![Scrolling settings and clipboard history, half in light mode and half in dark mode](docs/screenshot.png)

## Inspiration

I used four separate apps for this before, and they inspired this one:
[Scroll Reverser](https://pilotmoon.com/scrollreverser/), [Maccy](https://maccy.app),
[Rectangle](https://rectangleapp.com) and [KeepingYouAwake](https://keepingyouawake.app). They are great, and each
does more in its field than Taschenmesser. If you need only one of these tools, use the original.

Taschenmesser is a separate implementation and contains none of their code. Its default shortcuts match those of
Rectangle and Maccy on purpose, to make switching easy. It is not affiliated with any of them.

## Install

Needs macOS 27 and Xcode 27.

1. Run `./make-signing-cert.sh` once, so that macOS keeps the app's permission after a rebuild.
2. Run `./build.sh --install`. If macOS asks for your password, choose "Always Allow".
3. Turn off the tools you do not want in Settings › General.
4. For Scrolling and Windows, click "Allow…" there. In System Settings, click +, choose Taschenmesser and then
   "Override System Protections".

Quit other apps that do the same job, or they will get in each other's way.

## Use

Click the pocketknife in the menu bar for the menu, or right-click it to turn Keep Awake on or off.

| Shortcut | Action |
|---|---|
| ⇧⌘C | Clipboard history |
| ⌃⌥ ← → ↑ ↓ | Window halves |
| ⌃⌥ U I J K | Window corners |
| ⌃⌥ ↩ | Maximize |

You can see and change all shortcuts in Settings.

## Permissions

The permission is called System & App Protection Override. It is a powerful one: an app that has it can control
your Mac and read what you type.

| Tool | Permission | Why |
|---|---|---|
| Scrolling | Needed | Changes scroll events before they reach other apps |
| Windows | Needed | Moves and resizes the windows of other apps |
| Clipboard | Optional | Presses ⌘V for you. Without it, you paste yourself |
| Keep Awake | None | |

Taschenmesser has no networking code and does not record what you type. The clipboard history is stored
unencrypted on your Mac. Copied passwords are skipped only if the password manager marks them as
confidential, so exclude any that does not in Settings.

## Activity

Settings › Activity lists what the app did: windows it moved, copies it saved or skipped, when it pressed ⌘V for you,
how much scrolling it adjusted and when it kept your Mac awake. It never contains what you copied or typed. The list
is gone when you quit, unless you choose to keep the last 7 days on your Mac.

The app writes this list itself, so it is no proof that nothing else happens. For that, read the code and build the app
yourself.

## Good to know

This is a personal project without support or automatic updates. To tell mice and trackpads apart, it uses functions
that Apple does not document, so a macOS update may break that.

[MIT License](LICENSE)
