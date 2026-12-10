<p align="center">
  <img src="entry/src/main/resources/base/media/startIcon.png" alt="HaZip" width="112" />
</p>

<h1 align="center">HaZip</h1>

<p align="center">
  原生 HarmonyOS NEXT 解压缩与文件管理应用，支持免解压媒体直览与 Miuix 界面。
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <strong>简体中文</strong>
</p>

<p align="center">
  <a href="https://github.com/nekofinley/HaZip/releases/latest">下载发布版</a> ·
  <a href="#功能特性">功能特性</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#开发与构建">开发与构建</a> ·
  <a href="https://github.com/nekofinley/HaZip/issues/new">反馈问题</a>
</p>

<p align="center">
  <a href="https://github.com/nekofinley/HaZip/releases/latest">
    <img src="https://img.shields.io/github/v/release/nekofinley/HaZip?style=for-the-badge&color=0D84FF&labelColor=1F2328" alt="Latest release" height="28" />
  </a>
  <a href="https://github.com/nekofinley/HaZip/stargazers">
    <img src="https://img.shields.io/github/stars/nekofinley/HaZip?style=for-the-badge&color=EAB308&labelColor=1F2328" alt="GitHub stars" height="28" />
  </a>
  <a href="https://github.com/nekofinley/HaZip/issues">
    <img src="https://img.shields.io/github/issues/nekofinley/HaZip?style=for-the-badge&color=F97316&labelColor=1F2328" alt="Open issues" height="28" />
  </a>
  <a href="https://www.apache.org/licenses/LICENSE-2.0">
    <img src="https://img.shields.io/badge/License-Apache_2.0-22C55E?style=for-the-badge&labelColor=1F2328" alt="License" height="28" />
  </a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/HarmonyOS_NEXT-API_12%2B-0A59F7?style=for-the-badge&labelColor=1F2328" alt="HarmonyOS NEXT API 12+" height="28" />
  <img src="https://img.shields.io/badge/Core-C%2B%2B17_%2B_zlib-6366F1?style=for-the-badge&labelColor=1F2328" alt="C++17 + zlib" height="28" />
  <img src="https://img.shields.io/badge/Devices-Phone_%7C_Tablet_%7C_2in1-0EA5E9?style=for-the-badge&labelColor=1F2328" alt="Phone, Tablet, 2in1" height="28" />
</p>

HaZip 将高速原生归档引擎、本地文件管理与免解压媒体预览整合为一款面向 HarmonyOS NEXT 手机、平板与 `2in1` 设备的轻量应用。底层基于 `libhazip_native.so`（`C++17` + `zlib`）与 ArkTS Stage 模型构建，兼具路径安全校验与流畅的 Miuix 交互体验。

## 功能特性

- **原生 C++17 归档引擎**：基于 `libhazip_native.so`（`C++17` + `zlib` + Node-API），内置相对路径规范化与校验（`SanitizeRelativePath`），阻断 Zip-Slip、Tar-Slip 与 GZ-Slip 路径穿越（返回 `PATH_TRAVERSAL`）。
- **广泛归档格式支持**：支持读取与解压 `ZIP`（含 `ZIP64`）、`CBZ`、`TAR`（USTAR、PAX、GNU 长路径）、`TAR.GZ` / `TGZ` 及多成员 `GZ`；支持打包创建 `ZIP`、`TAR` 与 `TAR.GZ`，并提供 `0` / `1` / `6` / `9` 四档压缩级别。
- **加密与编码兼容**：支持传统 `ZipCrypto` 加密与解密（兼容 Bit-3 Data Descriptor 条目），并为非 UTF-8 归档条目提供 UTF-8 / GBK 自动回退解码。
- **压缩包免解压直览**：在包内构建虚拟目录树并支持面包屑导航、实时路径搜索、归档总览卡片、条目属性详情（`CRC32`、压缩方式、加密状态）、按需预览缓存、单文件导出到设备以及递归打开嵌套压缩包。
- **灵活解压与系统打开集成**：支持整包解压、多选条目部分解压（可选是否保留相对目录结构）以及“默认解压到独立文件夹”；注册 `ohos.want.action.viewData`，支持从系统文件管理器直接唤起预览。
- **本地文件管理**：支持在应用沙箱工作区与已授权的系统公共下载目录间一键切换；支持直接导入整个文件夹或批量多选单文件、导出文件到设备、列表/网格双视图、按名称/大小/修改时间/类型升降序排列、关键词过滤及批量复制/剪切/粘贴/重命名/删除。
- **内置图片查看器**：基于 `Swiper` 实现左右滑动切图与相邻页预加载，支持双指捏合缩放（`100%`–`500%`）、双击缩放、放大拖拽、逆时针 `90°` 旋转、底部缩略图联动条以及分辨率/来源信息查看。
- **内置音频播放器与媒体库**：自动扫描工作区与已授权下载目录中的图片和音频；基于 `@kit.MediaKit` `AVPlayer` 提供悬浮迷你控制条与完整播放列表抽屉，支持进度拖拽、列表循环/单曲循环/随机播放与 `0.75x`–`2.0x` 倍速播放，兼容本地及包内音频连播。
- **文本与代码预览**：内置纯文本与常见源码预览弹窗（大文件显示前 `128 KB`），支持字号调节（`12`–`20 vp`）与局部文本复制。
- **Miuix 界面与动效体系**：提供浅色、深色与跟随系统三态主题，动态适配沉浸式安全区；通过 `MiuixMotion` 驱动弹簧滑动指示器、大标题滚动折叠、按压缩放反馈（`clickEffect`）及弹窗/抽屉过渡，并支持首次启动演示素材生成与缓存清理。

说明：ZIP 加密目前仅支持传统 `ZipCrypto`，不支持 WinZip AES 或强加密格式。

## 支持格式

| 类别 | 支持格式 / 扩展名 | 说明 |
| :--- | :--- | :--- |
| **归档读取 / 直览 / 解压** | `.zip`、`.cbz`、`.tar`、`.tar.gz`、`.tgz`、`.gz` | 支持 ZIP64、USTAR / PAX / GNU TAR、多成员 GZ 与 UTF-8 / GBK 文件名 |
| **归档创建** | `.zip`、`.tar`、`.tar.gz` | 支持 `0` / `1` / `6` / `9` 压缩级别；`.zip` 支持可选 `ZipCrypto` 密码保护 |
| **图片预览** | `jpg`、`jpeg`、`png`、`webp`、`bmp`、`gif`、`heic`、`svg` | 支持滑动切图、缩略图条、缩放、旋转与分辨率/来源详情 |
| **音频播放** | `mp3`、`wav`、`aac`、`m4a`、`flac`、`ogg`、`opus` | 支持本地与包内音频连播、倍速调节与循环模式切换 |
| **文本预览** | `txt`、`md`、`json`、`xml`、`yaml`、`yml`、`log`、`csv`、`ets`、`ts`、`cpp`、`h`、`ini`、`conf` | 支持字体缩放与文本复制（单次预览上限 `128 KB`） |

## 快速开始

1. 前往 [GitHub Releases](https://github.com/nekofinley/HaZip/releases/latest) 下载发布包，或克隆本仓库后使用 **DevEco Studio**（HarmonyOS NEXT SDK `compatibleSdkVersion: 5.0.0(12)`、`targetSdkVersion: 5.1.0(18)`）本地构建。
2. 部署到真机前，请在 DevEco Studio 中通过 **File → Project Structure → Signing Configs** 配置调试或发布签名——出于安全考虑，仓库已通过 `.gitignore` 忽略 `.sign/`、`*.p12`、`*.cer`、`*.csr`、`*.p7b` 等私钥与证书文件。
3. 连接开启 USB 调试的鸿蒙设备（或启动本地模拟器），在 DevEco Studio 中运行 `entry` 模块，或在 Windows 下执行一键脚本：

   ```powershell
   .\install.bat
   ```

   `install.ps1` 支持的常用参数包括：`-BuildMode debug|release`、`-Clean`、`-SkipBuild`、`-NoLaunch`、`-Target <device_id>`。

4. 首次启动时，HaZip 会自动在工作区生成演示文档、图片、音频与示例压缩包；你也可以在“文件”页或“设置”中授权系统公共下载目录。

## 开发与构建

在 Windows PowerShell 中配置 DevEco Studio 工具链环境变量后，可通过 Hvigor 手动构建 HAP：

```powershell
$env:DEVECO_SDK_HOME = "D:\Data\Application\DevEco Studio\sdk"
$env:JAVA_HOME = "D:\Data\Application\DevEco Studio\jbr"
$env:NODE_HOME = "D:\Data\Application\DevEco Studio\tools\node"

& "D:\Data\Application\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

构建产物位于 `entry/build/default/outputs/default/`（包含 `entry-default-signed.hap`）。

在 Windows 主机端运行 C++ 单元测试、Python 双向互操作测试及路径穿越安全校验（`PATH_TRAVERSAL`）——需保证环境变量中存在 `g++` 与 `python`，如 DevEco Studio 安装路径不同，请按需修改脚本中的 `$SdkIncludeDir` 与 `$ZlibDllSource`：

```powershell
.\tests\native\run_tests.ps1
```

应用采用 HarmonyOS NEXT ArkTS Stage 模型（`AppScope/app.json5` 包名 `HaZip.neko.finley`，源码位于 `entry/src/main/ets/`）结合 Miuix 设计与动效系统，底层由面向 `arm64-v8a` 与 `x86_64` 的 C++17 + `zlib` Node-API 原生库（`entry/src/main/cpp/`）提供核心归档能力。

<details>
<summary>目录结构</summary>

```text
HaZip/
├── AppScope/
│   └── app.json5                         # 应用级配置（bundleName: HaZip.neko.finley）
├── entry/
│   ├── build-profile.json5               # 模块与 C++17 编译配置（arm64-v8a / x86_64）
│   └── src/main/
│       ├── module.json5                  # Ability 与系统文件打开关联（viewData）
│       ├── cpp/                          # Native C++ 归档与加解密核心
│       │   ├── CMakeLists.txt
│       │   ├── archive_core.h / .cpp     # ZIP / TAR / GZ 解析、压缩、解压与路径安全校验
│       │   ├── zip_crypto.h / .cpp       # 传统 ZipCrypto 加解密实现
│       │   ├── napi_init.cpp             # Node-API 异步桥接导出
│       │   └── types/libhazip_native/
│       │       └── index.d.ts            # ArkTS 侧原生接口类型声明
│       └── ets/
│           ├── entryability/
│           │   └── EntryAbility.ets      # 入口生命周期、沉浸式窗口与 Want 文件接收
│           ├── pages/
│           │   ├── Index.ets             # 主框架（三栏悬浮导航、迷你播放器与全屏播放器）
│           │   ├── ArchivePreviewPage.ets# 压缩包虚拟目录直览与部分解压页面
│           │   └── ImageViewerPage.ets   # 滑动看图、捏合缩放、旋转与缩略图联动页
│           ├── views/
│           │   ├── BrowserView.ets       # 文件浏览视图（工作区 / 下载目录、列表 / 网格）
│           │   ├── MediaHubView.ets      # 媒体库视图（图片网格 / 音频列表）
│           │   └── SettingsView.ets      # 外观、解压偏好、缓存清理与关于页面
│           ├── components/
│           │   ├── ArchiveActionSheets.ets # 压缩配置、解压配置、文件操作与排序筛选面板
│           │   ├── AudioPlayerSheet.ets  # 音频播放器详情抽屉与播放列表
│           │   ├── MiniAudioPlayerBar.ets# 底部悬浮迷你音频控制条
│           │   └── TextPreviewSheet.ets  # 文本与代码预览弹窗
│           ├── design/                   # Miuix 主题、动效与基础组件库
│           │   ├── MiuixTheme.ets
│           │   ├── MiuixMotion.ets
│           │   ├── MiuixTopAppBar.ets
│           │   ├── MiuixFloatingNavBar.ets
│           │   ├── MiuixBreadcrumbBar.ets
│           │   ├── MiuixListItem.ets
│           │   ├── MiuixCard.ets
│           │   ├── MiuixCommonDialogs.ets
│           │   └── MiuixEmptyState.ets
│           ├── services/                 # 业务与系统服务层
│           │   ├── ArchiveService.ets
│           │   ├── FileSystemService.ets
│           │   ├── SystemPickerService.ets
│           │   ├── AudioPlayerService.ets
│           │   ├── PreferencesService.ets
│           │   └── DemoAssetsSeeder.ets
│           └── model/                    # 数据模型定义
│               ├── ArchiveModels.ets
│               ├── FileModels.ets
│               ├── MediaModels.ets
│               └── ThemeModels.ets
├── tests/native/                         # Native 核心主机端测试套件
│   ├── test_archive_core.cpp             # C++ 单元测试
│   └── run_tests.ps1                     # 编译测试程序并运行 C++ & Python 互操作/安全测试
├── install.ps1                           # Windows 一键编译、签名、安装与启动脚本
├── install.bat                           # install.ps1 批处理入口
├── build-profile.json5                   # 工程级 SDK 与构建配置
└── oh-package.json5                      # 工程元信息与 Apache-2.0 声明
```

</details>

## 参与贡献

欢迎提交 Bug 反馈、功能建议、翻译改进、文档完善与 Pull Request。提交前请先检索已有 Issue，并在 [GitHub Issues](https://github.com/nekofinley/HaZip/issues) 中附带设备型号、HarmonyOS 版本与复现步骤。

## 致谢

HaZip 的构建离不开以下开源生态与项目支持：

- [OpenHarmony](https://gitee.com/openharmony) 与 HarmonyOS NEXT ArkUI / ArkTS，提供 Stage 应用框架与系统能力套件（`CoreFileKit`、`MediaKit`、`ImageKit`、`ArkData`）。
- [zlib](https://zlib.net/)，为 `libhazip_native.so` 提供底层 Deflate/Inflate 与 Gzip 压缩能力。
- [Miuix](https://github.com/compose-miuix-ui/miuix)，提供视觉风格与交互动效参考。

## 贡献者

<a href="https://github.com/nekofinley/HaZip/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=nekofinley/HaZip" alt="HaZip contributors" />
</a>

## 许可证

本项目基于 [Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0) 许可证开源（详见 [oh-package.json5](oh-package.json5)）。
