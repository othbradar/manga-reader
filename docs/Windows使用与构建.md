# Windows 使用与构建

## 运行与数据

- 目标为 Windows 10/11 64 位（x64）。Windows 11 ARM 可通过系统 x64 兼容层运行；不提供 32 位版本。
- 完整解压便携 ZIP，再运行 `copymanga_reader.exe`；不要只移动 EXE，旁边的 DLL 和 `data` 目录也必须保留。
- 默认内容目录为 Windows“文档/拷贝漫画阅读器/漫画”，小说在同级“小说”。文档路径由系统解析，兼容重定向的 Documents。
- “我的 → 设置 → 保存位置”使用系统目录选择器，可选包含“漫画”和“小说”的父目录或“漫画”目录。
- 指定库必须包含 `拷贝漫画总索引.db`；选择后复制索引到本机工作目录，原库索引不写入。关闭后重开恢复保存路径；断开外置盘后不继续读写不存在的库。
- 恢复默认路径不删除外置漫画、小说、索引或已有本机工作索引。
- 账户、历史、阅读进度、收藏缓存和任务仍保存在本机独立 SQLite；账号秘密由 Windows 安全存储保护，不放共享库。其他平台的登录凭据不能通过复制库迁移。
- 共享库仍是“漫画名 - 作者/章节.zip”及小说 TXT/插图目录，索引写入的相对路径统一使用 `/`。漫画与小说筛选、排序、下载、暂停、重试、账户切换、主题和在线阅读继续复用现有 Dart 代码。
- JXL 通过捆绑的 `reader_jxl.dll` 解码到临时缓存；JPEG 重构不重新压缩，普通 JXL 转 PNG。中文输入/输出路径使用 UTF-8 → Windows 文件系统路径转换。原 ZIP 不改写。
- 连续阅读支持触控板双指上下滚动、双指捏合缩放、鼠标滚轮滚动、按住左键拖动，以及键盘 ↑ / ↓（可长按）。放大后可以斜向拖动并继续跨页滚动。键盘事件仅在阅读区域获得焦点时处理，点击图片或缩放按钮可恢复焦点。
- Windows 通常不区分文件名大小写：来自区分大小写磁盘的两个仅大小写不同文件不能盲目覆盖合并。复制前处理冲突；应用不会自动删除或覆盖这类源文件。
- Windows 本身不能直接读取 APFS。Parallels 共享目录或支持 Windows 的文件系统可供选库；这与阅读器支持库格式是两回事。
- 本版没有商业代码签名。Windows 可能显示发行者未知；不要关闭系统安全防护。

这里的“便携”指免安装运行；应用设置和账户安全存储仍在当前 Windows 用户目录，
不随 EXE 自动搬走。跨设备迁移应用数据请使用设置里的导出/导入功能。

## 开发环境

在 Windows 内构建，不能直接从 macOS `flutter build windows` 交叉编译。
需要 x64 Flutter/Dart SDK（本次基线 3.44.4 / Dart 3.12.2）、Git、Visual Studio 2022 的 C++ 桌面构建工具、
x64/x86 MSVC、Windows SDK、CMake、C++ ATL（安全存储插件所需的 `atlstr.h`，安装器组件 ID
`Microsoft.VisualStudio.Component.VC.ATL`）。构建时需要创建插件符号链接，可在有相应权限的开发终端运行。
Flutter 3.44 按正在运行的 Dart SDK 架构选择 Windows 目标；ARM64 虚拟机也使用 x64 SDK 构建本包，
不能传入该版本不存在的 `--target-platform` 参数。

```powershell
powershell -ExecutionPolicy Bypass -File tool/package_windows.ps1
```

脚本锁定依赖、静态检查、构建 x64 Release、运行 Windows 回归（包括原生 JXL），然后生成
`build/releases/CopyMangaReader-0.5.7+39-windows-x64.zip` 与 SHA-256 文件。
ZIP 包含 Flutter、插件、SQLite 原生资产、JXL 和应用本地 VC 运行库。
脚本不会覆盖已存在的同名发布包，防止误把不同内容当同一构建。
打包先复制运行目录到独立暂存区，再生成 ZIP 并原子改名，避免运行中的 EXE 被压缩器独占打开，
也避免将未完成的 ZIP 交付给用户。

libjxl/Brotli/Highway/skcms/zlib 的版本和 SHA-256 固定于 `native/jxl/CMakeLists.txt`。
可选 `READER_NATIVE_CACHE` 指向预下载归档目录：`reader_libjxl.tar.gz`、
`reader_brotli.tar.gz`、`reader_highway.tar.gz`、`reader_skcms.tar.gz`、`zlib-1.3.1.tar.gz`。
本地缓存仍经相同 SHA-256 校验，不允许跳过校验或下载浮动分支。

### 本地依赖构建（可选）

在项目根目录运行，先将 Flutter 加入当前进程的 PATH，并设置所用的 PUB_CACHE。
如果本机已有缓存但没有全局 ATL，且无法创建插件符号链接，可使用以下示例：

```powershell
$env:READER_NATIVE_CACHE = (Resolve-Path 'build\windows-deps').Path
.\tool\package_windows.ps1 -Offline -UseJunctions -AtlRoot 'build\windows-deps\Contents\VC\Tools\MSVC\14.44.35207\atlmfc'
```

`-Offline` 指 pub 只用本地缓存；不自动下载 Flutter SDK、ATL 或原生依赖。
`-AtlRoot` 指向已有的对应 MSVC 版本 ATL 目录，需包含 `include\atlstr.h` 和
`lib\x64\atls.lib`。插件使用 NTFS 目录联接时只允许指向当前 pub 清单指定的本机依赖。
`build\windows-deps` 属于本机构建缓存，不放进便携包；如已装齐组件，可省去这些参数。

设置 `COPYMANGA_REAL_LIBRARY`（含总索引的目录或文件路径）和 `COPYMANGA_REAL_ZIP`
（一份实际章节 ZIP 的完整路径）即可在构建时同时运行两项实库测试。
测试在临时目录打开索引副本；如源库存在非空的 WAL 或回滚日志，会停止测试并提示关闭写入应用。
ZIP 测试将图片解码到临时目录，不修改原章节。

## 独立测试库

```powershell
flutter test tool/windows_fixture_test.dart --dart-define=FIXTURE_ROOT=C:/reader-fixture
```

目标必须是不存在的新目录。生成的样例包含合成 JXL/JPEG 图片、中文章节 ZIP、小说 TXT 与封面，
不含真实账号、漫画正文或用户数据库。可在运行版选择这个目录，测试中文路径、选库、阅读和重启恢复。
自动化测试不能代替 Win10 与 Win11 的真实 UI 验收，实测范围必须在交付记录中单独说明。

## 桌面阅读输入实现

入口为 `lib/widgets/zoomable_viewport.dart`，Windows/macOS 共用，不增加平台分支或另一套阅读进度。

- Flutter 默认滚动不接受鼠标拖动，故只在漫画视口的 `ScrollConfiguration.dragDevices` 加入 mouse；不改变全局文本选择或其他页面。
- 原生触控板使用 `PointerPanZoomStart/Update/End`：记录开始倍率，按累计 scale 捏合；每帧先围绕上次焦点缩放，再应用本次平移增量。
- 连续阅读时从子滚动器的 dragDevices 移除 trackpad，由视口独占整段触控板位移，避免子滚动器与自定义处理各滚一次。触摸和鼠标拖动不移除。
- 使用 `PointerScrollEvent` 的驱动在 1 倍时由原生滚动器处理；放大后子滚动器锁定，由视口处理该信号。普通滚轮和双指滚动不用于缩放。另兼容 `PointerScaleEvent` 缩放信号。
- 放大后的纵向位移用屏幕位移除以倍率传给既有连续阅读 ScrollController，横向位移限制在图片边界；仍可跨页，不把每一页变成独立不能越过的缩放画布。
- 阅读区域的 Focus 处理 ↑ / ↓ 的 KeyDown/KeyRepeat，每次 80 个屏幕逻辑像素，触底/触顶裁剪。Ctrl/Alt/Meta 组合键不接管；点击图片、触控板手势、滚轮信号或缩放按钮恢复阅读焦点。
- 手机端原有的触点捏合和单指自由斜拖保持原路径。不要为了桌面触控板重新打开 InteractiveViewer 的默认 pan/scale，否则会与连续阅读位置更新重复处理。

自动回归见 `test/zoomable_viewport_test.dart` 与 `test/reader_page_scroll_test.dart`：
原始比例鼠标拖动、放大后滚轮/自由斜拖、触控板纯滚动与组合缩放、同手势缩回 1 倍、
独立滚动/缩放信号、键盘长按和倍率换算，以及实际 ZIP 章节、图片缓存回收和 Android/iOS 慢滑。
虚拟机可能不转发某些宿主触控板手势；应用事件测试通过不等于 Parallels 的物理输入链路已人工验收。

## 0.5.6+38 验证记录（2026-11-04）

- Mac 与 Parallels Windows 各 180 项全量回归通过、2 项未挂载真实库的条件测试跳过；静态检查无问题。
- 21 项视口/实际章节专项回归通过；新增测试先在修改前复现触控板和键盘失败，再验证修改后通过。
- 覆盖 Windows/macOS 原始比例鼠标拖动、放大后滚轮和斜拖、触控板双指滚动/捏合、同手势缩回原始比例继续滚动、兼容滚动/缩放信号、↑ / ↓ 长按与边界。
- 保留并重新运行 Android/iOS 慢速跨页、缓存回收、阅读进度覆盖和双指缩放回归。
- Windows x64 Release 使用同一打包脚本生成便携 ZIP，完整包和 SHA-256 校验通过后交付；不修改真实漫画、小说、共享索引或账号。
- 物理触控板经过 Parallels 的转发、实际鼠标和键盘手感仍需人工验收，未将合成输入测试描述为硬件实测。

2026-11-05 补充：用户在 Parallels 中测试 0.5.6 后确认“没问题”，授权提交和发布。
本次发布附件为 Windows x64 便携 ZIP 与校验文件；没有把旧 Android/iOS/macOS 安装包改名冒充本版本。

## 0.5.4+36 验证记录（2026-11-04）

- Parallels Windows 11 Pro ARM64 25H2，运行 x64 Release；不是只在 Mac 上交叉检查源码。
- Windows 全量回归 167 项通过，2 项真实库条件测试因未挂载真实外置库而跳过。
- Mac 全量回归同样 167 项通过、2 项条件跳过；`flutter analyze` 无问题。
- 原生 Windows JXL DLL 的 JPEG 无损重构、RGBA 转 PNG、中文/空格路径、损坏图片处理通过。
- SQLite、小说查询、简繁搜索、来源/排序、下载重试、账号隔离、阅读滚动与缩放均运行既有回归。
- Windows 窗口成功启动并显示正常空库；检查进程模块确认 VC、Flutter、SQLite 从 EXE 同目录加载。
- 最终 ZIP 在全新目录解压，并临时移走 VM 构建目录后从其他工作目录启动，验证不依赖构建路径。
- 发布包排除 `flutter test` 产生的根目录 `native_assets.json`；实际运行所需的
  `data/flutter_assets/NativeAssetsManifest.json` 保留，SQLite 指向包内 `sqlite3.dll`。
- 用户通过系统选择器选择 `C:\manga-reader-build\reader-fixture` 后，界面正确显示测试漫画、
  中文标题、封面与“已下载 1”；正常关闭重启后所选库自动恢复。
- 确认在应用数据目录建立独立 `external_libraries` 工作索引，测试源索引 SHA-256 与生成时一致。
- Parallels 窗口的自动鼠标输入受当前控制工具限制，尚不能代替人工验收实际章节/小说阅读。
- 未在 Windows 10 实机或 VM 上运行，也没有向真实账号发登录、收藏或下载测试请求。

Windows 10/11 是 [Flutter 官方支持的平台](https://docs.flutter.dev/reference/supported-platforms)。
运行库采用 [Microsoft 应用本地部署方式](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files)，
以后更新构建工具/安全补丁时应重新打包 VC 运行库；免安装不意味着运行库永远无需更新。
