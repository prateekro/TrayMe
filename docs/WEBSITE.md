# The TrayMe website

[trayme.openprai.com](https://trayme.openprai.com) is the `site` folder. It is plain HTML, CSS and one script, with nothing to build.

| File | What it is |
| --- | --- |
| `index.html` | The home page |
| `support.html`, `privacy.html` | The two pages the App Store links to. Keep their addresses |
| `404.html` | Shown for addresses that don't exist |
| `assets/styles.css`, `assets/site.js` | The look, and the working panels |
| `assets/shelf`, `assets/look` | Demo pictures, small and large |
| `_headers` | Security rules that Cloudflare sends with every page |

## Publish

Push to `main`. Cloudflare Pages publishes the `site` folder about a minute later. Pushing another branch gives a separate preview address, shown in the Cloudflare dashboard.

- Cloudflare Pages project: `trayme`, connected to `prateekro/TrayMe`, branch `main`, no build command, output folder `site`
- Address: a CNAME record in Squarespace, `trayme` to `trayme.pages.dev`

## See it on your Mac first

```
cd ~/Documents/projects/TrayMe && npx wrangler pages dev site
```

This behaves like the real site, with the short addresses and the security rules.

## The idea behind the design

- **The page is a Mac screen.** The header is the menu bar, and the product hangs from the top edge of its section, as it does in the app.
- **The panel works.** Search, notes and file previews run in the page. All four ways to open the app also open it here: scroll up at the top, drag a file onto the page, press ⌃⇧⌘U, or click the tray icon.
- **The colors come from the wallpaper** in the store pictures: navy, royal blue, teal and apricot.
- **One typeface,** Mona Sans, wide for headings. It is stored with the site under its open license (`assets/mona-sans-license.txt`).

## Rules to keep

- **Nothing from other sites:** no fonts, scripts, analytics or videos from elsewhere. `_headers` blocks them, and the privacy policy promises it.
- **No `style="…"` or scripts inside the HTML.** `_headers` blocks those too.
- **The demo must match the app.** The search rules in `site.js` follow `TrayMe/Core/ClipQuery.swift`. When the app changes, change both.
- **Only real facts.** No invented reviews, ratings or download numbers.
- If the site starts to save or send anything, change `privacy.html` first.

## When TrayMe is in the store

`index.html` has two comments that say "When TrayMe is in the store". At each one, replace the "Coming soon" text with a link to:

```
https://apps.apple.com/app/id6850869294
```

Use Apple's own "Download on the Mac App Store" badge from [Apple's marketing page](https://developer.apple.com/app-store/marketing/guidelines/), and save it in `assets`. If the price ever changes, search the file for "free" and "price": it is in the description, the hero, the last section and the data for search engines.

## The picture for shared links

`assets/share.png` (1200 × 630) shows when someone posts the link. It is a picture of the top of the home page, so take a new one after a big change there.
