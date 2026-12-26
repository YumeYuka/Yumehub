# Yumehub 架构索引

从变更涉及的职责开始查。模块与独立构建的实际边界见 [settings.gradle.kts](../../settings.gradle.kts)，环境、双语文案和验证要求见 [CONTRIBUTING.md](../../CONTRIBUTING.md)。

## 页面与导航

- **应用装配**：[AppRoot](../../app/src/AppRoot.kt) 处理登录态、账号切换和导航宿主。[AppModule](../../app/src/di/AppModule.kt) 汇总各功能的 Koin 模块并绑定 Android 服务，[DataModule](../../data/src/di/DataModule.kt) 提供数据仓库、网络和存储。
- **功能边界**：[feature 构建约定](../../build-logic/src/main/kotlin/github.android.feature.gradle.kts) 规定功能模块依赖共享层，不直接依赖另一功能模块。页面对外暴露路由、事件或回调，由 [AppRouteContent](../../app/src/navigation/AppRouteContent.kt) 负责跨功能跳转并注入 [AppPageHost](../../ui/src/navigation/AppPage.kt)。
- **标签和返回栈**：[AppNavigationShell](../../app/src/navigation/AppNavigationShell.kt) 管理主标签和外壳，[AppNavigator](../../app/src/navigation/AppNavigator.kt) 管理导航操作，[RouteStack](../../app/src/navigation/RouteStack.kt) 连接 Navigation 3 与 Glasmio。调整转场时区分当前条目、仍在退场的页面和提交锁；验证切换标签、系统返回、重复打开同一路由及账号切换。
- **设置与文案**：[SettingsScreen](../../feature/settings/src/SettingsScreen.kt) 用页面状态呈现设置项，[SettingsStore](../../data/src/storage/mmkv/SettingsStore.kt) 持久化偏好。全局效果还要检查应用根组件的订阅。文案和无障碍标签从 [locale](../../locale/src/) 的中英文表读取。

## 账号与数据

- **会话边界**：[TokenStore](../../data/src/storage/mmkv/TokenStore.kt) 和 [CacheSession](../../data/src/cache/CacheSession.kt) 同步身份与会话代际。[CachedDataRepository](../../data/src/cache/CachedDataRepository.kt) 是响应缓存入口。账号相同不保证会话相同；调整读写时检查 A → B → A、重新授权和旧请求延迟返回。
- **GitHub 请求**：[GithubRequestPolicy](../../data/src/network/GithubRequestPolicy.kt) 只管已绑定会话的业务调用。限流窗口约束读、写和手动刷新；到期由下一次需求探测，不排队补发。授权与登录前身份核实不消耗当前账号的窗口。
- **可见性与新鲜度**：[PageRefreshEffect](../../ui/src/navigation/PageRefreshEffect.kt) 给当前前台页面发检查机会；[CachedResource](../../data/src/cache/CachedResource.kt) 与 [PagingRepository](../../data/src/repository/PagingRepository.kt) 按成功核对时间去重。常规活跃数据以 60 秒为复查间隔，不是推送时限。列表核对首屏与实际可见锚点，不周期遍历搜索、全局排序和反向游标链。失败可能保留旧值，真正失权则移除。
- **写入与恢复**：[MutationCoordinator](../../data/src/cache/MutationCoordinator.kt) 在发送前持久化风险标记与失效屏障。相同状态目标只保留最新意图；命令不合并。已发送但没有可靠回执时只读核对，不重放。待核对项、草稿和凭据不属于可回收快照。
- **身份验证**：[应用授权](../../data/src/auth/AuthRepository.kt) 与 [登录审批](../../data/src/twofactor/TwoFactorRepository.kt) 是不同流程。涉及应用身份或权限的改动先核对 [GitHub 2FA 支持范围](../github-2fa.md)。

### 快照取舍

原先响应和分页各用一套 MMKV，正文编码长度不能代表文件占用。现在仓库按[用途](../../data/src/cache/CacheRetention.kt)决定是否保留：默认只共享在途请求，小型选项和关联数据仅驻留内存；自己资料、首页收藏、最近查看的仓库与工单详情、默认通知首窗和默认仓库、已星标、动态首屏可写入[共用文件池](../../data/src/storage/mmkv/SnapshotStore.kt)。不迁移旧正文。文件可被系统回收，恢复只供首帧显示；失效版本不匹配不恢复，不能用快照证明权限或写入成功。

跨账号目录按实际文件长度限 16 MiB，含替换中的临时文件和索引；正文共 14 MiB、最多 128 项、单项 1 MiB。近期强引用按编码大小估算，最多 48 项或 8 MiB；Markdown HTML 另限 8 项或 4 MiB。预算不含活动页面、图片、用户文件、操作记录和文件系统分配开销。调试构建可在 [GithubMetrics](../../data/src/cache/GithubMetrics.kt) 查看匿名汇总计数，不记录请求身份或内容。

## 正文与渲染

页面通过 [MarkdownRenderer](../../ui/src/component/MarkdownRenderer.kt) 使用正文能力；[NativeMarkdownRenderer](../../feature/markdown/src/NativeMarkdownRenderer.kt) 负责接入原生渲染器。正文获取、会话隔离查 [GithubMarkdownRepository](../../data/src/markdown/GithubMarkdownRepository.kt)，阅读位置查 [MarkdownReadingTools](../../feature/markdown/src/MarkdownReadingTools.kt)。解析与排版属于 [YumeMarkdown](../../markdown/)，通用玻璃组件与导航脚手架属于 [Glasmio](../../third_party/glasmio/)。先区分宿主接入问题和库本身的问题，再选择对应构建的测试。

编辑预览在设备上解析草稿，不把草稿发给 GitHub 渲染。预览里的远程图片仍可能联网加载。已发布的正文优先使用 GitHub 返回的 HTML，以保留引用展开、状态等服务端信息。

## 变更与决策

入口迁移时只更新受影响的条目。跨模块、难以撤销的取舍应记录背景、选择、放弃的方案及影响；替代既有决定时链接原记录。临时排查进度、聊天内容和本机配置不属于架构文档。
