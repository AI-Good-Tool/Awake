<p align="center">
  <img src="Assets/Brand/AppIcon.png" width="128" alt="醒咖 应用图标">
</p>

<h1 align="center">醒咖</h1>

<p align="center">一杯咖啡的时间，Mac 保持清醒。</p>

<p align="center">
  <a href="https://github.com/AI-Good-Tool/Awake/releases/latest">下载最新版</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#界面与功能">界面预览</a> ·
  <a href="#常见问题">常见问题</a> ·
  <a href="#开发与打包">开发与打包</a>
</p>

<p align="center">
  <a href="https://github.com/AI-Good-Tool/Awake/actions/workflows/ci.yml"><img src="https://github.com/AI-Good-Tool/Awake/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/AI-Good-Tool/Awake/releases"><img src="https://img.shields.io/github/v/release/AI-Good-Tool/Awake" alt="GitHub Release"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-black" alt="macOS 26 及以上">
  <img src="https://img.shields.io/badge/架构-Apple%20Silicon%20%7C%20Intel-orange" alt="Universal">
</p>

醒咖是一款原生 macOS 菜单栏防休眠工具。下载、编译或同步文件时，可以让屏幕熄灭、任务继续；投屏或演示时，可以让屏幕保持点亮。任务结束后，单击菜单栏咖啡杯即可暂停。

- **随手控制**：在菜单栏切换四种模式，单击暂停或恢复。提供七款图标，运行颜色可自定义。
- **按需自动运行**：按前台 App 或时间段选择策略，定时规则支持跨午夜。
- **保护与恢复**：低电量或温度过高时释放保持唤醒；需要合盖继续任务时，可单独开启闭盖保护。

<img src="docs/images/overview.png" width="760" alt="醒咖 0.2.5 总览：当前状态、默认策略和菜单栏图标选项">

## 快速开始

### 下载安装

前往 [Releases](https://github.com/AI-Good-Tool/Awake/releases/latest)，选择一种安装方式：

| 文件 | 适合场景 | 安装方法 |
| --- | --- | --- |
| `Awake-<版本>.dmg` | 日常安装，推荐 | 打开 DMG，将「醒咖」拖到 Applications |
| `Awake-<版本>.pkg` | 希望使用 macOS 安装向导 | 打开 PKG，按向导安装到 `/Applications` |
| `Awake-<版本>.zip` | 手动解压安装 | 解压后把应用移到「应用程序」 |
| `SHA256SUMS.txt` | 检查下载文件是否完整 | 在下载目录执行 `shasum -a 256 -c SHA256SUMS.txt` |

**系统要求：macOS 26 或更新版本。** Release 中主应用和安全看门进程均为 Universal 二进制，支持 Apple Silicon 与支持 macOS 26 的 Intel Mac。校验文件同时列出三种安装包；只下载其中一种时，可单独比对该文件的 SHA-256。

当前版本使用 **ad-hoc 应用签名**，尚未配置 Apple Developer ID 签名与公证，PKG 也没有 Installer 证书签名。首次打开可能出现开发者无法验证的提示。确认下载来源为本仓库后，可到「系统设置 → 隐私与安全性」允许打开。

### 三步使用

1. 打开「醒咖」，完成首次引导后，在屏幕顶部菜单栏找到咖啡杯图标。
2. 右键（或按住 Control 单击）咖啡杯，从「模式」中选择需要的策略。也可选「打开设置…」，在「总览」的「默认策略」中选择。
3. 实心杯表示当前有保持唤醒策略。任务结束时单击咖啡杯暂停，图标会变为空心；再次单击会恢复策略评估。也可右键选择「退出」，释放保持唤醒策略。

| 模式 | 屏幕行为 | 适合做什么 |
| --- | --- | --- |
| 关闭 | 遵循系统设置 | 结束任务，恢复正常省电行为 |
| 屏幕常亮 | 保持屏幕点亮，并阻止系统空闲睡眠 | 阅读、监控面板、临时展示 |
| 后台运行 | 允许屏幕自动熄灭，阻止系统空闲睡眠 | 下载、编译、同步、长时间运算 |
| 演示模式 | 同时保持屏幕点亮与系统唤醒 | 投屏、会议、演示 |

「关闭」和「暂停」的用途不同：关闭是一个手动模式，定时和白名单仍可以决定当前策略；暂停会暂时停止策略。若想确认实际生效的模式，打开「总览」看「当前状态」及旁边的原因。

**开盖只用外屏。** 接好外接显示器，右键咖啡杯选「关闭内置屏幕」。醒咖会让内屏镜像外屏，并单独调暗内屏。点「恢复内置屏幕」、拔掉最后一块外屏或退出醒咖，都会恢复原来的内屏亮度。这个开关可与任一防休眠模式搭配使用。

勾选「接入外屏时自动关闭内置屏幕」后，当前已接入的外屏也会立即生效。手动恢复内屏会保持到这次外屏连接结束，下次接入时再自动调光。

在「设置 → 总览 → 内置屏幕」点「录制快捷键」，即可从任意应用关闭或恢复内屏。快捷键默认留空，可随时更换或清除。

「内置屏幕 → 高级选项」默认使用标准调光。受支持的 Apple 芯片 Mac 还可以选择「硬件断开」，下次关屏时，系统会从桌面排列中移除内屏。拔掉最后一块外屏、手动恢复或退出醒咖时会重新接回内屏。部分机型可能需要合盖再开或重启才能恢复。若硬件断开不可用，醒咖会在确认内屏已接回后改用标准调光。

## 界面与功能

以下为醒咖 0.2.5 的界面截图，状态和规则均使用演示数据。

### 7 款菜单栏图标

在「总览 → 菜单栏图标」可点选经典杯、圆角马克杯、矮胖拿铁杯、直壁意式杯、外带纸杯、小摩卡壶或原生咖啡杯。切换立即生效，重启后会保留选择。

默认是蓝色（`#00A8FF`）的经典杯。想换颜色，可点「运行颜色」；想改回原色，点「恢复默认蓝色」。关闭「运行时使用彩色图标」后，图标会跟随系统的菜单栏外观，仍以实心和空心区分状态。

<img src="docs/images/menu-bar-icons.png" width="760" alt="菜单栏图标设置：七款无蒸汽样式、默认蓝色和运行与暂停状态预览">

[查看七款图标的放大对比](Design/MenuBarIcons/comparison.png)

### 按应用、按时间自动唤醒

**只在指定 App 位于前台时生效：** 先切到目标 App，再从菜单栏打开设置，进入「白名单」，点「添加当前前台 App」。也可手动填写名称和 Bundle ID。选好「命中白名单时使用」的模式后，打开白名单开关。截图以「终端」为例，新安装不会预置这个条目。若切到其他 App 后仍要让下载或编译继续，可关闭白名单，手动选「后台运行」。

**按时段生效：** 进入「定时」，设置星期、开始时间、结束时间和模式。比如周一至周五 09:00–18:00 使用「后台运行」。同时打开页顶的总开关和规则行上的开关。若设为周五 22:00–次日 02:00，只需勾选周五，规则会延续到周六凌晨。

| App 白名单 | 定时规则 |
| --- | --- |
| <a href="docs/images/whitelist.png"><img src="docs/images/whitelist.png" width="440" alt="白名单页：将终端添加到列表"></a> | <a href="docs/images/schedule.png"><img src="docs/images/schedule.png" width="440" alt="定时页：工作日 09:00 至 18:00 的后台运行规则"></a> |

恢复运行后，醒咖按 **低电量／温度保护 → 命中的定时规则 → App 白名单 → 手动模式** 的顺序判断。多条定时规则同时命中时，采用列表中第一条；白名单开启且当前 App 不在名单时，策略为关闭，不会回退到手动模式。

### 保护策略与闭盖运行

在「总览 → 保护策略」可调整电量阈值、切换温度保护，也可开启「开机自动启动」。低电量保护默认阈值为 20%；使用电池且未充电时，电量降到阈值会停止保持唤醒。温度保护会在系统热状态为严重或危险时生效。

默认模式使用 macOS 电源 assertion；**防止空闲睡眠不等于能绕过系统闭盖限制**。标准闭盖运行通常需要外接显示器、外接输入设备及电源，具体行为由 macOS 决定。

可选的「强制闭盖后台运行」会请求管理员授权，安装仅允许切换 `pmset disablesleep 0/1` 的本机规则，并在启用策略时预先应用系统级闭盖保护：

- 暂停、选择关闭或退出时，会尝试恢复由本应用管理的系统睡眠设置。
- 独立 `AwakeWatchdog` 进程在主程序异常退出后尝试恢复系统睡眠。
- 开机恢复规则在启动时重置 `disablesleep`；移除授权规则可在设置内操作。
- 本应用不会自动接管由其他软件开启的闭盖设置。闭盖长任务仍需留意散热、供电与设备摆放，不要将运行中的电脑放入密闭包内。

<img src="docs/images/protection.png" width="760" alt="保护策略：低电量、温度保护、开机启动和可选强制闭盖后台运行">

### 关于与在线更新

右键菜单栏咖啡杯，选「关于醒咖…」可查看版本、项目链接和反馈入口。点「检查更新」会查询本仓库的 GitHub Releases，无需 GitHub 账户。发现新版后，可下载 DMG；应用会检查文件大小和 SHA-256 校验值，通过后才可打开。

下载完成后，先从菜单栏退出醒咖，再将新版拖入「应用程序」替换。设置会保留。如果检查失败，可以重试或直接到 [Releases](https://github.com/AI-Good-Tool/Awake/releases/latest) 下载。更新检查由用户主动发起。

<img src="docs/images/about.png" width="760" alt="醒咖 0.2.5 关于页：版本号、项目链接和检查更新按钮">

### 本地诊断

在「诊断」标签可查看和清除异常退出记录。点「导出诊断到桌面」会生成 `Awake-Diagnostics.json`，包含当前策略、电源信息、前台应用名称和 Bundle ID，以及本地异常记录。向 [Issues](https://github.com/AI-Good-Tool/Awake/issues) 提交问题时，建议附上醒咖版本、macOS 版本、复现步骤和需要的诊断信息；公开前请先检查文件内容。

本地日志位于 `~/Library/Logs/Awake.log`。程序包含崩溃后的监督恢复与重启次数限制；主动退出不会自动重启。

<img src="docs/images/diagnostics.png" width="760" alt="本地诊断页：异常退出记录和导出诊断按钮">

## 常见问题

- **选了「后台运行」，屏幕还是熄灭了？** 这是正常行为。如果也想让屏幕保持点亮，请选「屏幕常亮」。
- **选了模式，咖啡杯还是空心？** 在「总览 → 当前状态」查看原因。暂停、低电量或温度保护、命中关闭规则、当前 App 不在白名单，都可能让有效策略变为关闭。
- **合盖后任务还是停了？** 普通防休眠针对空闲睡眠。先确认是否满足 macOS 的闭盖使用条件；需要进一步设置时，请看[保护策略与闭盖运行](#保护策略与闭盖运行)。

## 从 Lidwake 升级

先从旧版菜单中正常退出，再安装并打开醒咖：

- 如果「应用程序」中还有早期的「醒咖 Awake.app」，确认「醒咖.app」可正常打开后可将旧应用移到废纸篓。
- 首次启动自动复制旧偏好、白名单、定时规则与闭盖保护归属记录；已有的新应用设置优先保留。
- **开机启动需要在新版设置中重新开启。**
- 新 Bundle ID 为 `com.local.awake`，主程序为 `Awake`，辅助进程为 `AwakeWatchdog`。
- 安全锁、恢复记录目录和已安装的授权文件沿用旧标识，以免遗留保护记录或让两个版本同时控制系统睡眠。
- 内部 Swift 模块暂时保留 `Lidwake` 名称，不影响应用名称与安装包标识。

## 开发与打包

需要 **Xcode 26 或更新版本、Swift 6.2+、macOS 26+**。项目使用 Swift Package Manager，没有第三方 Swift 依赖。

```bash
git clone https://github.com/AI-Good-Tool/Awake.git
cd "Awake"

# 构建 Debug .app 并启动；Codex Run 按钮使用同一入口
bash "./script/build_and_run.sh"

# 运行测试；使用完整 Xcode 工具链
env DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer" xcrun swift test

# 当前架构的 Release .app 和 ZIP
bash "./scripts/package-local.sh"

# 一次构建 Universal .app，再输出 DMG、PKG、ZIP 和 SHA256SUMS.txt
bash "./scripts/package-release.sh"
```

独立打包可运行 `bash "./scripts/package-dmg.sh"` 或 `bash "./scripts/package-pkg.sh"`。输出均在 `dist/`；应用为 `dist/醒咖.app`。PKG 固定安装到 `/Applications`，不安装额外后台服务，不修改电源设置，也不会启动应用；闭盖授权由用户在应用内单独开启。

运行脚本支持 `--verify`、`--debug`、`--logs` 和 `--telemetry`，后两者查看本地应用日志。品牌、版本与安装包名称在 `scripts/app-config.sh` 中维护，应用 UI 文案在 `Sources/Lidwake/Brand.swift` 中集中维护。

图标画稿为 `Assets/Brand/AppIconArtwork.png`，由内置 imagegen 生成，完整提示词保存在 `Assets/Brand/imagegen-prompt.txt`。`scripts/make-app-icon.swift` 负责添加 macOS 圆角容器与透明留白，并生成 16—1024 像素的 ICNS；`Assets/Brand/AppIcon.png` 是用于文档预览的 1024 像素成品。

## 自动构建与发布

- 推送 `main` 或提交 Pull Request：运行测试与打包脚本语法检查。
- 推送 `v<版本>` 标签：在 GitHub Actions 的 macOS runner 上运行测试，构建 Universal DMG、PKG、ZIP，验证签名与架构并生成校验文件，最后发布到 [Releases](https://github.com/AI-Good-Tool/Awake/releases)。
- 也可在 [Release 工作流](https://github.com/AI-Good-Tool/Awake/actions/workflows/release.yml) 中手动输入已有版本标签重跑。
- 标签必须与 `scripts/app-config.sh` 中的版本一致。全部构建产物就绪后，工作流才将 Release 从草稿发布。

发布新版本时，更新版本号、构建号及 `docs/release-notes.md`，提交并推送后创建对应标签：

```bash
git tag "v<版本>"
git push origin "v<版本>"
```

当前工作流不依赖签名证书密钥；若后续配置正式分发，可在此流程上补充 Developer ID Application / Installer 签名与 Apple 公证。
