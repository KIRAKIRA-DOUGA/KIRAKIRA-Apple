# KIRAKIRA for Apple Devices

KIRAKIRA 的 Apple 平台客户端，用 SwiftUI 编写。本文件只记录从代码里读不出来的约定和理由。描述与代码不符时，在同一次修改里更正；改写所属段落，不在文末追加，也不写只针对某一次事故的禁令。全文保持在 16 KB 以内，超出的部分不会被 Devin 自动加载。

## 取舍原则

- 照着邻近的代码写，先用最简单的实现。
- 保护性的代码（额外的状态、操作标识、确认读取、兜底分支）只在出现了具体问题时才加：竞态、重复提交、数据丢失。加的时候在代码里写明它防的是什么。
- 不为假设的情况写代码，也不把一个功能的保护机制照搬到没有同样问题的功能里。

## 项目概览

- 两个 target：应用 `KIRAKIRA` 和单元测试 `KIRAKIRATests`，共用 `KIRAKIRA` scheme。
- 支持 iPhone、iPad 和 Mac Catalyst（`TARGETED_DEVICE_FAMILY = 1,2,6`），部署目标 iOS 27.2。没有原生 macOS 或 visionOS target，不写 `os(visionOS)` 分支。
- 依赖用 Swift Package Manager 管理（Alamofire、Kingfisher、SwiftUI-Flow、VariableBlur）。只在有意升级依赖时提交 `Package.resolved` 的变化。
- 后端 Rosales（`https://rosales.kirakira.moe`）的源码在 `/Users/aira/Documents/GitHub/KIRAKIRA-Rosales`。新增或修改 `Endpoint`、DTO 之前，先在 `src/route/router.ts` 和对应的 controller 里核对请求与响应的结构。`CodingKeys` 照抄后端的字段名，包括拼写错误，如 `privaryId`。
- Android 客户端在 `/Users/aira/AndroidStudioProjects/KIRAKIRA-Compose`，可作为同一功能的行为参考。它的 `AGENTS.md` 不适用于本仓库。

## 目录与文件组织

`KIRAKIRA/` 是应用本体，入口是 `KIRAKIRAApp.swift`，顶层导航在 `MainView.swift`。

- `Features/<Feature>/`：页面及其 view model。
- `Components/`：可复用的 UI 和共享的 UI 状态，如 `LoadingState.swift`、`States/ErrorView.swift`。
- `API/`：`APIService`、带类型的 `Endpoint<Response>`、`APIError`，以及各功能的 service、协议、错误和结果类型。
- `Managers/`：全应用共享的服务与状态，如 `AppServices`、`AuthManager`、`AuthSession`、`RelationshipStore`。
- `Models/`：带 `DTO` 后缀的线上格式，以及领域模型和业务枚举。只管数据、标识、校验和映射，不放页面展示或流程状态。

小类型就近放，文件变大或者真的被复用了再拆：

- 只有一个功能用到的协议、PreferenceKey、路由枚举留在该功能里；service 的结果类型跟 service 放在一起。
- 一组相关的模型、枚举和 DTO 合在一个 `<Subject>Model.swift` 里（如 `PrivacySettingsModel.swift`），不要一个类型一个文件。表示相同时，DTO 和领域模型可以共用小的 Codable 值类型。
- 只用于显示的扩展放在使用它的 View 文件里，成员标 `fileprivate`，如 `UserFollowListView.swift` 里的 `FollowListKind` 扩展。不需要单独的 `+Presentation.swift`。

`KIRAKIRATests/` 的目录与应用对应。新增的测试替身放 `Mocks/`，共享的 fixture 和异步辅助放 `Support/`，根目录不放文件。

工程配置：

- 两个 target 都使用文件系统同步分组，增删、移动、重命名文件不需要改 `project.xcproj`。只有改构建设置、target 或包依赖时才动它。
- Info.plist 由 `INFOPLIST_KEY_*` 构建设置生成，再与 `KIRAKIRA/Info.plist` 合并。没有对应构建设置的键才写进后者，如 `CADisableMinimumFrameDurationOnPhone`。
- 两个 target 的 Debug 和 Release 都直接引用 `Config/Signing.xcconfig`，避免工程级的团队设置覆盖本地配置。文件里的 `DEVELOPMENT_TEAM` 和 `KIRAKIRA_BUNDLE_ID` 用于 TestFlight。本地换团队时，在已被 Git 忽略的 `Config/Signing.local.xcconfig` 里同时覆盖这两项。Xcode 如果把团队或固定的 bundle ID 写回 `project.xcproj`，撤销那处改动。

## 构建与验证

```sh
# 模拟器构建
xcodebuild -project KIRAKIRA.xcodeproj -scheme KIRAKIRA -configuration Debug \
  -destination 'generic/platform=iOS Simulator' build

# 单个测试 suite；已安装的模拟器用 xcrun simctl list devices available 查
xcodebuild test -project KIRAKIRA.xcodeproj -scheme KIRAKIRA \
  -destination 'platform=iOS Simulator,name=<已安装的 iPhone>' \
  -only-testing:KIRAKIRATests/<Suite>
```

- 从能回答问题的最小检查开始。文档和文案改动看 diff 就够；代码改动跑一次模拟器构建，动到已有测试覆盖的逻辑时再跑对应的 suite。全量测试留给大范围改动、发版检查或明确的要求。
- 汇报时写清楚实际执行了什么、还有什么没验证。构建通过或测试数量不能说明用户流程可用；原生动画、alert、VoiceOver 和下拉手势只能在设备或预览里确认，没看过就写「未验证」。
- `*.xcresult/` 已被 git 忽略，结果包写到仓库外。

## 代码风格

- 四空格缩进，行宽 120，见 `.editorconfig` 和 `.swift-format`。现有文件并非都通过 `swift-format lint`，所以只让自己改动的行符合约定，不整文件重排格式。
- 提交审查前清掉编译警告。
- 在 View 的初始化器里初始化 `@State` 时，声明不带默认值，然后直接赋值一次，如 `username = account?.username ?? ""`，不写 `_username = State(wrappedValue:)`。只有直接赋值会写入已初始化的存储时（包括隐式默认为 `nil` 的可选状态），才显式初始化 backing storage。

## 并发

两个 target 都是 Swift 5 语言模式，设置了 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` 并开启 approachable concurrency。任何声明默认都隔离在主 actor 上，除非另行标注。

- View model 写成 `@MainActor @Observable final class`，UI 状态留在主 actor。
- 需要编解码或跨 actor 传递的值类型标 `nonisolated`，能 `Sendable` 就标上，参考 `PrivacySettingsModel.swift`。
- 新代码用结构化并发（`async`/`await`、`.task`），不用 `DispatchQueue`。需要离开主线程的共享可变状态用 actor，如 `DanmakuRenderer`。
- 依赖以协议类型从初始化器传入，`AppServices` 经环境下发。测试可以直接换成 mock，不碰单例。

## 加载、刷新与取消

任务取消是控制流，不是要展示给用户的失败。`APIService` 会把 `URLError.cancelled` 统一转成 `CancellationError`；不要对取消显示 `error.localizedDescription`，否则界面上会出现「已取消」。

`.task` 和 `.refreshable` 共用的 view model 使用 `LoadingState`：

```swift
state.beginLoading()

do {
    // 发请求并更新 state
} catch is CancellationError {
    state.cancelLoading()
} catch {
    state = .error(error.localizedDescription)
}
```

`cancelLoading()` 在有旧内容时恢复旧内容，首次加载被取消则回到 `.idle`。带会话检查的完整写法参考 `HomeVideoViewModel`。

- 整页加载用 `Components/States/LoadingView.swift`，整页错误用 `Components/States/ErrorView.swift`，不另做带文字的 spinner 或带重试按钮的 `ContentUnavailableView`。`ErrorView` 通过 `@Environment(\.refresh)` 重试，所以页面要提供 `.refreshable { await viewModel.load() }`。空状态和未登录状态不是错误，分开处理。
- `.refreshable` 挂在真正的 `List` 或 `Form` 上，在闭包里直接 `await` 读取，不在里面起一个非结构化的 `Task` 然后提前返回。内容很短或为空时，用 `.scrollBounceBehavior(.always, axes: .vertical)` 保持可下拉。
- 刷新时保留已有内容。只读请求（首次加载、刷新、重试）不隐藏返回按钮、不禁用关闭按钮、不阻止交互式关闭，用户可以随时离开。
- 普通的加载和刷新不需要请求计数器，取消交给结构化并发。输入驱动、允许请求重叠的功能才做「最新请求生效」，如 `SearchViewModel`。

## 写操作

默认做法参考 `RelationshipStore.perform`（关注、屏蔽）：请求进行中不接受第二次提交，成功后应用结果，失败时显示错误并保留原值，取消时静默返回。失败的写请求不自动重试，重试按钮也只重放读取。

少数写操作不能这样处理：重复提交有代价（生成邀请码会多出一个码），或者写入结果必须如实告诉用户（隐私设置）。隐私设置、邀请码和屏蔽规则已经按下面的规则实现，修改它们时保持这些行为；新功能遇到同样的问题才采用。

- **结果分三种。** 在 service 边界区分确认成功、明确被拒和结果不确定（如 `PrivacySaveResult.unconfirmed`）。超时、响应格式异常、请求可能已到达服务器之后的取消，都不能证明写入失败。
- **确认读取只有一个归属。** service 只返回写入结果，view model 对未确认的结果自动读取至多一次。读取开始前先解除只为写入设置的离开保护，进度改用单独的「确认中」状态。任务被取消时静默停下，不确定性留给之后的读取消解。
- **确认不了时用 alert。** 保留已有内容，用原生 alert 提供只读的「重试」和「取消」，不换成整页错误。关掉 alert 不清除待确认状态和防重复提交的保护。
- **「确认」由各功能的契约定义**，读取成功不等于写入成功。隐私设置：读取总是恢复服务器的实际值，但只有实际值与提交的值一致才提示保存成功。邀请码：相对提交前的基线出现了新的邀请码才算确认，列表没变不能证明失败。已确认的写入不因为之后的同步读取失败或返回旧数据而变成失败。

## 账号与会话

- `AuthManager` 把账号存进钥匙串（经 `CredentialStoreProtocol`），把选中的账号和游客模式存进 `UserDefaults`，并通过 `AuthSession` 发布当前会话。功能代码只经 `AppServices`、`AuthManager`、`AuthSession` 读取账号状态，不直接读这两处存储。本地偏好放在 `AppSettings` 里，用 `@AppStorage`。
- `session.snapshot.id`（即 `session.sessionID`）只在显式的会话切换时更新：登录、注册、切换账号、进入游客模式、登出。重新登录同一个账号也会得到新的 id，刷新资料则不会。
- 与账号绑定的请求在开始时取一份 `session.snapshot`，`await` 之后如果会话 id 变了，就丢弃结果。
- 自己持有 `Task` 的 view model（按钮触发的写操作）在页面消失和会话切换时取消任务。同一个实例会在同一会话内离开又回来时，再给操作加标识，如 `SettingsPrivacyViewModel` 的 `Operation`，否则旧任务的收尾会改掉新操作的状态。丢弃迟到的响应不等于取消了底层请求。

## 设置页

- 设置页面以 `SettingsPath` 的值入栈，目的地集中在 `SettingsView` 的 `navigationDestination` 里。新增页面时加一个 case 和一个分支，不写内联的 `NavigationLink { }` 目的地；要出现在设置搜索里的页面，还要在 `SettingsSearch.swift` 里登记。
- 离开保护只给写操作。只有离开会打断需要保护的写入（如正在保存）时，子页面才把 `SettingsOperationInProgressPreferenceKey` 置为 true，`SettingsView` 随之禁用关闭按钮和交互式关闭。有未保存编辑的页面用 `SettingsEditingPreferenceKey`。不用包含只读加载的笼统 `busy` 标记来驱动它们或隐藏返回按钮。
- 分组样式的设置页由根内容负责背景：撑满，并使用延伸进安全区的 `systemGroupedBackground`，列表隐藏自身的滚动背景。这样加载、错误、未登录、空和已加载状态共用同一个背景。
- 设置项和分区的标题只描述设置本身，不加解释功能如何运作的脚注。留给维护者的说明写在代码注释里。

## 工具栏操作与反馈

- 依赖已加载账号数据的工具栏操作，等当前会话有了已加载的值（`state.value != nil`，包括加载成功的空集合）再创建，之后刷新时一直保留。不先放一个禁用的按钮等首次加载结束，也不用 `!state.isLoading` 切换显隐。
- 顶部导航栏的操作（添加、生成邀请码、隐私的操作菜单）在写入或确认期间显示 spinner，结束后直接恢复原来的按钮或菜单。那里不显示对勾，因为顶栏里的对勾容易被当成「完成」按钮。
- 成功的反馈是成功触感加 VoiceOver 播报（`AccessibilityNotification.Announcement`），结果由更新后的内容体现，不再弹成功 toast。只在确认成功或本地操作完成（如复制）时触发。进度状态要能被 VoiceOver 读到，过渡动画遵守「减弱动态效果」。
- 行内的小操作（如某一行的复制按钮）可以显示约两秒的对勾。计时放在 `.task(id:)` 里，id 用每次操作新生成的标识，旧的计时就不会清掉新的反馈。

## 本地化

- `Localizable.xcstrings` 的源语言是 `zh-Hans`，`zh-Hans` 和 `en` 都必须完整。新增 key 时，在同一次改动里补齐两种翻译。
- key 用 `SCREAMING_SNAKE_CASE`，如 `PRIVACY_FOLLOWERS_ONLY`。工程开启了 `STRING_CATALOG_GENERATE_SYMBOLS`，在 SwiftUI 里优先写 `Text(.settingsPrivacy)`，只有需要 `String` 的地方才用 `String(localized:)`。
- 含义相同时复用通用的 key，如 `.errorTryAgain`、`.actionCancel`，不为每个功能再造一份「重试」「取消」。
- 删除废弃的 key 之前，同时搜索符号形式和原始 key 字符串的引用。

## 测试

- 值得测的是逻辑：模型的解码与校验、service 对结果的判定、view model 的状态转换、播放器和弹幕的计算。View 的布局、动画和文案不写单元测试。
- 被要求时，或者改动的逻辑出错后不容易被发现（竞态、重复写入、复杂的状态转换）时，才新增测试。不加试探性的 smoke 测试，不为覆盖率补测试。
- 改了已有测试覆盖的行为，就在同一次改动里更新测试，不靠删除测试或放宽断言来通过。
- 一个测试说明一条行为，断言外部可见的结果：状态和发出的请求。请求次数只在「不重复提交」本身就是要求时才断言。设置页确认流程的测试很密，那是那几个流程的需要，不是新功能的模板。
- 使用 Swift Testing（`@Test`、`#expect`、`#require`），测试文件与源码目录对应。测试在 scheme 里并行执行，不要依赖共享的全局状态。
- 在协议边界做 mock：`APIServiceProtocol`、`CredentialStoreProtocol`，以及各功能的 service、transport 和 session 协议。测试不访问网络、真实钥匙串或 `UserDefaults.standard`；`UserDefaults` 用以 `UUID().uuidString` 命名的独立 suite。fixture 里的凭据要一眼能看出是假的，如 `example.invalid` 邮箱。
- 测试顺序和取消时用 gate 控制时机（如 `Support/AsyncGate.swift`），不用 `Task.sleep`。
- 应用在测试宿主中启动时（环境变量 `XCTestConfigurationFilePath` 存在），`KIRAKIRAApp` 渲染 `Color.clear` 而不是 `SceneRootView`，测试因此不会恢复真实账号，也不会向生产环境发请求。保留这个判断。
- Preview 只做展示，或者用 `.commonPreviewTrait` 注入假依赖，不走真实的账号和网络流程。

## 提交与 Pull Request

- 提交标题用简短的英文祈使句，如 `Refine loading state handling`、`Fix refresh`。
- 每个提交只做一件事。无关的 UI 微调和功能分开提交，不夹带无关的格式化改动。
- PR 说明用户可见的效果和做过的验证，关联相关 issue，UI 改动附截图或录屏。依赖、本地化、entitlement 和部署目标的变化要单独指出。
