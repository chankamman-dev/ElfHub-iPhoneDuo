# ElfHub for iPhone Duo

[ElfHub](https://github.com/TomorrowX6/ElfHub) 的独立 iOS 移植。此仓库只跟踪 iOS 工程、适配代码和测试，构建时检出指定的上游提交。请使用自己合法拥有的本地游戏文件。

## 安装和导入

- 在 [Releases](https://github.com/chankamman-dev/ElfHub-iPhoneDuo/releases) 下载未签名 IPA，或在 [Actions](https://github.com/chankamman-dev/ElfHub-iPhoneDuo/actions/workflows/ios.yml) 选成功的构建下载 ElfHub-Duo。解压 Actions 的外层 ZIP 后，用自己的 iOS 证书和描述文件签名安装。
- 原始包标识为 `io.github.elfhub`。更新前请备份存档，并确认签名后的标识和签名团队与旧版一致。应用支持 iOS 16 以上，Duo 的系统保留区域接口需要 iOS 27.1 以上。
- 在游戏库搜索作品或标签，打开详情，选择「导入」。使用游戏文件夹、ZIP、7z、RAR 或 ISO。支持常见 2048、2336、2352 和 2448 字节扇区的 MDF、BIN、IMG 数据轨，可识别 0 或 150 扇区前间隙。BIN+CUE 请直接选择数据轨 BIN。选择含有游戏数据的文件夹，光盘安装程序需要先在电脑上安装并导出数据。带密码的文件请先自行解压。
- 可在「文件 → 我的 iPhone → ElfHub」查看内容。游戏保存在 `Games/<作品 ID>`，存档保存在 `Saves/<作品 ID>`。备份和被替换的旧版本在 `Backups`，截图在 `Screenshots`。补丁包应从游戏根目录开始排列，恢复 ZIP 应直接包含存档文件。保留旧版本会占用空间。

## Duo 操作

宽屏并排显示目录和详情，窄屏保留当前选择。播放器根据当前窗口的安全区、摄像头和铰链重算画面与按键范围。默认保持原比例，余白不响应游戏点击。半折时画面与控制面板分开，可在菜单交换两侧。展开后有足够空白时继续显示按键，否则可用「始终显示手柄」。

单指轻点确认，按住或移动可拖动，双指轻点取消。通过「本作虚拟按键」单独调整每款游戏的键位。按键支持外接键盘及系统识别的扩展手柄，方向键和左摇杆移动，A 确认、B 取消、X 空格、Y 快进，肩键翻页。两套引擎都可截图、切换快进和返回游戏库。AI6 还提供自动播放、回看、存读档、速度和返回标题等指令，实际可用性取决于脚本状态。AI5 沿用游戏内存读档。

## 构建和测试

从空白 macOS 环境构建可直接运行 `.github/workflows/ios.yml`。固定上游提交 [363026b](https://github.com/TomorrowX6/ElfHub/tree/363026b80663484b1a81c12fc30351c3aac1bdff)，通过 Xcode 27.2 的 iOS 和 Simulator SDK 构建 arm64。构建过程中不会上传证书或游戏数据。各步骤可在本地复用。

1. 检出指定上游提交到 `upstream/`，准备 CMake、Ninja 和 XcodeGen。
2. 运行 `python3 ci/deps.py`，再分别运行 `python3 ci/native.py iphoneos` 和 `python3 ci/native.py iphonesimulator`。移动端兼容修改只作用于临时源码副本。
3. 运行 `bash ci/build.sh` 和 `python3 ci/verify.py dist/ElfHub-Duo-Unsigned.ipa`。脚本检查包结构、资源、架构、平台与实际 Mach-O SDK。
4. 布局回归见 `Tests/GeometryTests.swift`。在干净的 iPhone Duo 模拟器运行 `bash ci/simulator.sh`。仅模拟器编入测试入口，测试会写入模拟器的应用容器，请勿在存有个人数据的模拟器运行。测试用的合成 MES 仅验证运行链路，不代表已测试 44 部游戏或真实设备。

## 范围与来源

目录采用上游 Kotlin 数据中按作品指定的引擎。iOS 版提供中文界面与作品原名，侧重本地导入。Android 的在线资源服务、APK 更新、多轨 CUE 编排、自由布局手柄编辑器和完整多语言设置未移植。

iOS 代码以 GPL-2.0-or-later 提供。上游代码、图标及目录资料来自 [TomorrowX6/ElfHub](https://github.com/TomorrowX6/ElfHub)，AI5 引擎基于 [nunuhara/ai5-sdl2](https://github.com/nunuhara/ai5-sdl2)。字体为 [Noto Sans CJK](https://github.com/notofonts/noto-cjk)，模拟器测试使用 [devicehubctl](https://github.com/ChrisThoma/devicehubctl)。引擎、字体及依赖各自的许可与署名见对应上游项目及应用内「关于与开源许可」。
