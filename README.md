<p align="center">
  <img src="entry/src/main/resources/base/media/startIcon.png" alt="HaZip" width="112" />
</p>

<h1 align="center">HaZip</h1>

<p align="center">
  A native HarmonyOS NEXT archive manager with direct media preview and a Miuix interface.
</p>

<p align="center">
  <strong>English</strong> ·
  <a href="README_zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/nekofinley/HaZip/releases/latest">Download</a> ·
  <a href="#features">Features</a> ·
  <a href="#get-started">Get started</a> ·
  <a href="#development">Development</a> ·
  <a href="https://github.com/nekofinley/HaZip/issues/new">Report an issue</a>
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

HaZip brings fast native archiving, local file management, and direct in-archive media preview into one application for HarmonyOS NEXT phones, tablets, and 2-in-1 devices. Powered by `libhazip_native.so` (`C++17` + `zlib`) and an ArkTS Stage UI, it pairs path-safe archive operations with a smooth Miuix interface.

## Features

- **Native C++17 archive engine.** Built around `libhazip_native.so` (`C++17` + `zlib` + Node-API), with built-in Zip-Slip, Tar-Slip, and GZ-Slip path traversal protection (`SanitizeRelativePath` -> `PATH_TRAVERSAL`).
- **Broad archive compatibility.** Read and extract `ZIP` (including `ZIP64`), `CBZ`, `TAR` (USTAR, PAX, and GNU long paths), `TAR.GZ` / `TGZ`, and multi-member `GZ`; create `ZIP`, `TAR`, and `TAR.GZ` archives with compression levels `0`, `1`, `6`, and `9`.
- **Encryption and filename encoding.** Supports legacy `ZipCrypto` encryption and decryption (including Bit-3 Data Descriptor entries) plus automatic UTF-8 / GBK filename fallback for non-UTF-8 archives.
- **Direct in-archive browsing.** Explore virtual directory trees with breadcrumb navigation, real-time path search, archive summary cards, entry details (`CRC32`, method, encryption status), on-demand preview caching, single-file device export, and recursive nested archive opening.
- **Flexible extraction and system integration.** Perform full extraction, selective multi-entry extraction (with optional relative path preservation), optional auto-subfolder extraction, and system "Open with" launching via `ohos.want.action.viewData`.
- **Local file manager.** Switch between the app sandbox workspace and an authorized system Downloads directory; directly import entire folders or multiple files, export files to device storage, switch list/grid layouts, sort by name/size/modified time/type, search, and batch copy/cut/paste/rename/delete.
- **Built-in image viewer.** Swipe across sibling images via `Swiper` with neighbor preloading, pinch zoom (`100%`–`500%`), double-tap zoom, pan, `90°` counter-clockwise rotation, a synced thumbnail strip, and resolution/source inspection.
- **Built-in audio player and MediaHub.** Automatically scan media in the workspace and authorized Downloads directory; play local or in-archive audio with `@kit.MediaKit` `AVPlayer`, featuring a floating mini bar, expandable playlist sheet, seek slider, list-loop/single-loop/shuffle modes, and `0.75x`–`2.0x` playback speed.
- **Text and code preview.** View plain text and source files (previewing the first `128 KB` for large files) with adjustable font size (`12`–`20 vp`) and local text copy support.
- **Miuix interface and motion.** Includes light, dark, and system-follow themes, immersive safe-area adaptation, `MiuixMotion` spring transitions (sliding nav/segment pills, collapsing top app bars, tactile `clickEffect` feedback, smooth dialogs/sheets), plus first-launch demo assets and cache cleanup in Settings.

ZIP encryption currently supports legacy `ZipCrypto` only; WinZip AES and strong encryption are not supported.

## Supported formats

| Category | Formats / Extensions | Notes |
| :--- | :--- | :--- |
| **Archive read / browse / extract** | `.zip`, `.cbz`, `.tar`, `.tar.gz`, `.tgz`, `.gz` | Supports ZIP64, USTAR / PAX / GNU TAR, multi-member GZ, UTF-8 / GBK filenames |
| **Archive create** | `.zip`, `.tar`, `.tar.gz` | Compression levels `0` / `1` / `6` / `9`; optional `ZipCrypto` password for `.zip` |
| **Image preview** | `jpg`, `jpeg`, `png`, `webp`, `bmp`, `gif`, `heic`, `svg` | Swipe navigation, thumbnails, zoom, rotation, resolution & source details |
| **Audio playback** | `mp3`, `wav`, `aac`, `m4a`, `flac`, `ogg`, `opus` | Local & in-archive playback, speed control, playlist & loop modes |
| **Text preview** | `txt`, `md`, `json`, `xml`, `yaml`, `yml`, `log`, `csv`, `ets`, `ts`, `cpp`, `h`, `ini`, `conf` | Adjustable font size and text selection (first `128 KB` per preview) |

## Get started

1. Download a release package from [GitHub Releases](https://github.com/nekofinley/HaZip/releases/latest) or clone this repository to build locally in **DevEco Studio** (HarmonyOS NEXT SDK `compatibleSdkVersion: 5.0.0(12)`, `targetSdkVersion: 5.1.0(18)`).
2. Configure signing in DevEco Studio (**File → Project Structure → Signing Configs**) before deploying to a device — private signing files (`.sign/`, `*.p12`, `*.cer`, `*.csr`, `*.p7b`) are excluded via `.gitignore`.
3. Connect a HarmonyOS NEXT device with USB debugging enabled (or start a local emulator) and run the `entry` module in DevEco Studio, or use the Windows helper script:

   ```powershell
   .\install.bat
   ```

   Optional flags for `install.ps1`: `-BuildMode debug|release`, `-Clean`, `-SkipBuild`, `-NoLaunch`, `-Target <device_id>`.

4. On first launch, HaZip seeds demo documents, images, audio, and archives into the workspace. You can also authorize the system Downloads directory from the Files tab or Settings.

## Development

To build a HAP manually from Windows PowerShell, point the environment variables to your DevEco Studio installation and run Hvigor:

```powershell
$env:DEVECO_SDK_HOME = "D:\Data\Application\DevEco Studio\sdk"
$env:JAVA_HOME = "D:\Data\Application\DevEco Studio\jbr"
$env:NODE_HOME = "D:\Data\Application\DevEco Studio\tools\node"

& "D:\Data\Application\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

Generated packages are placed under `entry/build/default/outputs/default/` (including `entry-default-signed.hap`).

To run the host-side native core unit tests, Python bidirectional interoperability tests, and path-traversal security checks (`PATH_TRAVERSAL`) on Windows (requires `g++` and `python` on `PATH`; update `$SdkIncludeDir` / `$ZlibDllSource` in the script if DevEco Studio is installed elsewhere):

```powershell
.\tests\native\run_tests.ps1
```

The HarmonyOS application uses an ArkTS Stage UI (`AppScope/app.json5` bundle `HaZip.neko.finley`, `entry/src/main/ets/`) paired with a Miuix design and motion system, backed by a C++17 + `zlib` Node-API library (`entry/src/main/cpp/`) targeting `arm64-v8a` and `x86_64`.

<details>
<summary>Project structure</summary>

```text
HaZip/
├── AppScope/
│   └── app.json5                         # App config (bundleName: HaZip.neko.finley)
├── entry/
│   ├── build-profile.json5               # Module & C++17 build config (arm64-v8a / x86_64)
│   └── src/main/
│       ├── module.json5                  # Ability & system file association (viewData)
│       ├── cpp/                          # Native C++ archive & crypto core
│       │   ├── CMakeLists.txt
│       │   ├── archive_core.h / .cpp     # ZIP / TAR / GZ parser, extraction, compression & path safety
│       │   ├── zip_crypto.h / .cpp       # Legacy ZipCrypto encryption & decryption
│       │   ├── napi_init.cpp             # Node-API async bindings
│       │   └── types/libhazip_native/
│       │       └── index.d.ts            # ArkTS native module type declarations
│       └── ets/
│           ├── entryability/
│           │   └── EntryAbility.ets      # Ability lifecycle, immersive window & incoming Want URIs
│           ├── pages/
│           │   ├── Index.ets             # Root shell (3-tab floating nav, mini & full audio player)
│           │   ├── ArchivePreviewPage.ets# Direct virtual archive browser & selective extraction
│           │   └── ImageViewerPage.ets   # Swipe image viewer, zoom, rotation & thumbnail strip
│           ├── views/
│           │   ├── BrowserView.ets       # File browser (workspace / Downloads, list / grid)
│           │   ├── MediaHubView.ets      # MediaHub (image grid & audio tracks)
│           │   └── SettingsView.ets      # Appearance, extraction preferences, cache & about
│           ├── components/
│           │   ├── ArchiveActionSheets.ets # Compress, extract, file actions & sort/filter sheets
│           │   ├── AudioPlayerSheet.ets  # Full-screen audio player sheet & playlist
│           │   ├── MiniAudioPlayerBar.ets# Floating mini audio player bar
│           │   └── TextPreviewSheet.ets  # Text & source code preview modal
│           ├── design/                   # Miuix theme, motion & UI primitives
│           │   ├── MiuixTheme.ets
│           │   ├── MiuixMotion.ets
│           │   ├── MiuixTopAppBar.ets
│           │   ├── MiuixFloatingNavBar.ets
│           │   ├── MiuixBreadcrumbBar.ets
│           │   ├── MiuixListItem.ets
│           │   ├── MiuixCard.ets
│           │   ├── MiuixCommonDialogs.ets
│           │   └── MiuixEmptyState.ets
│           ├── services/                 # Business & system services
│           │   ├── ArchiveService.ets
│           │   ├── FileSystemService.ets
│           │   ├── SystemPickerService.ets
│           │   ├── AudioPlayerService.ets
│           │   ├── PreferencesService.ets
│           │   └── DemoAssetsSeeder.ets
│           └── model/                    # Data models
│               ├── ArchiveModels.ets
│               ├── FileModels.ets
│               ├── MediaModels.ets
│               └── ThemeModels.ets
├── tests/native/                         # Host-side native core test suite
│   ├── test_archive_core.cpp             # C++ unit tests
│   └── run_tests.ps1                     # Builds runner & runs C++ + Python interop/security tests
├── install.ps1                           # Windows build, sign, install & launch script
├── install.bat                           # Batch wrapper for install.ps1
├── build-profile.json5                   # Project-level SDK & product configuration
└── oh-package.json5                      # Project metadata & Apache-2.0 declaration
```

</details>

## Contributing

Bug reports, feature suggestions, translations, documentation improvements, and pull requests are welcome. Please search existing issues before opening a new one, then submit a report at [GitHub Issues](https://github.com/nekofinley/HaZip/issues) with your device model, HarmonyOS version, and reproduction steps.

## Acknowledgements

HaZip builds on the work of the open-source ecosystem, including:

- [OpenHarmony](https://gitee.com/openharmony) & HarmonyOS NEXT ArkUI / ArkTS, for the Stage application framework and system kits (`CoreFileKit`, `MediaKit`, `ImageKit`, `ArkData`).
- [zlib](https://zlib.net/), for deflate/inflate and gzip compression primitives powering `libhazip_native.so`.
- [Miuix](https://github.com/compose-miuix-ui/miuix), for visual and motion design inspiration.

## Contributors

<a href="https://github.com/nekofinley/HaZip/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=nekofinley/HaZip" alt="HaZip contributors" />
</a>

## License

Licensed under [Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0) (see [oh-package.json5](oh-package.json5)).
