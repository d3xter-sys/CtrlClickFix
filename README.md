# CtrlClickFix

> Ctrl+click, but not right.

A tiny Mac menu bar app that stops **Control + left click** from turning into a right click.
Made for games like Minecraft where Ctrl is sprint and left click is attack.

- Real right clicks (mouse button or two-finger tap) keep working.
- The Control key itself is untouched, so sprint still works.
- Fix everywhere, or only in apps you choose (menu bar icon -> "Only in chosen apps").
- Free, open source, under 300 lines of Swift, no dependencies.

## Build (needs macOS 13+)

```
xcode-select --install     # once, if you do not have Swift yet
./build.sh                 # builds dist/CtrlClickFix.app
./build.sh dmg             # also builds dist/CtrlClickFix.dmg
```

## Use

1. Drag `CtrlClickFix.app` into `/Applications` and open it.
2. macOS asks for **Accessibility** permission: System Settings -> Privacy & Security -> Accessibility -> tick CtrlClickFix.
   The app starts working by itself a moment after you tick it.
3. Click the menu bar icon to turn it on or off, choose apps, or set "Open at login".

### Only in chosen apps

Open your game, click the CtrlClickFix icon, pick "Only in chosen apps", then "Add current app".
Minecraft Java usually shows up as `java` or a Java bundle id. Whatever the menu shows is what it saves.

## Troubleshooting

- **Nothing happens:** untick and tick CtrlClickFix again in Accessibility. If it still fails, also add it under
  Privacy & Security -> Input Monitoring, then quit and reopen CtrlClickFix.
- **After rebuilding it stops working:** each build has a new signature, so macOS forgets the permission.
  Remove CtrlClickFix from the Accessibility list with the minus button, open it again and re-tick it.
- **"Unidentified developer" on another Mac:** the app is not signed with a paid Apple account.
  Right-click the app, choose Open, then Open. Apps you build yourself do not show this.

## How it works

A `CGEventTap` sees each left mouse event before apps do and removes the Control flag from it
(`Sources/main.swift`). That is all.

## Credits

The same idea exists in [DisableCtrlClick](https://github.com/achendev/DisableCtrlClick) by achendev, which does this for every app.
CtrlClickFix adds an "Only in chosen apps" mode and a ready-to-install DMG.

MIT licensed.
