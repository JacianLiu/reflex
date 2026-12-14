# 构建与发布 / Build and release

[English](#github-actions-release)

## GitHub Actions 发版

在 GitHub 的 **Actions → macOS Release → Run workflow** 可以先试打包。手动运行使用源码中的版本，测试通过后在这次运行的 **Artifacts** 提供 DMG 和 SHA-256 校验文件。

确认发布提交后，推送 `vX.Y.Z` 格式的标签。下面以 `v1.0.5` 为例。

```bash
git tag v1.0.5
git push origin v1.0.5
```

标签决定应用版本和文件名，例如 `Reflex-1.0.5-macOS-universal.dmg`。构建号取该提交的 Git 历史提交数。同一份 DMG 支持 macOS 14 及更新版本上的 Apple 芯片和 Intel Mac。工作流运行 Swift 和 Rust 测试，再挂载镜像，检查版本、嵌套签名、两个可执行文件的架构以及 Applications 快捷方式。应用会在运行器的原生架构上试启动。

默认使用 Apple 芯片运行器 `macos-15`。遇到运行器容量不足时，可以在手动打包的 **runner** 选项中选择 `macos-15-intel`。标签发布需要走相同的备用运行器时，把仓库的 Actions 变量 `REFLEX_RELEASE_RUNNER` 设置为 `macos-15-intel`。两种运行器均打出相同架构的 Universal DMG。 [GitHub 托管运行器](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)

没有签名凭证时，标签自动发布带临时签名的 **预览版（Pre-release）**。配置以下仓库 Secrets 后，工作流签名和公证，再发布正式版本。提供了部分凭证时，任务会报错并保留当前已发布版本。

| Secret | 内容 |
| --- | --- |
| `REFLEX_CERTIFICATE_P12` | 含私钥的 Developer ID Application 证书 `.p12`，经过 Base64 编码 |
| `REFLEX_CERTIFICATE_PASSWORD` | 导出证书时设置的密码 |
| `REFLEX_NOTARY_KEY_P8` | App Store Connect 公证 API 密钥 `.p8`，经过 Base64 编码 |
| `REFLEX_NOTARY_KEY_ID` | App Store Connect API Key ID |
| `REFLEX_NOTARY_ISSUER` | App Store Connect API Issuer ID |
| `REFLEX_UPDATE_PRIVATE_KEY` | 可选。使用下方脚本生成的 32 字节 Ed25519 私钥，经过 Base64 编码。仅用于公开仓库的正式版 |

启用更新密钥后，工作流从同一密钥导出应用内嵌公钥，在 GitHub Releases 上传签名后的 `update.json`。应用从最新正式版读取更新，验证签名和 DMG 的哈希，提示用户手动安装。后续发版继续使用同一把密钥。清单有效期为 30 天，若同一版本需要继续提供自动更新，可用下方的 `--sign` 重新生成清单并替换该资产。现有版本的 DMG 仍可从 Releases 下载。

稳定的版本标签、版本化安装包和校验文件参考了 Caffeine 的发布流程。Reflex 沿用已有的签名更新清单格式。 [Caffeine 发版流程](https://github.com/iannuttall/caffeine/blob/main/docs/releasing.md) · [GitHub Releases 下载链接](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases)

## GitHub Actions release

Run **Actions → macOS Release → Run workflow** to build the Universal installer and SHA-256 checksum as workflow artifacts. Push a tag such as `v1.0.5` to publish the same assets to GitHub Releases. The tag sets the app version and the filename, and the commit count sets the build number. The installer supports Apple silicon and Intel Macs running macOS 14 or later.

The workflow defaults to the Apple silicon runner. If GitHub cannot assign one, choose `macos-15-intel` for a manual build or set the repository Actions variable `REFLEX_RELEASE_RUNNER` to `macos-15-intel` for tag builds. Both runners produce the same Universal architecture set and smoke-test the app on their native architecture.

Tags with no signing credentials publish ad-hoc signed pre-releases. Configure the five Apple secrets listed above for signed, notarized releases. Add the optional `REFLEX_UPDATE_PRIVATE_KEY` secret to publish the signed update manifest. Keep using the same updater key for subsequent releases. The manifest is valid for 30 days. Renew it with the signing tool below if the same release needs to remain visible to the in-app updater.

## Local build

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

4. Sign a manifest for the final stapled DMG. Host the exact artifact and manifest at their published HTTPS URLs. Downloads accept same-origin redirects and the GitHub release asset hosts for GitHub Releases URLs.

   ```bash
   swift scripts/sign-update.swift --sign /secure/path/reflex-update.key \
     dist/Reflex.dmg 1.0.3 https://updates.example/Reflex-1.0.3.dmg dist/update.json
   ```

The manifest is a schema 1 Ed25519 envelope with an authenticated semantic version, expiration, direct DMG URL, byte length and SHA-256. Renew the manifest while a release is served to older clients. The app ignores equal or older versions and rejects a signature, expiration or image mismatch. A user may opt into daily checks, request a manual check, and save a verified, quarantined DMG. Reflex reveals the verified file in Finder for manual installation. There is no unattended install.

The local deliverable does not configure a feed or public distribution credentials. Live notification, published-feed download and Gatekeeper acceptance belong to the public release verification.
