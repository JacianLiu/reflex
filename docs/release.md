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

没有签名凭证时，标签自动发布带临时签名的 **预览版（Pre-release）**。配置以下仓库 Secrets 后，工作流签名和公证，再发布正式版本。为正式版设置仓库 Actions 变量 `REFLEX_RELEASE_TEAM_ID`，填入 10 位 Apple Team ID。设置后，标签构建会拒绝临时签名及不同团队的签名。提供了部分凭证时，任务会报错并保留当前已发布版本。

不购买 Apple Developer Program 也可以发布预览版。GitHub Actions 在自己的运行器上构建 DMG，你 Mac 钥匙串里的本地证书和私钥不会参与。下载者无需自建证书。若 Gatekeeper 拦截未公证的副本，确认来源和完整性后，可按 Apple 指引在允许的 Mac 上选择「仍要打开」，然后照常授予辅助功能和输入监控。换装另一份临时签名构建时，这些权限可能需要重新授权。 [Apple 安全打开 App 的说明](https://support.apple.com/102445)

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

Tags with no signing credentials publish ad-hoc signed pre-releases. Configure the five Apple secrets listed above for signed, notarized releases. Set the repository Actions variable `REFLEX_RELEASE_TEAM_ID` to your 10-character Apple Team ID to reject ad-hoc signatures and releases signed by another team. Add the optional `REFLEX_UPDATE_PRIVATE_KEY` secret to publish the signed update manifest. Keep using the same updater key for subsequent releases. The manifest is valid for 30 days. Renew it with the signing tool below if the same release needs to remain visible to the in-app updater.

GitHub Actions builds previews on its own runner without using your local Keychain identity. Downloaders can install a preview without creating a certificate. If Gatekeeper blocks the preview, users who have verified its source and integrity may be able to choose **Open Anyway**. Accessibility and Input Monitoring may need to be granted again after replacing the app with a different ad-hoc build. [Apple’s guidance on opening apps](https://support.apple.com/102445)

## Local build

Build with a macOS 14+ SDK, Swift 6, Rust/Cargo and Python 3. `ARCHS="arm64 x86_64" ./build.sh` uses both Rust targets `aarch64-apple-darwin` and `x86_64-apple-darwin`. For a local build without an identity the app and Helper are ad-hoc signed. The DMG packages the app and the Applications link. The optional Finder layout uses `DMG_FINDER_LAYOUT=1` and macOS Finder automation permissions. The optional background shows Chinese installation instructions by default. Set DMG_LANGUAGE=en to produce an English background.

## 升级时保留权限

macOS 会用应用签名中的指定要求识别已有权限记录。临时签名的要求绑定到当次构建，因此不同构建可能需要重授权。跨版本保留权限时，固定应用标识 `io.outblock.vibekey`，并保持两版的签名要求兼容。公开分发使用同一 Apple Team 的 Developer ID Application 签名及公证版。公证负责分发验证。 [Apple 签名要求说明](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)

仅本机自用时，可在 **钥匙串访问 → 证书助理 → 创建证书** 建立专用证书，例如 `Reflex Local Signing`。身份类型选自签名根证书，证书类型选代码签名。用 `security find-identity -v -p codesigning` 确认这份身份可用。若钥匙串提示自签名证书不受信任，只为你自己创建的这张证书设置代码签名信任。以后重用同一证书和私钥。 [Apple 本地签名说明](https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/Procedures/Procedures.html) · [钥匙串信任设置](https://support.apple.com/guide/keychain-access/kyca11871/mac)

已用该证书安装 Reflex 时，从项目根目录执行以下命令。构建脚本用 `SIGN_IDENTITY` 选择钥匙串里的身份，为 App 和 Helper 签名。安装前会检查两版的签名要求。

```bash
REFLEX_LOCAL_SIGNING=1 SIGN_IDENTITY='Reflex Local Signing' \
  ./build.sh --install
```

首次从旧的临时签名切到本机证书时，在命令末尾加上 `--allow-signing-change` 明确确认换签。只构建时去掉 `--install`，签名后的 App 位于 `dist/Reflex.app`。构建后运行 `SIGN_IDENTITY=- scripts/make-dmg.sh` 可制作自用 DMG，并保留里面 App 的本地签名。直接用 GitHub 的临时签名 DMG 覆盖会再次变更签名身份。

切换签名后，如果系统设置还显示旧授权，退出 Reflex 后只清理这两条记录，再打开 `/Applications/Reflex.app` 授权一次。两条命令也可用系统设置里的「移除」操作代替。 [Apple 重置权限说明](https://developer.apple.com/documentation/xcode/resetting-access-to-protected-resources-in-macos)

```bash
tccutil reset Accessibility io.outblock.vibekey
tccutil reset ListenEvent io.outblock.vibekey
```

## Keep macOS permissions across upgrades

macOS uses the app’s designated code requirement to identify existing privacy grants. Ad-hoc requirements are tied to one build. For public upgrades, keep `io.outblock.vibekey` and ship notarized builds signed with Developer ID Application from the same Apple Team. For builds used only on your own Mac, reuse a dedicated code signing identity and pass `REFLEX_LOCAL_SIGNING=1 SIGN_IDENTITY='<identity>'` to `build.sh`. [Apple’s code signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)

Use Keychain Access → Certificate Assistant → Create a Certificate to create a self-signed code signing certificate when setting up a Mac for the first time. Confirm the identity is available with `security find-identity -v -p codesigning`. Reuse the original certificate and private key for subsequent builds. [Apple’s local signing instructions](https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/Procedures/Procedures.html)

Once the installed copy uses your local identity, run this command from the repository root. The build script signs the app and the Helper with that identity. It checks both apps’ signing requirements before replacing the installed copy.

```bash
REFLEX_LOCAL_SIGNING=1 SIGN_IDENTITY='Reflex Local Signing' \
  ./build.sh --install
```

Append `--allow-signing-change` for the first migration from an ad-hoc build to your local certificate. After migrating, grant permissions to the installed copy. If stale entries remain, the two `tccutil` commands above reset Accessibility and Input Monitoring just for Reflex. Replacing a locally signed build with the GitHub preview changes the signing identity again. [Apple’s privacy reset instructions](https://developer.apple.com/documentation/xcode/resetting-access-to-protected-resources-in-macos)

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
