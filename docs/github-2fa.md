# GitHub 登录二次验证：第三方应用能做什么

**自行注册 GitHub App 或 OAuth App 后，开启 2FA 的用户仍可登录 Yumehub，但 Yumehub 不能通过公开接口接收或批准另一台设备上的 GitHub 登录请求，也不能读取当前验证码。** 如果手机审批是发布硬性要求，应先向 GitHub 确认是否有受支持的接入渠道，不要把更换应用身份当作等价迁移。

## Yumehub 现有的两条流程

1. **登录 Yumehub。** [AuthRepository](../data/src/auth/AuthRepository.kt#L77-L108) 发起浏览器授权，用返回的授权码换取访问令牌，再查询当前账号。使用自己的应用注册时，应配置自己的回调地址；[现有 Android 清单](../app/src/AndroidManifest.xml#L90)说明目前与 GitHub Mobile 共用回调地址。回调地址只决定授权结果送到哪里，不赋予登录审批权限。
2. **用 Yumehub 确认其他设备上的登录。** [TwoFactorViewModel](../feature/auth/src/TwoFactorViewModel.kt#L298-L355) 在已有登录会话后尝试注册设备并轮询请求。[TwoFactorRepository](../data/src/twofactor/TwoFactorRepository.kt#L162-L221) 处理待确认的请求，必要时用用户输入的两位数字和设备密钥签名。[Android 通知](../app/src/notifier/AndroidTwoFactorNotifier.kt#L38-L62)由客户端本地生成，不是订阅了 GitHub 登录推送。

2026-12-26 对照 GitHub.com [公开 GraphQL 架构](https://docs.github.com/en/graphql/overview/public-schema)的[完整字段清单](https://docs.github.com/public/fpt/schema.docs.graphql)，未找到现有实现依赖的设备注册 `addMobileDevicePublicKey`、状态查询 `mobileAuthStatus`、批准 `approveMobileAuthDeviceRequest` 和拒绝 `rejectMobileAuthDeviceRequest`。这说明普通应用不能依赖这些操作；未使用真实账号测试私有接口，也不推断服务端具体如何限制访问。

## 哪些验证码可以用

- **浏览器显示的两位数。** [GitHub Mobile 是第一方客户端](https://docs.github.com/en/get-started/using-github/github-mobile#about-github-mobile)。用户先通过 TOTP 或短信启用 2FA，再登录 GitHub Mobile 并启用推送。[手机审批采用公钥机制](https://docs.github.com/en/authentication/securing-your-account-with-two-factor-authentication-2fa/configuring-two-factor-authentication#configuring-two-factor-authentication-using-github-mobile)，[批准时可能要求输入浏览器显示的两位数](https://docs.github.com/en/authentication/securing-your-account-with-two-factor-authentication-2fa/accessing-github-using-two-factor-authentication#verifying-with-github-mobile)。手机收到的是请求，不是这两位数。
- **六位动态码。** GitHub [允许用户自行选择 TOTP 验证器](https://docs.github.com/en/authentication/securing-your-account-with-two-factor-authentication-2fa/configuring-two-factor-authentication#configuring-two-factor-authentication-using-a-totp-app)。用户单独绑定后，验证器在本地生成动态码，而不是从 GitHub 读取。短信验证码则发往[已登记的手机号](https://docs.github.com/en/authentication/securing-your-account-with-two-factor-authentication-2fa/accessing-github-using-two-factor-authentication#receiving-a-text-message)。如果只是希望在手机上确认电脑登录，还可以使用[附近设备上的通行密钥](https://docs.github.com/en/authentication/authenticating-with-a-passkey/signing-in-with-a-passkey#signing-in-with-a-passkey-using-a-nearby-device)，由系统处理确认。
- **应用授权码。** [GitHub App](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app) 和 [OAuth App](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps) 的网页授权流程都由 GitHub 处理登录和所需的 2FA，应用收到 `code` 后换取令牌。设备授权流程的 `user_code` 和 `device_code` 也只用于该应用发起的授权，不是其他设备的登录验证码。

## 公开权限与事件清单：结论的依据

- [GitHub App 权限表](https://docs.github.com/en/rest/authentication/permissions-required-for-github-apps)与 [OAuth App scope 表](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/scopes-for-oauth-apps#available-scopes)均未列出读取登录验证码或审批登录的权限。[`GET /user`](https://docs.github.com/en/rest/users/users#get-the-authenticated-user) 对带 `read:user` 或 `user` 的 OAuth App 令牌可返回 `two_factor_authentication`，它只表示是否启用 2FA。
- [Webhook 事件清单](https://docs.github.com/en/webhooks/webhook-events-and-payloads)没有登录挑战事件。`github_app_authorization` 表示用户撤销应用授权。[通知 API](https://docs.github.com/en/rest/activity/notifications#about-notification-reasons) 中的 `approval_requested` 是部署审批，不是登录审批。
