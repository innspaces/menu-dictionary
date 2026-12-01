# 轻词

macOS 26 菜单栏词典。点击菜单栏的书本图标，输入单词查看联想。再次打开会恢复并全选上次的输入，按回车重查，或直接输入新词。空面板按菜单内容取高。联想返回后按候选行数调整底边，词条在弹层内滚动。点击候选、用方向键选择后回车，或输入单词后回车，都在弹层查看释义。提交句子或段落会打开翻译窗口。难以从输入区分的短语优先查词，有词条时留在弹层。详情窗口上方可编辑原文，下方显示释义或译文，停笔约半秒会自动查询，点击「查询」或按 ⌘↩ 可立即提交。Esc 收起菜单栏面板。

面板刚打开或清空输入时，直接展示「显示主窗口」、外观、登录时启动、查看版本信息和退出。主窗口有草稿时会回到已有草稿。三个外观图标依次为跟随系统、浅色和深色。输入后菜单项自动隐藏，清空输入即恢复。

项目使用 Xcode 26.2 自带的 Swift 6.2。本地构建并打开应用：

```sh
./scripts/build-app.sh --open
```

应用位于 `dist/轻词.app`。轻词使用有道的 `suggest` 获取联想，`jsonapi` 获取汉英词条的拼音、释义和例句，`jsonapi_s` 获取简明词条和整句译文。点击发音按钮时通过 `dictvoice` 播放对应音频。

安装构建工具 uv 后，运行 `./scripts/package-dmg.sh` 即可生成带版本号和架构的本机安装镜像。脚本通过 uvx 调用固定版本的 dmgbuild，把紧凑窗口和拖动指引写入镜像。打开 DMG，把轻词拖到 Applications，复制完成后从「应用程序」启动。这个脚本沿用本地开发签名。

界面使用本地打包的 [Tabler Icons](https://github.com/tabler/tabler-icons/tree/v3.34.1)，菜单栏和应用图标使用 vocabulary。

## 安装与更新

从 [GitHub Releases](https://github.com/innspaces/menu-dictionary/releases/latest) 下载适用于 Apple 芯片、macOS 26 及以上的 DMG。将轻词拖入「应用程序」并从那里启动。0.8 用户需要手动安装一次带更新器的版本。

打开菜单栏的「查看版本信息」会立即检查更新。已是最新版时，窗口内显示绿色提示；发现新版时，自动弹出安装确认。窗口里的「自动检查更新」控制后台定期检查，默认开启。轻词运行时会下载签名的新版，通常在退出时安装。

发布时把新版本的标签（如 `v0.9.1`）推到 GitHub。Actions 从标签取版本号，生成递增的构建号，打包并签名，然后把 DMG 和 `appcast.xml` 一起发布到 Releases。应用通过稳定的 latest 地址读取清单，通过具体版本的地址下载镜像。签名使用仓库 Actions Secret `SPARKLE_PRIVATE_KEY`，对应的公钥在 `Info.plist` 中。本机签名私钥存于钥匙串的 `innspaces.menu-dictionary` 账户。

## 源码结构

Git 提交使用 Conventional Commits 格式，例如 `feat: 增加词条发音`、`fix: 修复窗口尺寸` 和 `chore(release): 发布新版本`。

- `Platform/MenuBarPanel.swift` 管理窗口定位、玻璃外观、编辑快捷键和收起，接收 SwiftUI 内容。
- `Platform/LookupDetailWindow.swift` 管理独立的详情窗口，接收菜单栏提交的查询。
- `Lookup/` 放查词状态、有道请求、搜索框、联想列表和释义视图。请求完成后再提交结果。
- `Settings/` 放偏好与设置界面。应用入口负责连接菜单栏、查词和设置。
