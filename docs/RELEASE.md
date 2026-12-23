# Releasing TrayMe

From finished code to TestFlight and the Mac App Store.

| | |
| --- | --- |
| App Store Connect | [TrayMe, app 6850869294](https://appstoreconnect.apple.com/apps/6850869294/distribution) |
| App ID | `com.openprai.TrayMe` |
| Team | Prateek Rokadiya, `3W94TXH68M` |
| Store texts and screenshots | [APP_STORE.md](APP_STORE.md) |

## 1. Raise the numbers

In Xcode, choose the TrayMe project, the TrayMe target, then General > Identity.

- **Build** goes up for every upload. Apple refuses a build number it has already seen.
- **Version** goes up when people should see a new version, such as 1.1 to 1.2.

## 2. Test and commit

Choose the TrayMe scheme (not TrayMe Demo) and press ⌘U. Then commit and push. The upload stops if anything is not committed, so every build can be traced to a commit.

## 3. Upload to TestFlight

```
bash ~/Documents/projects/TrayMe/scripts/upload-testflight.sh
```

This builds the Release version, signs it for the App Store and uploads it. It takes a few minutes and **submits nothing for review**. The archive also appears in Xcode under Window > Organizer.

It prints what it does and keeps a copy in `build/upload.log`. It worked when the last line starts with `DONE`.

| If it stops with | Do this |
| --- | --- |
| Changes that are not committed | Commit or undo them, then run it again |
| A question about using a signing key | Allow it. macOS asks the first time |
| No accounts, or no signing certificate | Sign in under Xcode > Settings > Accounts |
| The build number has been used | Raise Build (step 1), commit, run it again |
| An agreement that is missing or has expired | The account holder accepts it at [developer.apple.com/account](https://developer.apple.com/account) |

## 4. Try it with TestFlight

1. A new build is ready a few minutes after the upload. Everyone in the test group **Internal** gets it without a review by Apple, because the group has automatic distribution on.
2. To add someone, open TestFlight in App Store Connect, then Internal, then the plus next to Testers. They must be listed under Users and Access first. They get an email and click View in TestFlight.
3. On the Mac, TestFlight installs TrayMe in Applications. Finder calls it a Beta Application, which tells it apart from a copy started by Xcode.

The test build uses the same clips, files, notes and settings as other copies of TrayMe on that Mac. Quit a copy that runs from Xcode first.

A TestFlight build stops working after 90 days. TestFlight is also the way to try TrayMe on a newer macOS than the one you build on.

## 5. Submit to the App Store

1. On the version page, choose the build and check the texts and screenshots.
2. Go through the list in [APP_STORE.md](APP_STORE.md#before-the-first-submission).
3. Choose whether the version comes out by itself after approval or when you press the button.
4. Press Add for Review, then Submit for Review. Apple says it can take up to 48 hours and sends an email.

If Apple rejects the version, the reason is under [App Review](https://appstoreconnect.apple.com/apps/6850869294/distribution/reviewsubmissions). Answer there, or fix it, upload a new build and submit again.

## 6. After it is out

- Put the App Store link on the website: see [WEBSITE.md](WEBSITE.md#when-trayme-is-in-the-store).
- Mark the commit of the build that came out: `git tag v1.1 0baf412 && git push origin v1.1`

## Uploads so far

| Date | Version | Build | Commit | App Store |
| --- | --- | --- | --- | --- |
| December 22, 2026 | 1.1 | 2 | `0baf412` | Submitted December 22, 2026 |
