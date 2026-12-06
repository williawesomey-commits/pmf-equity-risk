# PMF Equity Risk for Mac

A Mac app that opens the live PMF Equity Risk dashboard
(https://claude.ai/artifact/DedtsJRrMie2LAjCo9oJBS) in its own window, with its own Dock icon.
The window shows only the dashboard, without Claude's top bar (title, Share, Sign in).

While it loads, the app shows its icon drawing the risk line. When you reload, the current
dashboard stays on screen with a thin progress line at the top, then fades into the new version,
and a note shows the time of the data. With Reduce Motion on (System Settings → Accessibility →
Display), the app and the dashboard skip these animations.

## How the data stays current

The app stores no data. It loads the published dashboard:

- every time it opens,
- whenever you switch back to it after 10 minutes or more,
- every 5 minutes while it sits open in the background, once the last load is 10 minutes old,
- whenever you press ⌘R (View → Reload Latest Data).

Before each load it empties its web caches (sign-ins and settings stay), so it never shows a
stored copy. When the dashboard is republished with new numbers, every copy shows them the next
time it loads. Nobody has to download the app again. Claude's servers may keep serving the
previous version for up to about 5 minutes after a republish. The window's subtitle shows when
it last refreshed.

No Claude account is needed to view it.

## Installing (send this to teammates)

Open Terminal (⌘Space, type "Terminal") and paste:

```bash
curl -fsSL https://raw.githubusercontent.com/williawesomey-commits/pmf-equity-risk/main/install.sh | bash
```

It downloads the latest release, puts **PMF Equity Risk** in Applications and opens it. Installing
this way skips the "can't verify the developer" warning. Run the same line again to update the app
itself. You don't need to for new data, which loads on its own.

### Or install by hand

1. Download `PMF-Equity-Risk-Mac.zip` from the [latest release](https://github.com/williawesomey-commits/pmf-equity-risk/releases/latest) and double-click it to unzip.
2. Drag **PMF Equity Risk** into your Applications folder.
3. Double-click it. The first time, macOS says it can't verify the developer, because the app
   isn't registered with Apple. Click **Done**, then:
   - **macOS 15 or later:** open System Settings → Privacy & Security, scroll down to the
     message about PMF Equity Risk, click **Open Anyway** and confirm.
   - **macOS 13 or 14:** right-click the app, choose **Open**, then **Open** again.

   This is a one-time step. After it, the app opens normally.

It runs on Apple silicon and Intel Macs with macOS 13 (Ventura) or later.

## Shortcuts

| Keys | Action |
|---|---|
| ⌘R | Reload latest data |
| ⇧⌘O | Open the dashboard in your browser |
| ⌘= / ⌘- / ⌘0 | Zoom in / out / actual size (remembered between launches) |
| ⌃⌘F | Full screen |

Links to other sites open in your default browser.

## Building

```bash
./build.sh            # builds build/PMF Equity Risk.app and dist/PMF-Equity-Risk-Mac.zip
./build.sh --install  # also copies it to /Applications
```

Needs the Xcode command-line tools. The source is `Sources/main.swift`, plus the animations in
`Sources/Motion.swift`. The icon comes from
`Tools/make_icon.swift`; delete `Resources/AppIcon.icns` to regenerate it.

To point the app at a different artifact, change `artifactURL` in `Sources/main.swift` and rebuild.
Only do this if the link changes. Republishing the same artifact needs no rebuild.
