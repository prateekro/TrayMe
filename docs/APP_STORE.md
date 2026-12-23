# TrayMe in the App Store

The texts and answers for App Store Connect. This file is the original: change it here first, then paste.

## Texts

**Name** (30 characters at most)

> TrayMe

**Subtitle** (30 characters at most)

> Clipboard, files and notes

**Promotional text** (170 characters at most; can change without a new version)

> Your clipboard history, a shelf for files and quick notes, in one panel at the top of your screen. Free, with no account and nothing sent from your Mac.

**Keywords** (100 characters at most; this is exactly 100)

> clipboard,history,paste,copy,shelf,drag,drop,notes,markdown,snippet,menu bar,screenshot,productivity

**Description** (4,000 characters at most)

```
TrayMe keeps what you copy, the files you need today and your quick notes in one panel at the top of your screen. Open it with a shortcut, from the menu bar, or by scrolling up at the top edge. It goes away when you click elsewhere.

CLIPBOARD
• Find anything you copied: text, links, code, images and files.
• Search as you type, even for words inside images.
• Search the way you think: "links", "images yesterday" or "from Safari".
• Keep favorites one click away.
• Paste text in another form: plain, sorted, upper or lower case, or as formatted JSON.
• Edit a copied image: draw, label, redact, crop, rotate and resize.

FILES
• Drag files to the top of the screen and pick them up again later, in any app.
• Hold up to 500 files, or 1,000 if you change it in Settings.
• Preview files with Quick Look.

NOTES
• Write at once. Notes save as you type.
• Pin, sort and search them, and export them as Markdown.

PRIVATE
• No account, no ads, no tracking. TrayMe has no network access at all.
• Copies that password managers mark as private are skipped.
• Clips that look like passwords or card numbers are hidden, kept off the disk and deleted after 10 minutes.
• You choose which apps TrayMe should skip, and you can pause it at any time.

FREE
TrayMe is free. There is nothing to buy in the app.

macOS can ask whether TrayMe may read what you copy in other apps. The clipboard history needs this permission.
```

## Version 1.2

Not submitted yet. Use these when 1.2 goes to the store.

**What's New**

```
• Drag a clip straight into any app.
• Drop almost anything on TrayMe: photos, pictures from web pages, mail attachments and selected text.
• Select several files, then drag, copy, share or remove them together.
• Share clips, files and notes with AirDrop, Messages, Mail and more.
• Right-click text or files in other apps and choose Services > Add to TrayMe.
• TrayMe can open when you log in. It asks you once.
• Fixed: a file dropped on an open note now goes to the shelf.
```

**Lines to change in the description**

- CLIPBOARD, after "Search the way you think": `• Drag a clip straight into another app.`
- FILES, instead of the first line: `• Drag files, photos, mail attachments or pictures from web pages to the top of the screen and pick them up again later, in any app.`
- FILES, after "Hold up to 500 files": `• Select several files and drag or share them together.`
- NOTES, after "Write at once": `• Drop selected text to make a note.`

## Fields

| Field | Value |
| --- | --- |
| Category | Productivity |
| Price | Free |
| Privacy policy | https://trayme.openprai.com/privacy |
| Support | https://trayme.openprai.com/support |
| Marketing | https://trayme.openprai.com |
| Copyright | 2026 Prateek Rokadiya |
| Sign-in needed for review | No |
| Encryption | Answered in the project: nothing beyond what macOS provides |

## Notes for App Review

```
TrayMe lives in the menu bar and has no Dock icon. The panel opens by itself on first start. To open it again, click the tray icon in the menu bar or press Control-Shift-Command-U. Right-click the icon for Settings and Quit.

To test the clipboard history: copy some text in any app, then open the panel. If macOS asks for permission to read the clipboard, allow it, then set TrayMe to Allow in System Settings > Privacy & Security > Paste from Other Apps. TrayMe reads the clipboard only to show the person their own history. It has no network access, and everything stays on the Mac.

No account is needed. Opening at login is off until the person turns it on in Settings.
```

## Screenshots

Five pictures, 2880 × 1800, in this order. They are in `local-docs/store-pictures` on Prateek's Mac, because that folder is not on GitHub.

1. `trayme-store-1-panel`: Your clipboard, files and notes, at the top of your screen
2. `trayme-store-2-search`: Find a picture by the words inside it
3. `trayme-store-3-editor`: Mark it up before you send it
4. `trayme-store-4-files`: A shelf for the files you need today
5. `trayme-store-5-private`: Everything stays on your Mac

The app windows are real captures with made-up data. To take them again, see `local-docs/store-pictures/demo/README.md`. Never use your own clips: they can hold private things.

Apple accepts one to ten pictures, in 1280 × 800, 1440 × 900, 2560 × 1600 or 2880 × 1800, without transparency.

## Answers given to Apple

Saved in App Store Connect on December 22, 2026. Check them again when the app changes, above all if it ever goes online.

| Question | Answer |
| --- | --- |
| App privacy | Data Not Collected |
| Age rating | None or No to every question, which gives 4+ |
| Content rights | No third-party content |
| Price | $0.00 everywhere, with the United States as the base |
| Countries | 174. Mainland China is off, because it asks for a security assessment and an AI declaration |
| New countries | Added by themselves |
| After approval | The version comes out by itself |
| Contact for App Review | Filled in, and kept only in App Store Connect |

## Before the first submission

Version 1.1 (2) was submitted for review on December 22, 2026.

- [x] Name, subtitle, category, texts, addresses, copyright and review notes
- [x] The five screenshots, in order
- [x] Build 1.1 (2) chosen for version 1.1. The store icon comes from the build
- [x] Contact details, app privacy, age rating, content rights, price and countries

Still open:

- [ ] EU trader status. Without it, Apple keeps the app out of the store in the EU. The account holder or an admin declares it, under [Business](https://appstoreconnect.apple.com/business) in App Store Connect
- [ ] Send a test mail to contact@openprai.com, the address on the support page
