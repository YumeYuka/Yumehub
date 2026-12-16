# Yumehub Flutter

`dev` 是 Android 和 iOS 的 Flutter 测试分支。

运行 `flutter pub get` 后使用 `flutter run`。默认通过登录页的令牌按钮登录，无需配置 OAuth。

如需测试浏览器授权，用 `flutter run --dart-define-from-file=/path/to/local.json` 传入自己的 `GITHUB_CLIENT_ID` 和 `GITHUB_CLIENT_SECRET`，回调地址须与 `GitHubAuthConstants.redirectUri` 一致。将配置文件放在仓库之外。编译参数会被打包进客户端，不能用于保管生产密钥。启用 OAuth 时，长按登录页的“使用 GitHub 账号登录”仍可输入令牌。
