# Distributing Softly for Mac

Release tags run tests and create a **draft** with the Windows and Linux archives. The hosted Mac runner checks the build only. Keep the signing key and Apple notarization credentials on the signing Mac.

1. On the signing Mac, check out the exact release revision in a clean directory. Use the same version as the other platforms.
2. Use a valid Developer ID Application certificate and a Keychain profile created with Apple's `xcrun notarytool store-credentials`. Never commit signing secrets or put them in shell history.
3. Run the following from the repository root, substituting the existing Keychain profile name.

```sh
swift test
SIGN_IDENTITY=- scripts/build-app.sh
NOTARY_PROFILE=Softly scripts/notarize-mac.sh
```

The distribution script replaces the development signatures from the inside out, enables hardened runtime and timestamps, and submits the app and disk image to Apple. It staples the ticket to the app before creating the final ZIP. It checks the ZIP after extraction and assesses the disk image. If multiple identities are available, select the intended Developer ID Application certificate with `SIGN_IDENTITY` for the notarization command.

4. After both submissions are accepted, verify the version, signature and ticket of the app from the mounted DMG on a Mac. Check a fresh browser download and dictation on a test account when available.
5. Attach only `build/distribution/Softly-mac.dmg` and `build/distribution/Softly-mac.zip` to the matching draft. Check that all four files are present, compare their SHA-256 digests and publish the reviewed release notes. Never substitute a local development app. If the notary service times out, check the original submission before trying again.

[Apple notarization requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) · [Custom notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)
