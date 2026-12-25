# Beta Music Player

<p align="center">
  <img src="./qt/app-icon.png" width="128" height="128" alt="Beta Music Player Logo" />
</p>

基于 **Qt 6、QML 与原生 C++** 构建的现代化 Windows 桌面音乐播放器，支持**网易云音乐**与**QQ 音乐**双平台，兼顾通透细腻的原生毛玻璃美学与独立线程高音质音频体验。

当前最新版本：**v2.0.0**（2026-12-25）—— **全界面视觉换新 & 六大核心功能大版本更新**。

---

## v2.0.0 焕新亮点

### 全新毛玻璃视觉体系与页面换新
- **悬浮毛玻璃播放胶囊**：底部播放栏采用 56px 过采样高斯背景模糊与解析 SDF 抗锯齿圆角（`FrostedGlass.frag`），搭配 Apple Music 风格无边框实心播控按钮。
- **顶部渐进模糊过渡**：通栏无框标题栏配合 68px GPU Smoothstep 渐进模糊（`TopFadeBlur.frag`），列表滚动自然羽化隐入顶部，左侧边栏全高无缝贯通。
- **封面取色静态氛围背景**：播放时自动提取专辑封面柔和色调并生成模糊静态氛围底图，切歌 850ms 平滑交叉渐变；未播放时保持纯净中性底色。
- **深色 / 浅色 / 跟随系统主题**：原生中性碳灰深色模式与浅色模式一键切换或自动跟随 Windows 系统明暗，全站统一薄建筑玻璃卡片（`GlassSurface.frag`）与 `#fa2d48` 品牌红主按钮。
- **零锯齿亚像素圆角**：头像与唱片封面全面采用解析 SDF 着色器（`RoundedImage.frag`），彻底告别缩放锯齿。
- **清爽偏好设置与统一安装向导**：偏好设置改为横向标签页 + 方向性切页动画；内置原生 Qt 6 图形化安装向导（`BetaMusicInstaller`）同步升级为主程序同款深浅双主题风格。
- **歌单页与桌面歌词打磨**：歌单页新增右下角**一键置顶悬浮球**，进入歌单时顶部搜索自动变为**歌单内实时搜索**；桌面歌词去除厚重外框，呈现纯净悬浮文字与悬停迷你播控胶囊。

### 核心功能一览
- **双平台无缝聚合**：网易云音乐 & QQ 音乐推荐、榜单、搜索、歌单、双平台云端红心收藏与启动自动同步账号/VIP 信息；支持二维码、WebView2 网页登录与 Cookie 登录（Windows DPAPI 加密持久化）。
- **跨平台灰歌自动补全**：自动识别无版权灰歌与 30 秒试听链接，跨平台智能匹配可用完整音源无缝接管播放。
- **独立线程 DSP 音频引擎（`SpatialAudioPlayer`）**：
  - **10 段专业均衡器（EQ）**：8 套内置预设 + 0.5dB 精调，独立音频线程实时渲染。
  - **立体声与空间环绕**：原声双声道 / 宽广双声道 / 3D 环绕音 / 8D 动态环绕 + 左右声道平衡。
  - **切歌淡入淡出（Crossfade）**：支持 `0 ~ 8000ms` 等功率交叉平滑过渡。
- **逐字海浪歌词与分享卡片**：
  - 支持网易云 YRC / QQ QRC / LRC 逐字歌词、VSync 二阶弹簧果冻回弹与单 Pass GPU 海浪扫光着色器（`KaraokeWave.frag`）。
  - 支持 `±60s` 歌词延迟校准、单曲自动记忆与右键歌词一键对齐当前歌声。
  - **高清歌词分享卡片**：自选歌词一键导出「氛围封面 / 杂志海报 / 极简留白」三套风格 PNG。
- **最近播放历史与听歌统计**：自动记录最近 200 首播放足迹，可视化呈现累计听歌时长、最常听 Top 10 歌曲、Top 6 歌手与近 7 日听歌趋势。
- **本地音乐与系统集成**：支持文件/目录/拖放导入、ID3 标签与封面解析、同名 LRC 读取；支持系统托盘后台常驻、全局媒体键与高 DPI 无边框窗口。

---

## 目录结构

- `qt/app/ui`：QML 界面、交互动效与自定义 GPU GLSL/QSB 着色器。
- `qt/cpp`：C++ 音频引擎（`SpatialAudioPlayer`）、核心桥接（`MusicBridge`）、歌词解析、DPAPI 凭据存储、WebView2 登录与窗口适配。
- `qt/installer_ui`：独立原生 Qt 6 图形化安装向导界面。
- `qt/netease_server.js`：仅监听本地回环地址（`127.0.0.1`）的双平台 Node.js 侧车服务。
- `qt/package.json`：侧车最小化生产依赖定义。

## 开发环境与构建

- **Qt 6.5.3 MSVC 2019 x64**（默认安装于 `C:\Qt\6.5.3\msvc2019_64`）
- **Visual Studio 2019 / 2022 C++ Build Tools**
- **Node.js 18+**（仅用于安装侧车依赖与打包）
- **NSIS 3**（仅用于封装 Windows 安装程序）

```powershell
cd qt
npm install
./build_cpp.bat
./run_cpp.bat
```

根目录的 `run.bat` 和 `run_cpp.bat` 同样可直接启动 Qt 客户端。

## 测试与自检

```powershell
cd qt
./build_cpp.bat
ctest --test-dir cpp/build-nmake --output-on-failure
```

支持命令行自动化校验：
- `BetaMusicPlayerCpp.exe --self-test`：完整加载界面与内置侧车健康检查。
- `BetaMusicPlayerCpp.exe --audio-self-test`：独立音频线程与 DSP 管线自检。
- `BetaMusicInstaller.exe --self-test`：安装向导界面自检。

## 打包发布

```powershell
cd qt
./package_qt.bat
```

打包脚本会自动构建 Release 二进制、部署精简 Qt/MSVC/WebView2/Node 运行时、执行侧车与界面自检，并在 `qt/dist` 下生成：
- `Beta Music Player Setup 2.0.0.exe`（双阶段固实 LZMA 压缩图形化安装程序）
- `Beta Music Player 2.0.0 Portable.zip`（免安装绿色便携版）

## 数据与隐私安全

- **用户数据**：`%LOCALAPPDATA%\BetaMusicPlayerQt\storage.json`（账号 Cookie 经 Windows DPAPI 加密）。
- **本地缓存**：系统缓存目录下的 `BetaMusicPlayerQt`，后台按容量与时间自动清理。
- **侧车隔离**：内置音乐服务仅监听 `127.0.0.1` 并采用每次启动生成的随机令牌鉴权；Release 版仅运行应用目录内封装的固定侧车与内置 `node.exe`。

> 免责声明：本项目通过非官方接口连接第三方音乐服务，仅供个人学习与技术研究使用。请遵守所在地区法律法规、相关平台服务条款与音乐版权要求。

## 许可证

MIT
