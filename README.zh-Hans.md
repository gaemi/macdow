<p align="center"><img src="Resources/icon/preview/icon-128.png" width="96" alt="macdow 图标"></p>

# macdow

在 macOS 上像 Windows 的 Alt+Tab 那样切换窗口。

[English](README.md) · [한국어](README.ko.md) · [日本語](README.ja.md) · **简体中文**

本页为译文，如有出入，以[英文版](README.md)为准。

![列出四个窗口的 macdow 切换器](docs/switcher.png)

在 Mac 上，`⌘ + Tab` 是在 App 之间切换。如果一个 App 开着三个窗口，就得先切到这个 App，再去找要用的窗口。macdow 把它换成一份**窗口**列表：按住 `⌘` 再按 `Tab`，所有打开的窗口都会列出来，带有预览，按最近使用的顺序排列。松开 `⌘`，就进入你选中的窗口。

- 每个窗口一个条目，而不是每个 App 一个
- 按最近使用的顺序排列，所以快速按一下 `⌘ + Tab` 就回到刚离开的窗口
- 每个窗口都有预览，上方是 App 图标和标题
- 原生 Swift 和 AppKit，没有依赖，内存占用约 15 MB，空闲时不占用 CPU
- 提供英语、韩语、日语、中文、德语、法语和西班牙语界面，跟随系统语言

需要 macOS 14 或更高版本，仅支持 Apple 芯片的 Mac。目前只在一台运行 macOS 27.2 的机器上运行过，详见[已验证与未验证的内容](#已验证与未验证的内容)。

## 按键

| 按键 | 作用 |
| --- | --- |
| `⌘ + Tab` | 打开切换器并选中上一个窗口。按住 `⌘` 不放，再按 `Tab` 继续往后移 |
| `⌘ + ⇧ + Tab` | 反向移动 |
| `` ⌘ + ` `` | 同上，但只列出最前面那个 App 的窗口 |
| 松开 `⌘` | 切换到选中的窗口 |
| `← → ↑ ↓` | 移动选择 |
| `Return` / `Space` | 切换到选中的窗口 |
| `Esc` | 取消 |
| `W` / `M` / `F` | 对选中的窗口：关闭 / 最小化 / 切换全屏 |
| `H` / `Q` | 隐藏 / 退出选中窗口所属的 App |
| 指针 | 悬停即选中，点按即切换 |

快速按一下 `⌘ + Tab` 会直接切换到上一个窗口，不显示任何界面。

按住的按键可以在设置中改为 `⌥` 或 `⌃`。

## 安装

### 下载

1. 从[最新发布版本](https://github.com/gaemi/macdow/releases/latest)下载 `macdow-<version>.zip` 并解压。
2. 把 `macdow.app` 移到“应用程序”文件夹。
3. 打开它。下载版没有经过 Apple 公证（本项目没有付费的开发者账号），所以第一次打开时 macOS 会拒绝。这时可以任选其一：
   - 打开系统设置 › 隐私与安全性，向下滚动到关于 macdow 的提示，选择**仍要打开**；或者
   - 在终端中运行 `xattr -dr com.apple.quarantine /Applications/macdow.app`，然后再打开一次。
4. 授予它请求的[权限](#权限)。

如果想先校验下载的文件：把两个文件放在同一个文件夹里，运行 `shasum -a 256 -c macdow-<version>.zip.sha256`。

**更新下载版。** macOS 把权限与 App 的代码签名绑定在一起，而下载版签名时没有使用开发者身份，所以每个版本都会被当成另一个 App。替换 App 之后，请重置权限并重新授予：

```sh
tccutil reset Accessibility io.github.gaemi.macdow
tccutil reset ScreenCapture io.github.gaemi.macdow
```

自己构建的版本没有这个问题。

### 从源代码构建

构建大约需要一分钟，只需要 Command Line Tools（`xcode-select --install`），不需要 Xcode。

```sh
git clone https://github.com/gaemi/macdow.git && cd macdow
scripts/setup-signing.sh         # 只需一次：为这台 Mac 创建签名身份（见下文）
scripts/build-app.sh --install   # 构建 build/macdow.app 并复制到 /Applications
open /Applications/macdow.app
```

### 权限

macdow 第一次运行时会请求两项权限。

| 权限 | 是否必需 | 用途 |
| --- | --- | --- |
| 辅助功能 | 是 | 读取其他 App 的窗口列表、把选中的窗口置于最前、关闭和最小化窗口 |
| 屏幕录制 | 否 | 窗口预览。未授权时每个条目显示 App 图标 |

授予屏幕录制权限后，在生成第一个预览时，macOS 还会再询问一次：是否允许 macdow 不经过系统的窗口选择器而直接访问屏幕。请选择“允许”。

macdow 使用 `⌘ + Tab` 期间会关闭系统自带的 `⌘ + Tab`，退出时再重新打开。

如果另一个窗口切换器也在用同一个快捷键，两者都会响应。请退出另一个。

### 重新构建后保留权限

macOS 把这些权限与 App 的代码签名绑定在一起。临时（ad-hoc）签名每次构建都不一样，所以如果没有固定的签名身份，每次重新构建后都得重新授予权限。

`scripts/setup-signing.sh` 会创建一个自签名证书，放在 `~/Library/Application Support/macdow-dev/` 下一个专用的钥匙串里。它不会改动登录钥匙串、钥匙串搜索列表或任何信任设置。此后 `scripts/build-app.sh` 会自动用它签名，找不到它时则退回到临时（ad-hoc）签名。

这个证书只在你自己的 Mac 上有意义。`MACDOW_SIGN_IDENTITY` 可以为某一次构建指定别的签名身份：给别人用的构建可以用 Developer ID，用 `-` 则得到与下载版相同的临时（ad-hoc）签名。

```sh
MACDOW_SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
scripts/setup-signing.sh --remove    # 删除本机的签名身份
```

## 设置

菜单栏图标 › 设置…。如果图标已隐藏，再次打开 macdow 就会显示设置。

| 设置 | 选项 | 默认值 |
| --- | --- | --- |
| 按住的按键 | `⌘` `⌥` `⌃` | `⌘` |
| 在当前 App 内切换（`` hold + ` ``） | 开 / 关 | 开 |
| 大小 | 小 / 中 / 大 | 小 |
| 主题 | 跟随系统 / 浅色 / 深色 | 跟随系统 |
| 显示在 | 活跃屏幕 / 指针所在的屏幕 / 菜单栏所在的屏幕 | 活跃屏幕 |
| 显示延迟 | 0 至 1000 ms | 100 ms |
| 选中指针下方的窗口 | 开 / 关 | 开 |
| 已最小化的窗口、已隐藏 App 的窗口、全屏窗口 | 显示 / 显示在末尾 / 隐藏 | 显示 |
| 没有窗口的 App | 显示 / 显示在末尾 / 隐藏 | 显示在末尾 |
| 在菜单栏中显示图标 | 开 / 关 | 开 |
| 登录时启动 | 开 / 关 | 关 |

## 语言

界面提供英语、韩语（한국어）、日语（日本語）、简体中文、繁体中文（繁體中文）、德语（Deutsch）、法语（Français）和西班牙语（Español）。macdow 跟随系统语言，没有对应语言时回退到英语；如果只想让 macdow 使用另一种语言，可以在系统设置 › 通用 › 语言与地区 › 应用程序中选择。

英语和韩语的文本，是由平时就用这两种语言使用 macOS 的人写的。其他语言的翻译没有经过母语者审校，欢迎指正，也欢迎添加新的语言：参见 [CONTRIBUTING.md](CONTRIBUTING.md#translations)（英文）。

## 设计

布局沿用 Windows 切换器的样式：图标和标题在上，预览在下，选中的条目外面有一圈边框。外观则遵循 Apple 当前的 macOS 设计指南。

- **只有一层玻璃。** 面板是单独一块系统玻璃表面（macOS 26 及更高版本使用 `NSGlassEffectView`，更早的版本使用原先的模糊材质）。卡片和选中标记都是放在它上面的普通内容，不会在玻璃上再叠玻璃。
- **同心圆角。** 每个圆角形状的半径，等于包住它的那个形状的半径减去两者之间的间距：面板 30，卡片 16，预览 8。
- **颜色只用于选中项**，用的是用户设置的强调色。文字使用系统标签颜色，以及系统的正文、标题 3 和标题 2 字号。
- **按显示器确定大小。** 预览的尺寸是显示器短边的 11.5 %（小）、15.5 %（中）或 21 %（大），面板位于菜单栏和程序坞以外的可用区域的正中。
- **辅助功能设置。** 开启“减弱透明度”时面板不透明；开启“增强对比度”时轮廓更粗、颜色更深。没有任何动画。

## 列出哪些窗口

规则参照 Windows 的 Alt+Tab：列出 App 自己的顶层窗口，不列出工具窗口。在 macOS 上，这归结为三项检查（[`WindowRules.swift`](Sources/MacdowCore/WindowRules.swift)）：

1. 在辅助功能 API 看来它是一个窗口，而且至少有一条带三个按钮的标题栏那么大。
2. 它位于普通窗口层级。高于这一层级的，只有占满整个显示器的才会列出，例如游戏或幻灯片放映。
3. 它是标准窗口或对话框。浮动面板不列出。没有声明自己类型的窗口，必须带有窗口按钮才会列出。

没有窗口的 App 列在末尾。选中它会把这个 App 置于最前，并在 App 允许的情况下打开一个窗口，效果与点按它的程序坞图标相同。

同一个窗口里的多个标签页算作一个条目。

## 工作原理

**Swift 和 AppKit，没有依赖。** 窗口切换器的工作，就是通过辅助功能 API、WindowServer 和 Carbon 热键与其他 App 的窗口打交道。这些都是原生 API，换用别的技术只是把同样的调用包进一个更大的运行时里。SwiftUI 也没有用：不激活所属 App 就能接收按键的面板，以及基于图层（layer-backed）的卡片，都是 AppKit 的功能。

以下数据在 1.0.0 发布版构建上测得（M1 Pro，macOS 27.2）：

| | |
| --- | --- |
| 可执行文件 | 704 KB |
| 启动后的内存占用 | 15 MB |
| 空闲时的 CPU 占用 | 0.0 % |
| 空闲时每秒唤醒次数 | 0 |

内存会随着使用而增长，因为预览会被缓存，每个窗口一张卡片大小的图像：1.0.0 之前不久的一个构建，在切换器用过 13 次之后是 21 MB。

保持轻量的做法：

- **不轮询。** 窗口列表靠辅助功能通知保持最新。计时器只在切换器打开期间运行。
- **预览只按卡片大小保存。** 窗口以每点一个像素的分辨率截取，然后缩小；截取到的原图随即释放。
- **没有窗口的后台进程不会被反复读取**，所以一个无响应的进程不会每次都耗掉一次超时等待。

保证可靠的做法：

- **`⌘ + Tab` 一定会交还。** 系统快捷键一旦被关闭，即使执行关闭的进程已经结束，它也仍然保持关闭。macdow 在退出时、收到终止信号时和收到崩溃信号时都会把它重新打开，并在磁盘上留下一个标记，万一这些时机全都错过，下次启动时也会修复。
- **检查焦点。** 把某个特定窗口置于最前要依赖私有调用，而这些调用在以后的 macOS 中可能失效，却不报任何错误。切换后 0.3 秒，macdow 会检查该窗口是否真的获得了焦点，如果没有，就通过公开 API 再请求一次。
- **私有调用在运行时查找。** 如果某个调用消失了，只是它背后的功能不可用，App 仍然可以启动。
- **卡住的 App 会被隔离。** 每个 App 都在各自的队列上读取，时限为一秒。
- **不会漏掉 `⌘` 的松开。** 切换器打开期间，还会直接检查按键的真实状态。
- **第二次启动只对有应答的实例让步**，所以即使重新启动与上一个实例的退出过程重叠，也不会落得一个实例都没在运行。
- **窗口标题不写入日志。** 只有用 `--verbose` 启动时才会写入。macdow 没有任何联网代码。

macdow 使用 macOS 的私有 API 来完成公开 API 做不到的事：接管 `⌘ + Tab`、让某一个特定窗口获得焦点、截取其他空间里的窗口，以及查找当前未显示的空间里的窗口。因此它无法通过 Mac App Store 分发，将来的 macOS 也可能让其中一部分功能失效。

## 开发

```sh
scripts/test.sh                                # 单元测试
swift build --build-system native              # 调试构建
.build/debug/macdow --hold option --verbose    # 用 ⌥ + Tab 运行，可与已安装的版本并存
.build/debug/macdow --dump                     # 打印正在跟踪的窗口，然后退出
.build/debug/macdow --demo 5                   # 不用按键，显示切换器 5 秒后退出
.build/debug/macdow --demo 5 --only TextEdit   # 同上，只列出一个 App 的窗口
.build/debug/macdow --switch-to TextEdit       # 切换到该 App 的第一个条目，然后退出
.build/debug/macdow --show settings            # 启动后立即打开设置（或：permissions）
kill -USR1 <pid>                               # 配合 --verbose：打印正在跟踪的窗口
swift scripts/make-icon.swift                  # 重新生成 Resources/AppIcon.icns
```

App 名称指系统显示的本地化名称。从终端启动的可执行文件以该终端的权限运行；单独的可执行文件读不到翻译，所以总是显示英语，要看其他语言，请运行 `build/macdow.app/Contents/MacOS/macdow -AppleLanguages '(ja)'`。加上 `--build-system native`，是因为在只安装了 Command Line Tools 的情况下，SwiftPM 默认的构建系统无法启动。

以下环境变量用于走到平时很少执行的代码路径：

| 变量 | 效果 |
| --- | --- |
| `MACDOW_FOCUS=public` | 跳过私有的焦点调用，只使用公开 API |
| `MACDOW_FOCUS=unconfirmed` | 表现得如同私有调用已经失效，用来走一遍检查和重试的流程 |
| `MACDOW_DISPLAY=reduceTransparency,increaseContrast` | 按开启这些辅助功能设置时的外观显示切换器 |

```
Sources/MacdowCore/        不依赖系统 API 的逻辑（有单元测试）
  Settings.swift           各项选项
  Ordering.swift           筛选、排序、初始选中项
  GridLayout.swift         尺寸、卡片布局、方向键移动
  WindowRules.swift        列出哪些窗口
Sources/macdow/
  Private.swift            私有 API 的封装
  Localization.swift       界面文本查找
  WindowTracker.swift      App、窗口及其使用顺序
  WindowActions.swift      聚焦、关闭、最小化、全屏、隐藏、退出
  Hotkeys.swift            全局快捷键，修饰键和 Esc 的事件监听
  SwitcherController.swift 一次切换会话，从按下到松开
  SwitcherPanel.swift      面板、滚动、指针
  TileView.swift           单个条目
  Thumbnails.swift         窗口截取与缓存
  …                        设置、权限、菜单栏项、登录项
Resources/
  Info.plist               App 包的设置，包括版本号
  <language>.lproj/        界面文本，每种语言一张表
scripts/                   构建、测试、签名、发布
.github/workflows/         每次推送运行 CI，打版本标签时发布
```

如何参与贡献、添加翻译或发布新版本，见 [CONTRIBUTING.md](CONTRIBUTING.md)。变更记录在 [CHANGELOG.md](CHANGELOG.md)（英文），安全问题的报告方式见 [SECURITY.md](SECURITY.md)（英文）。

## 已验证与未验证的内容

验证环境是一台 Mac（M1 Pro）上的 macOS 27.2，使用内建显示器，大多通过模拟按键进行。在一台外接显示器（1920 × 1080）上，只检查了切换器和设置窗口的外观。

- 28 个单元测试（设置、排序、布局、窗口规则，以及每种翻译是否包含全部文本）。
- 已安装的 App 凭自己的权限运行时，能接管 `⌘ + Tab` 并显示预览；用本机签名身份签名并重新构建后，权限仍然保留。
- 在每条焦点代码路径上（私有调用、仅公开 API、检查并重试），切换到同一 App 的另一个窗口，以及切换到另一个 App。
- 恢复已最小化的窗口，切换到全屏空间和从全屏空间切换回来，重启后查找未显示的空间里的窗口。
- 在当前 App 内切换、`Esc`、方向键和 `Return`、悬停和点按、`W` / `M` / `F`。
- 没有窗口的 App：可以重新打开的，会带着一个窗口来到最前；系统拒绝重新打开的，会被激活且不报错。
- 第二次启动的三种情况：第一个实例有应答、没有应答就消失了，或者还在运行但不应答。
- 系统的 `⌘ + Tab` 被别的程序重新打开后，会在下一个 App 退出时被再次关闭。
- 全部八种语言的设置窗口和三种语言的权限窗口，检查是否有文本被截断或放不下。
- CI 工作流构建的下载版（Xcode 26.6，macOS 26 SDK）能在 macOS 27.2 上启动、列出窗口并显示切换器。在 macOS 26 本身上只运行过单元测试。
- 在较早的构建上验证过、此后没有重复验证的：`H` / `Q`、取消隐藏已隐藏的 App、有 26 个窗口时的滚动、强制终止后对 `⌘ + Tab` 的修复。

未验证：同时使用两台或更多显示器、在另一台 Mac 上打开下载版、macOS 14 到 26（包括在这些版本上代替玻璃的模糊材质）、安全输入（焦点在密码栏中）、登录时启动、授予屏幕录制权限后 macOS 实际对 App 执行的重新启动、高于普通窗口层级的游戏和幻灯片放映、“中”和“大”两种大小在屏幕上的实际效果，以及韩语以外各种翻译的措辞。

## 许可证与致谢

Copyright (C) 2026 Gaemi

macdow 是自由软件：你可以依据自由软件基金会（Free Software Foundation）发布的 GNU General Public License 第 3 版（仅限该版本）的条款重新分发和修改它。本软件不提供任何担保。详见 [LICENSE](LICENSE)。

把窗口置于最前并设为关键窗口（key window）的方式，以及查找其他空间里的窗口的方式，参照了 [yabai](https://github.com/koekeishiya/yabai)（MIT）。它的许可声明在 [NOTICE](NOTICE) 中，并会复制到 App 包里。
