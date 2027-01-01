<p align="center">
  <img src="assets/app-icon-rounded.png" alt="DriveVerse 应用图标" width="112">
</p>

<h1 align="center">DriveVerse</h1>

<p align="center">
  <a href="README.md">English</a> | 简体中文
</p>

<p align="center">
  <a href="https://github.com/Domgur0/driveverse/actions/workflows/ci.yml"><img src="https://github.com/Domgur0/driveverse/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
</p>

<p align="center"><strong>在锁屏、灵动岛、CarPlay、应用内，以及画中画悬浮条里，为 Apple Music 或 Spotify 正在播放的歌曲显示实时同步歌词。</strong></p>

<p align="center">
  <img src="assets/demo.gif" alt="DriveVerse 在 iPhone 锁屏上显示实时滚动歌词" width="300">
</p>

<p align="center"><em>锁屏上的歌词实时滚动；同一个 Live Activity 会在 iOS 26 上镜像到 CarPlay。（<a href="assets/demo.mp4">观看视频</a>）</em></p>

<p align="center">
  <img src="assets/screenshots/home.png" alt="DriveVerse 首页：正在播放与当前歌词" width="200">
  <img src="assets/screenshots/lyrics.png" alt="全屏同步歌词" width="200">
  <img src="assets/screenshots/settings.png" alt="DriveVerse 设置" width="200">
</p>

<p align="center"><em>截图为上游版本；当前版本新增了更多歌词源、翻译/罗马音、诊断页、设置备份和画中画悬浮歌词。</em></p>

DriveVerse 会读取正在播放的歌曲，查找同步歌词，并通过 Live Activity 在锁屏、灵动岛和 CarPlay 上显示当前行（和下一行），同时在应用内全屏歌词页以及覆盖在其他 App 之上的画中画悬浮歌词条中显示。你照常使用 Apple Music 或 Spotify，DriveVerse 只负责把歌词放到屏幕上。

它自己不播放任何音乐，不是完整的 CarPlay App，也从不触碰你的播放控制——只读取正在播放的内容并显示歌词。

> **关于歌词与版权。** 歌词来自多个第三方来源——QQ 音乐、酷狗、LyricsPlus（Apple Music 代理）、AMLL/Melisma、LRCLIB、网易云、Musixmatch、Better Lyrics、Spicy Lyrics（需自己的客户端密钥）、可选的 Spotify Web Player 凭据——以及本地 `.lrc` 文件。这适合个人自建自用（本项目的定位），但如果没有正式的授权歌词服务商，**不要**上架 App Store。歌词只在你的设备上缓存，最多 30 天。

---

## 功能特性

### 播放源
- **Apple Music**：通过 MediaPlayer（`MPMusicPlayerController`）本地读取，即时且精确。
- **Spotify**：通过 Web API（`currently-playing`，OAuth + PKCE）读取；轮询间隔 3–10 秒（默认 5 秒）。
- **自动仲裁**：Apple Music 正在播放时优先使用它，否则使用正在播放的 Spotify；也可以在设置里固定来源。

### 歌词源（11 个在线源 + 本地 `.lrc`）

| 来源 | 说明 | 配置 |
|---|---|---|
| QQ 音乐 | 同步/纯文本歌词，华语与日系曲库好 | 无 |
| 酷狗音乐 | 同步 LRC | 无 |
| LyricsPlus | Apple Music 逐字歌词代理，3 个镜像自动回退 | 无 |
| AMLL（Melisma） | 社区逐字歌词，按 Spotify 曲目 ID 索引 | 需要 Spotify 曲目 ID |
| 本地 `.lrc` 文件 | `Documents/Lyrics` 文件夹（文件 App）或手动导入 | 无 |
| LRCLIB | 公共社区数据库 | 无 |
| 网易云音乐 | 搜索 + 歌词网页接口，带翻译/罗马音轨 | 无 |
| Musixmatch | 桌面网页接口，自动获取短期游客令牌 | 无 |
| Spotify（私有接口） | 通过 Web Player 接口读取 Spotify 自己的同步歌词 | `sp_dc` Cookie 或 Bearer 令牌 |
| Better Lyrics | 酷狗镜像，未缓存查询可能需要 key | 可选 |
| Spicy Lyrics | 行/音节定时歌词库 | 自己的客户端 key（`sl_pk_…`） |

### 来源管理
- 每个来源可**单独开关**、**调整顺序**：点「编辑」后拖动，或用 ↑/↓ 按钮；「恢复默认」按钮可还原默认顺序。
- **并行竞速**（默认开启）：Tier 1（QQ 音乐、酷狗、LyricsPlus、AMLL）同时查询，优先级最高且返回同步歌词的来源胜出；受限来源（LRCLIB、网易云、Musixmatch、Spotify、Better Lyrics、Spicy）只在 Tier 1 没有同步歌词时作为后备查询。关闭后按列表顺序逐个查询。
- **查询变体**：先查原标题/歌手，再查繁体→简体变体，每个变体还会尝试清洗后的形式（去掉括号、`feat.`、副标题破折号）。
- **缓存**：本地磁盘缓存，命中保留 30 天，未命中 24 小时后重试；设置里可清除缓存。

### 翻译与罗马音
- **行级翻译**作为副行显示（来源提供时）：QQ `trans`、网易云 `tlyric`、Spicy `TranslatedText`。
- **罗马音**作为副行显示：优先用网易云的 `romalrc` 轨，否则本地转写（汉字→拼音、假名→罗马字）；纯拉丁文本不做处理。
- 两个开关在**设置 → 歌词播放**：翻译默认开启，罗马音默认关闭。

### 歌词时间偏移
- 全局偏移 **−3000 ms … +3000 ms**，**50 ms** 步进；正值让歌词提前出现。只影响行查找和行内进度，上报的播放位置和整曲进度仍按真实时钟。

### 手动歌词
- 按歌名/歌手搜索所有已启用的网络来源，选中结果后保存为当前曲目的**覆盖**，优先于缓存和自动来源。
- 支持**导入本地 `.lrc`**（文件选择器）；「恢复自动歌词」可删除覆盖。覆盖保存在 Application Support 本地文件中。

### 来源诊断
- **设置 → 歌词来源 → 歌词诊断**：显示当前曲目、当前来源、歌词状态、已尝试来源，以及每个来源最近的尝试记录（已找到 / 未找到 / 失败）、错误详情（如 `HTTP 500`、`URLError -1001`）、查询词和耗时。记录只在内存中，可一键清空。

### 显示位置
- **应用内全屏歌词**：带翻译/罗马音副行、工具栏来源标签、手动歌词搜索按钮。
- **首页 Hero 卡片**：显示当前行、翻译/罗马音和下一行。
- **Live Activity**：锁屏与灵动岛，iOS 26 上自动镜像到 **CarPlay**（Live Activity 就是 CarPlay 体验，不需要 CarPlay entitlement 或模板）。
- **画中画悬浮歌词**：覆盖在其他 App 之上的深色 5:1 紧凑横条，只显示当前行 + 翻译（或下一行）两行，可选单行模式；关闭小窗即关闭开关；使用 `audio` 后台模式保持运行。

### 驾驶模式
- 通过低功耗后台定位会话让 DriveVerse 保持运行，使 Live Activity / CarPlay 歌词持续更新；位置信息立即丢弃，绝不存储。
- 提供两个快捷指令动作 **Start Drive Mode** / **Stop Drive Mode**，可用 CarPlay 自动化自动开关；应用内路径：**设置 → 驾驶模式与电量 → 连接 CarPlay 时自动开启**。

### 界面语言
- **设置 → 语言**：跟随系统 / 简体中文 / English。系统权限弹窗和 Siri 快捷指令短语仍跟随系统语言。

### 备份与恢复
- **设置 → 备份**：导出版本化 JSON（来源顺序与开关、语言、时间偏移、翻译/罗马音开关、轮询间隔、固定来源、手动歌词覆盖），导入即可恢复。
- **凭据（Spotify 登录令牌、`sp_dc`/Bearer 令牌、Spicy key）保存在 Keychain 中，绝不会被导出。**

---

## 工作原理

```
Apple Music ──(MediaPlayer, ~1s)──┐
                                  ├─► 播放源仲裁 ─► SyncEngine ─► LyricsPosition
Spotify ──────(Web API 轮询)──────┘        │             ▲             │
                                           ▼             │             ├─► 应用内 UI（歌词页 / Hero 卡片）
                               LyricsService：覆盖 → 缓存 → 本地 .lrc    ├─► Live Activity（锁屏 / 灵动岛 / CarPlay）
                                           │             │             └─► 画中画悬浮条
                                           ▼             │
                               已启用来源（分级并行竞速） ─┘
```

- **谁优先**：Apple Music 正在播放时用它（本地、精确），否则用正在播放的 Spotify；可在设置里固定来源。
- **保持同步**：两次更新之间会推算当前播放位置并匹配歌词行；切歌或拖动进度时会自动吸附到正确行。时间偏移只调整行查找。
- **查找顺序**：手动覆盖 → 磁盘缓存 → 本地 `.lrc` → 已启用来源（并行或顺序）。未命中缓存 24 小时，命中缓存 30 天。
- **CarPlay**：iOS 26 会自动把锁屏 Live Activity 镜像到车机屏幕；这里没有 CarPlay entitlement，也没有 CPTemplate 代码——Live Activity *就是* CarPlay 体验。

## 环境要求

- **iOS 26** 的 iPhone（Apple Music 检测与 Live Activity 需要真机，模拟器不可用）。
- 构建需要 **Xcode 26**。
- 免费或付费的 Apple Developer 账号用于签名安装。
- 仅在需要 Spotify 播放支持时才需要 **Spotify** 账号（Apple Music 无需）。
- 画中画需要设备支持，且需在 App 前台开启。

## 安装与构建

### 1. 获取代码并打开

```bash
git clone https://github.com/Domgur0/driveverse.git
cd driveverse
```

Xcode 工程已提交，可直接打开 `DriveVerse.xcodeproj`。（如果增删了文件，用 `./scripts/generate.sh` 重新生成，需要 `brew install xcodegen`。）

### 2. Spotify Client ID（可选）

这个文件必须存在（Xcode 工程把它作为资源引用），但不需要填写真实 ID：

```bash
cp DriveVerse/Resources/Secrets.example.plist DriveVerse/Resources/Secrets.plist
```

**设置 → Spotify → Spotify Client ID** 可以直接粘贴你的 ID 并点「保存 Client ID」：它保存在本设备的应用偏好中（Client ID 是公开标识，并非密钥），优先于内置值，因此预构建的 IPA 无需重新编译也能连接 Spotify。保存 ID 只会启用连接按钮：还需要点击 **连接 Spotify**（或主页的 **连接**）并完成 Spotify 登录，之后才能读取播放。

创建 ID 的步骤：

1. 打开 [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) 创建应用。
2. 添加 Redirect URI：`driveverse://callback`。
3. 复制 **Client ID**（没有 client secret，使用 PKCE）。

`Secrets.plist` 已被 gitignore，内置的 ID 不会提交到仓库。Client ID 不包含在设置备份中。

### 3. 签名并运行

复制本地配置示例并填入自己的值：

```bash
cp Config/Local.example.xcconfig Config/Local.xcconfig
```

编辑 `Config/Local.xcconfig`：

- `DEVELOPMENT_TEAM`：你的 Apple Developer Team ID（Xcode → Settings → Accounts，或 developer.apple.com → Membership details）。
- `BUNDLE_ID_PREFIX`：你自己的前缀，例如 `com.yourname`。

**必须换成自己的 Bundle ID。** Bundle ID 全局唯一，仓库里的已被注册，不改会报 "cannot be registered to your development team"。该前缀同时用于 App 和 Widget（Widget 必须是 App ID 的子项）。

`Local.xcconfig` 已被 gitignore，不需要改工程或重新生成。连接 iPhone，选择 **DriveVerse** scheme，运行即可。

### 4. 首次启动权限

- **媒体与 Apple Music**：读取 Apple Music 正在播放的内容。
- **Live Activities**：在 设置 → DriveVerse → 实时活动 中开启「更频繁的更新」，否则退到后台约 30 秒后歌词停止更新。
- **定位（使用期间）**：首次开启驾驶模式时请求，用于后台保活；需要免手动 CarPlay 自动化时再升级为「始终」。
- **画中画**：仅在开启悬浮歌词时需要，系统 PiP 窗口可用自身按钮关闭。

### CI 与未签名 IPA

- `.github/workflows/ci.yml` 在 `macos-15` 跑核心单测、在 `macos-26` 跑模拟器构建（`CODE_SIGNING_ALLOWED=NO`）。
- `.github/workflows/unsigned-ipa.yml` 在每次 push 到 `main` 时（或在 **Actions → Unsigned IPA → Run workflow** 手动触发）构建**未签名 IPA**。在运行页面的 **Artifacts** 下载 `DriveVerse-unsigned-ipa.zip`，解压得到 `DriveVerse-unsigned.ipa` 后自行签名安装——例如用 Sideloadly + 免费 Apple ID（7 天过期）、zsign + 证书，或在 Mac 上用 Xcode/AltStore。IPA 已包含 Widget 扩展，未签名不能直接安装。

## 车内使用

1. 手机连接 CarPlay，在 Apple Music 或 Spotify 中播放歌曲。
2. 打开 DriveVerse，开启 **驾驶模式**。
3. 有同步歌词的歌曲开始播放后，车机屏幕（以及锁屏、灵动岛）会出现歌词卡片。

### 上车自动开启

1. 打开 **快捷指令** App → **自动化** → **+**。
2. 选择 **CarPlay** → **连接时** → **立即运行** → 添加 **Start Drive Mode** 动作。
3. 再建一个：**CarPlay** → **断开连接时** → **立即运行** → **Stop Drive Mode**。

同样的步骤也在应用内：**设置 → 驾驶模式与电量 → 连接 CarPlay 时自动开启**。

### 为什么驾驶模式需要定位

iOS 会在锁屏或切到其他 App 几秒后冻结应用，歌词也会随之停止。驾驶模式用极低功耗的后台定位会话保持运行（城市街区级精度，位置信息立即丢弃、绝不存储或上传）。

为什么不用过去的「播放静音音频」？因为 iOS 明确禁止仅因后台播放音频而保持运行的应用更新 Live Activity；定位会话是导航类 App 的做法，也是真正能让歌词持续更新的方式。它会额外耗电，所以驾驶模式是手动开关。

## 悬浮歌词（画中画）

- 在 App 前台时开启 **设置 → 歌词播放 → 悬浮歌词（画中画）**。
- 一个深色圆角横条（5:1 视频，渲染尺寸 960×192）会浮在其他 App 之上，可拖到任意位置（例如 dock 上方）；只显示两行：当前行和翻译（没有翻译或关闭翻译时显示下一行）。开启 **设置 → 歌词播放 → 悬浮歌词单行显示** 后只显示当前一行，并使用更大字号。
- 点小窗的 X 会关闭此功能；关闭设置开关会停止小窗。
- 它用静音循环音频（`.playback` + `.mixWithOthers`）保持后台活跃，Info.plist 已启用 `audio` 后台模式；小窗上的播放/暂停按钮不会控制你的音乐。
- 这与 iOS 上其他歌词 App 的做法一致（Lyricify Mobile 的 iOS 桌面歌词同样使用 iOS 15+ 的画中画）。

## 设置项速查

| 分区 | 内容 |
|---|---|
| 语言 | 跟随系统 / 简体中文 / English |
| 来源 | 自动 / Apple Music / Spotify 固定 |
| 歌词播放 | 时间偏移（−3 s … +3 s，50 ms）、显示歌词翻译、显示歌词罗马音、悬浮歌词（画中画） |
| 歌词 | **歌词来源**二级页面（排序：编辑模式拖动或 ↑/↓、开关、并行竞速、恢复默认、Spotify Web Player 凭据、Spicy Lyrics 密钥、歌词诊断）与清除歌词缓存 |
| Spotify | Spotify Client ID（保存/清除）、轮询间隔 3–10 s、断开连接 |
| 驾驶模式与电量 | 连接 CarPlay 时自动开启（引导页） |
| 备份 | 导出设置 / 导入设置 |
| 关于 | 版本、源码链接 |

## 隐私

一切都在本机完成：无后端、无账号、无统计。

- 歌曲信息本地读取（Apple Music）或通过 HTTPS 从你自己的 Spotify 账号读取。
- 只向已启用的歌词来源发送基本曲目信息（歌名、歌手、专辑、时长）。
- Spotify 登录令牌、Spotify Web 凭据（`sp_dc` / Bearer）和 Spicy Lyrics 密钥保存在 iOS Keychain。
- Spotify Client ID（公开标识）保存在本设备的应用偏好中。
- 歌词本地缓存最多 30 天；设置 → 清除歌词缓存可清空；手动覆盖保存在 Application Support。
- 驾驶模式的位置信息立即丢弃，不保存、不上传。
- 罗马音在设备上生成；来源诊断仅保存在内存中。
- 设置备份不包含任何凭据。

## 运行测试

单元测试使用 Swift Testing。Xcode 中按 **Cmd-U**，或命令行：

```bash
./scripts/test.sh
```

覆盖范围：歌词解析（含翻译/罗马音合并）、标题/歌手匹配与繁简变体、同步引擎与时间偏移、LRCLIB/QQ/酷狗/网易云/Musixmatch/AMLL/Spicy 客户端、磁盘缓存、手动覆盖、设置备份、Spotify 认证（PKCE、刷新、解析）、播放源仲裁、罗马音、来源诊断、画中画内容/渲染，以及 Live Activity 更新逻辑。

## 已知限制

- 不开驾驶模式时，退到后台几秒后更新就会停止——这是预期行为，驾驶模式就是解法。
- Spotify 位置每几秒轮询一次，在 Spotify 里拖动进度可能稍有延迟；Apple Music 是即时的。
- DriveVerse 不控制播放（只是观察者），歌词页按设计只读。
- 所有启用的来源都没有这首歌时，会显示「未找到歌词」和已尝试来源列表；未命中 24 小时后重试，命中缓存 30 天。
- QQ 音乐、酷狗、网易云、Musixmatch、Better Lyrics、AMLL、Spicy 都是非官方/无文档接口，可能被限流或失效；LRCLIB 和 LyricsPlus 相对稳定。Better Lyrics 未缓存查询可能需要 key；Spicy Lyrics 需要自己的客户端 key；Spotify 来源需要 `sp_dc` / Bearer 凭据。
- 翻译只有来源提供时才可用（QQ、网易云、Spicy）；罗马音在来源没有时用本地转写兜底。
- 画中画必须前台启动，比例由渲染视频固定（5:1），小窗上的播放/暂停不控制播放；静音音频 + `audio` 后台模式适合个人自签，上架 App Store 可能被质疑。
- 暂无 CarPlay 仪表盘专用组件——Live Activity 已覆盖驾驶场景。
- 应用仅深色主题（Night Drive 配色），不提供浅色模式。
- 这是个人自用应用；未经授权歌词服务商许可，请勿分发。

## 项目结构

```
Config/                 共享 xcconfig 构建设置（Base.xcconfig + 你本地的 Local.xcconfig，已 gitignore）
DriveVerse/
├── App/                入口、AppModel、语言选择、驾驶模式快捷指令、演示模式
├── Core/
│   ├── Auth/           Spotify OAuth（PKCE、Keychain）、Spotify Web 凭据存储
│   ├── Backup/         版本化设置备份（不含凭据）
│   ├── Format/         显示辅助（时间格式化）
│   ├── KeepAlive/      驾驶模式后台定位会话
│   ├── Lyrics/         LyricsService、各来源客户端（QQ、酷狗、LyricsPlus、AMLL、LRCLIB、网易云、
│   │                   Musixmatch、Better Lyrics、Spotify、Spicy、本地 .lrc）、匹配、解析、缓存、
│   │                   手动覆盖、诊断、转写
│   ├── NowPlaying/     Apple Music + Spotify 播放源与仲裁
│   ├── PiP/            画中画悬浮歌词（渲染、静音音频、控制器）
│   ├── Setup/          首页设置卡片的检查项
│   └── Sync/           同步引擎 + 歌词时间偏移
├── LiveActivity/       CarPlay / 锁屏 / 灵动岛上的歌词卡片
├── Features/
│   ├── Home/           首页与卡片
│   ├── LyricsView/     全屏同步歌词 + 手动歌词搜索
│   ├── Settings/       设置、驾驶模式引导、诊断、备份文档
│   └── Shared/         Night Drive 配色与共享视图
└── Resources/          资源、Info.plist、Secrets 示例、zh-Hans.lproj 本地化
DriveVerseWidgets/      Live Activity + 灵动岛 UI
DriveVerseTests/        测试套件
```

Xcode 工程由 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 从 `project.yml` 生成；`Package.swift` 用于在无设备的 Mac 上测试核心逻辑。

## 技术栈

Swift、SwiftUI、ActivityKit、WidgetKit、MediaPlayer、AVKit/AVFoundation（画中画）、Core Location、Security（Keychain）。无第三方库。歌词由已启用的来源提供（见 设置 → 歌词来源）。

## 致谢与许可

- Fork 自 [praveetgupta/driveverse](https://github.com/praveetgupta/driveverse)。
- 多源歌词架构与部分来源客户端改编自 [b4mbo-o/driveverse](https://github.com/b4mbo-o/driveverse)。
- 代码以 [MIT License](LICENSE) 发布——可自由使用、fork、学习。许可仅覆盖应用自身代码，不包含歌曲歌词；歌词归各自权利人所有，仅通过已启用来源获取供个人使用。
