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

## About

Each tool can be turned off. The app is about 2,700 lines of Swift with no third-party
packages, and it contains no networking code.

## Install

Needs macOS 27 and Xcode 27. Apple's command line tools alone are not enough: they lack a
plugin that SwiftUI needs. `build.sh` finds Xcode in `/Applications` by itself.

1. Run `./make-signing-cert.sh` once. macOS ties permissions to an app's signature, so without this
   you would have to allow the app again after every rebuild.
2. Run `./build.sh --install`. The first time, macOS asks for your login password so that it may use
   the certificate. Choose "Always Allow".
3. Settings opens the first time. Turn off the tools you do not want. If Scrolling or Windows stays on,
   click "Allow…" and allow Taschenmesser under Accessibility.
4. Quit other apps that do the same and turn off their "open at login" settings. Two apps that both turn
   scrolling around cancel each other out, and two apps cannot own the same shortcut.
5. Turn on "Open at login" in Taschenmesser's settings.

## Use

Click the pocketknife in the menu bar for the menu. Right-click it to turn Keep Awake on or off; the
blade is out while it is on. If the menu bar is too crowded to show the icon, open the app again to get to Settings.

### Tools

Settings › General turns each tool on or off. A tool that is off is not loaded: it has no menu entries,
shortcuts or settings, and does nothing in the background. Its settings and the stored clipboard history
are kept.

| Tool | Accessibility permission |
|---|---|
| Scrolling | Needed |
| Windows | Needed |
| Clipboard | Only to paste for you (⌥↩). Without it, entries are copied and you press ⌘V yourself |
| Keep Awake | Not needed |

### Scrolling

Each mouse, trackpad and program shows up in Settings › Scrolling once it has scrolled, and is recognized when
it is connected again. At first, trackpads scroll naturally, mice scroll the traditional way, and scrolling that
other programs generate is left alone. For devices, the direction is the result you get, whatever "Natural
scrolling" in System Settings says. Sideways scrolling goes along with it unless you set it otherwise.

A single notch of a wheel scrolls three lines. "As macOS decides" brings back the acceleration of macOS.

### Shortcuts

The defaults match Rectangle's and Maccy's. Those in this table can be changed in Settings.

| Shortcut | Action |
|---|---|
| ⇧⌘C | Clipboard history |
| ⌃⌥ ← → ↑ ↓ | Halves. Press left, right, up or down again for two thirds, then one third |
| ⌃⌥ U I J K | Corners |
| ⌃⌥ D F G | Thirds |
| ⌃⌥ E R T | Two thirds |
| ⌃⌥ ↩ / ⌃⌥⇧ ↑ | Maximize / maximize height |
| ⌃⌥ C, =, - | Center, larger, smaller |
| ⌃⌥ ⌫ | Restore |
| ⌃⌥⌘ ← → | Move to the previous or next display |

In the clipboard history: type to search, ↩ copies, ⌥↩ pastes, adding ⇧ drops the formatting,
⌘1 to ⌘9 pick an entry, ⌥P pins, ⌥⌫ deletes. These keys follow Maccy's defaults too.

Dragging a window to an edge: left and right give halves, the top maximizes, corners give quarters,
and the bottom gives thirds, much like in Rectangle.

## Security

- **Accessibility permission.** It is a powerful one: an app that has it can control the Mac. With only
  Clipboard and Keep Awake on, you can do without it. Taschenmesser's event tap asks only for scroll events.
  Shortcuts are registered with macOS one by one, so the app does not see what else you type.
- **Clipboard history** is stored unencrypted in `~/Library/Application Support/Taschenmesser/Clipboard`,
  readable only by your user account. Other programs that run as you can read it. "Remember after
  quitting" turns this off and erases the files.
- **Passwords** are skipped if the password manager marks them as confidential. Not all do: KeeWeb and
  Bitwarden's Safari extension, for example, did not when this was checked in December 2026. Exclude such apps
  in Settings. For a browser extension that means excluding the browser.
- **No network.** To check: `nm -u build/Taschenmesser.app/Contents/MacOS/Taschenmesser | grep -iE 'urlsession|cfnetwork|_socket$|_connect$'`
  prints nothing.
- There is no automatic update. Fixes for new macOS versions are up to you.

## Code

`Sources/TaschenmesserCore` has the logic without any macOS dependency, covered by `swift test` (needs Xcode
on a Mac; also runs on Linux with Swift 6.4). `Sources/Taschenmesser` has one file per feature. `Tests/e2e` drives the real app on
a GitHub Actions Mac; once this is on the main branch, start it from the Actions tab after a change.
It cannot cover real trackpads and mice, several displays or battery power.

To tell devices apart, Scrolling reads the device's ID from scroll events with functions that Apple does not
document. If a macOS update removes them, devices show up as "Unidentified": wheels still scroll the
traditional way, and smooth scrolling is left alone.

## Support and license

This is a personal project without support. It is available under the [MIT License](LICENSE).
