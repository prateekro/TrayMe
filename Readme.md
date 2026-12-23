# TrayMe

Your clipboard history, a shelf for files and quick notes, in one panel under the Mac menu bar.

<img src="TrayMe/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="TrayMe icon">

## Open it

The panel shows itself the first time you start TrayMe. After that:

- Press **⌃⇧⌘U**. You can change the shortcut in Settings.
- Click the tray icon in the menu bar. Right-click it for Pause, Settings and Quit.
- Scroll up with the pointer at the top edge of any screen.
- Drag something to the top edge: files, pictures or selected text.

Click anywhere else, or press Esc, to close it.

## What it does

**Clipboard**
- Remembers text, links, code, images and files, and keeps formatting.
- Finds clips as you type, including text inside images.
- Understands words that describe a clip: “links”, “images”, “files”, “code”, “emails”, “today”, “yesterday”, “last week” and “from Safari”.
- Keeps favorites until you remove them, one click away above the list.
- Copies text in another form: upper or lower case, sorted lines, formatted JSON, decoded URLs and more. Right-click a clip and choose **Copy As**.
- Edits images: draw, label, redact, crop, rotate, resize, sharpen and adjust colors.
- Drag a clip straight into another app. The panel makes room, and closes after the drop.
- Exports the history as CSV, JSON or text, from Settings.

**Files**
- Holds links to files, or its own copies if you turn that on. Copies have a small badge.
- Made for hundreds of files: it holds up to 500, or 1,000 if you change that in Settings.
- Takes more than files: photos, pictures from web pages and mail attachments are kept as copies.
- Select several files with ⌘-click or ⇧-click, then drag, copy, share or remove them together.
- Previews with Quick Look.

**Notes**
- Saves as you type. Pin, sort, search, duplicate and export as Markdown.
- Shows a Markdown preview.
- Text that you drop on the panel becomes a new note, or goes into the open note if you drop it there.

**Everywhere**
- Share clips, files and notes with AirDrop, Messages, Mail and more.
- In other apps, right-click selected text or files and choose **Services > Add to TrayMe**.
- Can open when you log in. TrayMe asks once, and you can change it in Settings.

## Keyboard

| Key | What it does |
| --- | --- |
| ⌘1, ⌘2, ⌘3 | Go to clipboard, files or notes |
| ⌘F | Search |
| ↑ ↓ | Move through clips or files (also ← → in files) |
| Return | Copy the clip and close, or open the file |
| ⇧Return | Copy the clip as plain text and close |
| ⌘C | Copy without closing |
| ⌘E, ⌘D | Edit a clip, or make it a favorite |
| ⌘⌫ | Delete the clip, or remove the file |
| Space | Quick Look the selected file |
| ⌘V | Add copied files to the shelf |
| ⌘A, ⇧ and an arrow key | Select all files, or one more |
| ⌘N | New note |
| ⌘P | Pin or unpin the note |
| ⌘, | Settings |
| Esc | Go back one step, then close |

## Privacy

- Everything stays on your Mac. The app has no network access.
- Content that password managers mark as private is never recorded, and you can exclude any app.
- Clips that look like passwords, keys or card numbers are hidden, never written to disk and deleted after 10 minutes.
- Text in images is read on your Mac with Apple's Vision framework.
- macOS can ask before an app reads the clipboard. To record what you copy, allow TrayMe under **System Settings > Privacy & Security > Paste from Other Apps**.

Read the full [privacy policy](https://trayme.openprai.com/privacy).

## Build it

You need macOS 26 and Xcode 26. Open `TrayMe.xcodeproj` and press ⌘R. Press ⌘U to run the tests.

The **TrayMe Demo** scheme uses a separate data folder, so you can try things without touching your own clips and notes.

### Where things are

| Folder | Contents |
| --- | --- |
| `TrayMe/App` | Start-up, menu bar icon, windows |
| `TrayMe/Core` | Saving, text and secret detection, images, Markdown, hotkey |
| `TrayMe/Managers` | Clipboard, files and notes: the data and its rules |
| `TrayMe/UI` | The panel, its keyboard rules and its views |
| `TrayMe/Editor` | The image editor |
| `TrayMeTests` | Tests |
| `site` | [trayme.openprai.com](https://trayme.openprai.com). Cloudflare Pages publishes it when `main` changes |
| `scripts` | The upload to TestFlight |
| `docs` | How to release TrayMe and look after its website |

Three rules keep the app quick and safe:

1. Reading, writing, decoding and searching never happen on the main thread.
2. A saved file that can't be read is set aside, never overwritten.
3. The preview and the export of an edited image use the same drawing code.

## Release it

```
bash ~/Documents/projects/TrayMe/scripts/upload-testflight.sh
```

This builds the committed code and uploads it to TestFlight. It submits nothing for review. Raise the build number first.

- [docs/RELEASE.md](docs/RELEASE.md): every step from finished code to the App Store, and what to do when the upload stops
- [docs/APP_STORE.md](docs/APP_STORE.md): store texts, screenshots and what is still open
- [docs/WEBSITE.md](docs/WEBSITE.md): how the website is published and changed
