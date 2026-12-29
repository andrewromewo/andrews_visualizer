# Building the Mac installer

Use an Apple silicon Mac, full Xcode selected as the developer directory, and Python 3.9+ with venv and pip. Run commands from the repository root. Garden rendering uses Swift Float16, so the current binary targets arm64. The app requires macOS 14.4 or later.

## Local preview

```bash
./build.sh --run
./release.sh --preview
bash Tests/installer.sh build/preview/Andrews-Visualizer-1.3-arm64-preview.dmg
```

The first command is the usual development build. Packaging works independently and leaves that copy alone. On first use the script downloads three hash-pinned Python wheels into a private environment in build/. They generate the Finder layout without scripting Finder. The installed app has no Python dependency.

The preview uses an ad hoc signature with Hardened Runtime and the Apple Events entitlement for player automation. Keep it local. Gatekeeper may block a downloaded preview. The installer check copies the app into a temporary folder, ejects the image, verifies the signature and entitlement, launches a simulated garden and checks the rendered output. It leaves /Applications untouched.

Open the DMG in Finder to inspect the layout in light and dark mode. For a manual test, drag the app onto Applications. Quit any existing copy first and keep a backup if you want to restore it.

## One-time signing setup

1. With an active Apple Developer Program membership, create a **Developer ID Application** certificate in Xcode for the distributing team. Keep its private key in Keychain. Run `security find-identity -v -p codesigning` and copy the full identity name inside the quotes.
2. Run `xcrun notarytool store-credentials "Visualizer-notary"` and follow the prompts using your Apple Account, team ID and an app-specific password. Enter secrets only at the prompt.
3. Set these values in the release shell, substituting the identity from step 1.

```bash
export DEVELOPER_ID_APPLICATION='Developer ID Application: Your Name (TEAMID)'
export NOTARY_PROFILE='Visualizer-notary'
```

See Apple's [Developer ID certificate guide](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) and [notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

## Release checklist

1. Review the version and build in Info.plist. Start from the exact commit you intend to tag in a clean checkout. Run `bash Tests/check.sh`.
2. Run `./release.sh`. This contacts Apple. It checks credentials, signs the app with a secure timestamp, submits a ZIP, staples the accepted ticket to the app, packages the app, then signs, submits and staples the DMG. It verifies both tickets and checks Gatekeeper on the image and a copied app. For a rejection, use `xcrun notarytool log SUBMISSION_ID --keychain-profile "$NOTARY_PROFILE"`. Only use output from a successful run.
3. Run `bash Tests/installer.sh build/release/Andrews-Visualizer-1.3-arm64.dmg`. Test a browser download on a separate Mac or fresh account. Check offline launch, the audio and automation prompts, live Music and Spotify playback, switching players and Garden Mode. Check that the copied app opens after ejecting the image.
4. When approved, create the v1.3 tag on that commit and draft a GitHub release using [the release notes](releases/1.3.md). Attach just the two files below. Test the download before publishing. The script never creates tags or uploads to GitHub.

```text
build/release/Andrews-Visualizer-1.3-arm64.dmg
build/release/Andrews-Visualizer-1.3-arm64.dmg.sha256
```
