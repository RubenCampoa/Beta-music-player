# Beta Music Player — Qt 6 / QML 原生桌面版

本项目基于 **Qt 6 / QML / C++** 原生构建，界面采用自定义 GPU 着色器与毛玻璃视觉体系，音频层采用独立高优先级线程 DSP 引擎（`SpatialAudioPlayer`），服务层采用本地回环隔离的轻量 Node.js 双平台侧车。

## 核心架构

- **`app/ui/`**：QML 界面与自定义着色器（`FrostedGlass.frag`、`TopFadeBlur.frag`、`GlassSurface.frag`、`RoundedImage.frag`、`KaraokeWave.frag`、`FluidBackground.frag`）。
- **`cpp/`**：原生 C++ 控制器（`MusicBridge`）、独立线程音频引擎（`SpatialAudioPlayer`：10 段 Biquad EQ、Crossfade、3D/8D 环绕、声道平衡）、歌词解析、DPAPI 凭据加密、WebView2 登录与 DWM 暗色窗口集成。
- **`installer_ui/`**：与主程序视觉语言一致的深浅双主题 Qt 6 安装向导界面。

## 构建与运行

构建前需安装 **Visual Studio 2019/2022 的 Desktop development with C++**（或独立 MSVC C++ Build Tools），Qt 6.5.3 套件默认路径为 `C:\Qt\6.5.3\msvc2019_64`。

首次构建前在 `qt/` 目录执行 `npm install` 安装最小侧车依赖，然后运行：

```powershell
./build_cpp.bat
./run_cpp.bat
```

## 打包

执行 `package_qt.bat`（或 `powershell -ExecutionPolicy Bypass -File .\package_qt.ps1`）即可生成：
- `dist/Beta Music Player Setup 2.0.0.exe`
- `dist/Beta Music Player 2.0.0 Portable.zip`

发布物内含 Qt 6、WebView2、Multimedia、Node.js、双平台生产依赖、全部已编译 `.frag.qsb` 着色器与 app-local MSVC 运行库，不依赖系统 Qt、Node 或 npm。

## v2.0.0 主要特性

- 全新毛玻璃悬浮播控、顶部渐进模糊羽化、封面取色静态氛围背景与深/浅/跟随系统双主题
- 统一 `#fa2d48` 品牌红按钮、零锯齿 SDF 圆角图片、精简侧边栏与横向标签页动效偏好设置
- 歌单页一键置顶悬浮球、歌单内自动实时搜索、无框纯净桌面歌词与三风格高清歌词分享卡片
- 10 段均衡器（8 套预设）、切歌淡入淡出（Crossfade）、跨平台灰歌自动补全、最近播放历史与听歌统计
- 网易云音乐 & QQ 音乐双平台推荐、搜索、歌单、云端红心收藏、VIP 识别与 YRC/QRC 逐字海浪歌词

数据默认保存在 `%LOCALAPPDATA%\BetaMusicPlayerQt\storage.json`，覆盖升级会自动保留账号、收藏、历史、本地音乐库与偏好设置。
