# Build and release

Build with a macOS 14+ SDK, Swift 6, Rust/Cargo and Python 3. `ARCHS="arm64 x86_64" ./build.sh` uses both Rust targets `aarch64-apple-darwin` and `x86_64-apple-darwin`. For a local build without an identity the app and Helper are ad-hoc signed. The DMG packages the app and the Applications link. The optional Finder layout uses `DMG_FINDER_LAYOUT=1` and macOS Finder automation permissions. The optional background shows Chinese installation instructions by default. Set DMG_LANGUAGE=en to produce an English background.

## Maintainer release

1. Generate a dedicated Ed25519 updater key. Run `swift scripts/sign-update.swift --generate /secure/path/reflex-update.key`. The tool prints the public key for embedding and writes the private key with owner-only permissions. Store the private key and notarization credentials outside the repository.
2. Sign the app with the Reflex maintainer's Developer ID Application identity. Provide its own HTTPS manifest URL and public key to the build. For example:

   ```bash
   SIGN_IDENTITY="Developer ID Application: Maintainer (TEAMID)" \
     REFLEX_UPDATE_MANIFEST="https://updates.example/update.json" \
     REFLEX_UPDATE_PUBLIC_KEY="<base64 32-byte Ed25519 public key>" \
     REFLEX_VERSION=1.0.3 REFLEX_BUILD_NUMBER=4 ARCHS="arm64 x86_64" ./build.sh
   ```

3. Sign and notarize the DMG using the same maintainer identity. `NOTARY_PROFILE` refers to a Notary Tool keychain profile. Alternatively supply `NOTARY_KEY`, `NOTARY_KEY_ID` and `NOTARY_ISSUER`. Verify the nested signature and Gatekeeper before uploading:

   ```bash
   SIGN_IDENTITY="Developer ID Application: Maintainer (TEAMID)" \
     NOTARY_PROFILE="Reflex Notarization" scripts/make-dmg.sh
   codesign --verify --deep --strict dist/Reflex.app
   xcrun stapler validate dist/Reflex.dmg
   spctl -a -t open --context context:primary-signature -v dist/Reflex.dmg
   ```

4. Sign a manifest for the final stapled DMG. Host the exact artifact and manifest at their published HTTPS URLs. Redirects must stay on the originating hostname.

   ```bash
   swift scripts/sign-update.swift --sign /secure/path/reflex-update.key \
     dist/Reflex.dmg 1.0.3 https://updates.example/Reflex-1.0.3.dmg dist/update.json
   ```

The manifest is a schema 1 Ed25519 envelope with an authenticated semantic version, expiration, direct DMG URL, byte length and SHA-256. Renew the manifest while a release is served to older clients. The app ignores equal or older versions and rejects a signature, expiration or image mismatch. A user may opt into daily checks, request a manual check, and save a verified, quarantined DMG. Reflex reveals the verified file in Finder for manual installation. There is no unattended install.

The local deliverable does not configure a feed or public distribution credentials. Live notification, published-feed download and Gatekeeper acceptance belong to the public release verification.
