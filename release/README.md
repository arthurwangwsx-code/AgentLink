# Local release / 本机构建与发布

## English

On a Mac with Flutter, Xcode, Android SDK/JDK, Python 3, and GitHub CLI, run `bash release/build.sh` from a clean, reviewed checkout. It tests and builds both targets. Output in `build/releases/v<version>+<build>/`: Android ARM64 **preview** APK, unsigned iOS IPA, source commit and SHA-256 checksums.

The default Android signer is a local debug key; the APK cannot replace one signed with a different key. The iOS file has no distribution signature or provisioning profile and cannot install directly. No personal signing keys or credentials are needed.

For a full Dart line-coverage run (including generated localization), generate the scope test with `python3 tool/coverage_audit.py generate build/coverage_scope/all_libraries_test.dart`; run `flutter test --coverage --coverage-path build/coverage_scope/lcov.info test build/coverage_scope/all_libraries_test.dart`; then run `python3 tool/coverage_audit.py report build/coverage_scope/lcov.info`. Add `--minimum 80` to check the 80% target. Native Swift/Kotlin coverage is separate.

To publish, push the reviewed source and a tag `v<version>+<build>` that points to its exact commit. After `gh auth login`, run `bash release/publish.sh --publish`. This verifies the repository and tag, uploads into a draft, downloads and compares each file, and only then publishes. It never replaces a release file with different bytes. To check a download, put all four files in a directory and run `shasum -a 256 -c SHA256SUMS`.

## 简体中文

在安装了 Flutter、Xcode、Android SDK/JDK、Python 3 和 GitHub CLI 的 Mac 上，从已审查且无未提交改动的工作区运行 `bash release/build.sh`。构建并测试两个平台，产物在 `build/releases/v<版本>+<构建号>/`：Android ARM64 **预览版** APK、iOS 未签名 IPA、源码提交号和 SHA-256 校验和。

Android 默认用本机调试密钥签名，不能覆盖其他密钥签名的旧版。iOS 包没有 Apple 分发签名或描述文件，不能直接安装。构建不需要个人签名或凭据。

全量 Dart 行覆盖率（含生成的本地化代码）可按上面三条命令复查。报告最后可加 `--minimum 80` 检查目标；Swift、Kotlin 原生代码不计入这份报告。

发布前先推送已审查的源码和与其精确提交对应的 `v<版本>+<构建号>` 标签。用 `gh auth login` 登录后执行 `bash release/publish.sh --publish`。脚本核对仓库和远端标签，上传到草稿，逐个回读校验后才公开；不会覆盖内容不同的旧附件。下载四个文件后可用 `shasum -a 256 -c SHA256SUMS` 核对。
