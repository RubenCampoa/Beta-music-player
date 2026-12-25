import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: root
    readonly property var tc: bridge.themeColors
    readonly property color glassDivider: bridge.darkMode ? "#0dffffff" : "#0b000000"
    background: null
    padding: 0
    clip: true; contentWidth: availableWidth; contentHeight: changelogColumn.y + changelogColumn.implicitHeight + 116; bottomPadding: 0
    onVisibleChanged: if (visible) contentY = 0
    ScrollBar.vertical: AppScrollBar {}
    SmoothWheel { flickable: root.contentItem }
    ColumnLayout {
        id: changelogColumn
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.availableWidth - 56, 1100)
        y: 72
        spacing: 24
        RowLayout {
            Layout.fillWidth: true; Layout.preferredHeight: 72; spacing: 12
            AppIcon { name: "history"; color: "#ff2d55"; width: 32; height: 32 }
            ColumnLayout { spacing: 3; Text { text: "更新日志"; color: root.tc.textPrimary; font.pixelSize: 30; font.weight: Font.ExtraBold } Text { text: "查看 Beta Music Player 版本演进与新功能记录"; color: root.tc.textMuted; font.pixelSize: 13 } }
            Item { Layout.fillWidth: true }
            Rectangle {
                Layout.preferredWidth: Math.max(140, versionPillRow.implicitWidth + 24); height: 28; radius: 14; color: "#15ff2d55"; border.color: "#40ff2d55"
                RowLayout { id: versionPillRow; anchors.centerIn: parent; spacing: 6; AppIcon { name: "disc"; color: "#ff2d55"; width: 13; height: 13 } Text { text: "当前版本 v" + appVersion; color: "#ff2d55"; font.pixelSize: 10; font.bold: true } }
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: root.tc.divider; Layout.topMargin: -34 }

        VersionCard {
            Layout.topMargin: -15
            latest: true; version: "v2.0.0"; date: "2026-12-25"
            summary: "全界面视觉重构与深度页面换新：毛玻璃悬浮播控、封面静态氛围底图、深浅双主题与六大核心功能全面上线"
            items: [
                "【全面页面换新·毛玻璃悬浮播控与顶部渐进模糊】底部播放栏重构为 56px 过采样高斯毛玻璃悬浮胶囊，搭配 Apple Music 风格无边框实心播控按钮；移除标题栏冗余 Logo，页面滚动至顶部通过 68px GPU 渐进模糊自然隐入，视觉通透轻盈。",
                "【封面取色静态氛围背景与深浅双主题】播放音乐时应用背景自动从专辑封面提取柔和模糊静态底图并 850ms 平滑交叉渐变，未播放时回归纯净中性底色；全新上线中性碳灰深色模式与跟随系统明暗，同步适配 Windows 标题栏与全站薄建筑玻璃卡片。",
                "【全局视觉统一与零锯齿抗锯齿】网易云与 QQ 音乐主按钮统一为 #fa2d48 品牌红，收藏心形统一为圆润 SVG 图标；头像与封面全面接入亚像素解析 SDF 裁剪着色器，彻底消除圆角边缘锯齿。",
                "【侧边栏、偏好设置与安装向导全面焕新】精简侧边栏导航层级；偏好设置改用清爽单层布局与横向滑块标签页（播放/音效/外观/歌词/账号/通用）方向切页动效、原生实心白钮开关；安装引导界面同步统一为主程序深浅双主题风格。",
                "【搜索页、歌单页升级与纯净桌面歌词】搜索页重构为整页平滑滚动，新增单曲/歌手/专辑/歌单分类页签并支持直达歌手与专辑完整曲目页（突破 50 首上限，有多少首完整加载多少首）；搜索与歌单页右下角均提供一键置顶悬浮球，进入歌单时顶部搜索自动变为歌单内实时检索；桌面歌词取消厚重底框，仅保留纯粹悬浮歌词与悬停迷你控制条。",
                "【细腻微交互与 60fps 切页优化】新增三柱动态音频指示条、侧边栏丝滑滑行选中胶囊、进度条悬停时间浮标、macOS 极细自动隐藏滚动条与弹性 Toast；半分辨率离屏毛玻璃 FBO 叠加隐藏页快照隔离，快速连切主页/浏览/搜索零卡顿零闪烁。",
                "【10 段均衡器与切歌淡入淡出】独立音频线程新增 10 段峰值 Biquad 均衡器（8 套预设 + 0.5dB 精调，推子顺滑不抽动）与 0~8000ms 等功率淡入淡出（Crossfade）。",
                "【跨平台灰歌自动补全】遇到无版权灰歌或 30 秒试听受限曲目时，自动在网易云与 QQ 音乐之间智能匹配音源并无缝补全播放。",
                "【最近播放历史与听歌统计】自动记录最近 200 首听歌历史，全新听歌统计页面展示累计时长、Top 10 单曲、Top 6 歌手与近 7 日听歌趋势图。",
                "【通透毛玻璃歌词分享卡片】全屏歌词支持勾选多句歌词，在通透毛玻璃双栏弹窗内实时预览并一键导出「通透毛玻璃 / 封面画报 / 极简暗调」三套 1080p 高清卡片，预览与导出 1:1 一致；同步完成无用代码清扫与播放控制统一去重。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.1.1"; date: "2026-12-18"
            summary: "液态玻璃海浪歌词、双平台云端收藏、独立动画安装向导与冷启动播放稳定性修复"
            items: [
                "【液态玻璃海浪歌词与果冻回弹】重构全屏歌词动画引擎，引入 VSync 锁帧二阶欠阻尼弹簧物理（逐行波浪错峰、保留连切惯性与柔和果冻回弹，激活行锚定视口 42%）；新增单 Pass GPU 着色器实现从左往右柔边海浪覆盖与磨砂玻璃景深质感，消除切行掉帧，并修复前奏三点偶发与首行歌词重叠及 QRC/YRC 首行标题过滤。",
                "【歌词大延迟校准与时钟同步】音频引擎实时将播放时钟与 Windows Media Foundation 解码帧时间戳对齐，消除拖动或 VBR 流导致的漂移；支持解析 LRC/QRC/YRC 内置 [offset:ms] 标签；校准范围扩充至 ±60 秒，新增 -5s/-0.5s/+0.5s/+5s 快捷步进、单曲自动记忆与右键任意歌词句一键对齐当前歌声。",
                "【全屏覆盖沉浸交互与流体平滑】全屏覆盖后顶部按钮栏自动柔和隐藏，光标移至屏幕顶部区域即平滑滑落显现；流体背景改用 FrameAnimation 连续单调计时，彻底消除长时间播放后循环重启导致的画面顿挫。",
                "【双平台云端收藏与启动自动刷新】打通网易云与 QQ 音乐双平台云端收藏/取消收藏（对接 QQ「我喜欢」云端写入接口），歌单页、搜索页与浏览页全面补齐红心收藏入口；每次打开客户端及托盘长时唤醒自动静默刷新双平台最新昵称、头像、VIP 状态、歌单与云端喜欢列表。",
                "【播放音质修复与即时重载】修复下一曲预加载强制降级 128K 的问题，QQ 音乐无损模式支持 flac → 320 → 128 → m4a 自动择优并携带 mediaId；切换音质时保留当前播放进度无缝重载，设置页实时展示当前实际播放音质。",
                "【网易云音源与播放链路修复】修复网易云 /song/url/v1 因上游 xeapi 返回 404 导致无法播放的问题（侧车改用稳定 weapi 并附 /song/url 兜底）；修复 SpatialAudioPlayer 起播竞态、首帧解码失败误跳曲与音频输出设备热切换，并在播放失败时自动按音质降级重试。",
                "【冷启动无法播放彻底修复】将内置音乐服务冷启动与健康检查超时上限放宽至 25.5 秒并监听双服务就绪信号，解决隔段时间冷启动误杀 node.exe 导致无法播放的问题；新增侧车异常防护、崩溃自动退避重启、服务恢复期播放请求暂存自动起播与托盘唤醒自检。",
                "【独立图形化动画安装向导】全新打造与主程序视觉统一的原生 Qt 6 动画安装程序（欢迎页声波光环、自定义路径与空间校验、旋转唱片进度页、完成页粒子动效及旧版一键覆盖升级），双阶段固实压缩保持轻量体积。",
                "【浏览页与关于页优化】浏览页改为轻盈浅色编辑风格并修复热门单曲封面与播放曲目不一致的问题；修复关于页 GitHub 按钮右对齐并更新开发者头像。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.1.0-beta"; date: "2026-12-11"
            warningNotice: "历史测试版，引入独立线程环绕音/双声道 DSP 引擎与全新动态桌面歌词。"
            summary: "全新动态桌面歌词、实时环绕音/双声道引擎与 QQ 音乐体验深度修复"
            items: [
                "【环绕音与双声道播放】新增基于 Windows Media Foundation 与独立高优先级音频线程（TimeCritical）的实时立体声 DSP 引擎（SpatialAudioPlayer），支持播放中零中断切换「原声双声道 / 宽广双声道 / 3D 环绕音 / 8D 动态环绕」4 种模式与左右声道平衡滑块，并彻底消除切页音频卡顿。",
                "【重构桌面悬浮歌词】全新现代无框纯悬浮设计（悬停淡入封面随色毛玻璃胶囊与控制栏，支持一键切换常驻胶囊）；接入 60fps 逐字卡拉 OK 扫光与波浪微抬动画、双缓冲弹性切行过渡、前奏三点倒计时、5 套主题色（含封面随色）及托盘菜单快捷解锁。",
                "【流体背景真实封面取色】重写封面主色调提取算法（3D 色块直方图 + 饱和度加权聚类），优先秒读本地缓存并防快速切歌串色；优化着色器暗底联动与 1400ms InOutCubic 平滑切歌过渡。",
                "【默认歌词延时补偿】全屏逐字歌词、前奏倒计时与桌面歌词统一加入默认 +250ms 提前补偿，大幅降低默认歌词延后感，单曲微调滑块仍以 0ms 为基准自由调整。",
                "【QQ 音乐歌单与首页修复】补全 QQ 侧车 /user/getUserLikedSongs 与 /getSongListDetail 的 Cookie 透传、修复收藏歌单 cdlist 解析与 c6.y.qq.com 加速，启动后自动静默同步「我喜欢」及歌单；修复「我喜欢」封面被默认粉心占位图覆盖的问题。",
                "【QQ 首页推荐与切页恢复】QQ 首页「今日为你精选」改为拉取官方新歌精选（/getNewSongs），解决此前回退搜索导致满屏同名翻唱的问题；切回「现在就听」自动恢复首页推荐，不再残留已打开歌单。",
                "【界面与交互打磨】修复搜索页按钮未靠右对齐、表头双层半透明灰条重叠、搜索框中文输入法打字占位符重叠及登录弹窗顶部胶囊错位；全应用统一接入平滑惯性滚轮滚动。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.9"; date: "2026-08-21"
            summary: "Qt 原生版正式发布与双平台稳定性升级"
            items: [
                "【Qt 原生版】完成 Qt 6 / QML / C++ 迁移，删除 Electron/React 运行时，构建与发布全面统一。",
                "【平台精简】完整移除酷狗概念版模式和登录，仅保留网易云音乐与 QQ 音乐。",
                "【登录与 VIP】轻量 WebView2 登录自动捕获 Cookie，账号页显示 VIP 类型/等级/到期时间，修复会员仍只能听 30 秒。",
                "【播放稳定性】增加音源缓存、下一曲预取、鉴权重试与不可播/VIP 曲目自动跳过，减少切歌延迟和无声停顿。",
                "【平台切换】网易云与 QQ 独立缓存首页、歌单和账号状态，切换后即时回显并静默刷新。",
                "【歌词兼容】完善 YRC/QRC/LRC 解析与 QQ 翻译，修复偶发只显示一行、长句换行和逐字高光丢失。",
                "【全屏歌词】优化非线性海浪切行、光晕和行距；纯歌词/双栏改为立即切换，消除闪现、抖动与斜向阶梯。",
                "【界面修复】修复歌单点歌后回到顶部，改善列表、播放页和叠放封面的圆角抗锯齿。",
                "【性能与打包】限制屏外歌词动画与效果节点，优化流体背景/内存/缓存；新安装包集成 Qt、WebView2、Node.js 与 MSVC 运行库。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.8-Beta"; date: "2026-08-15"
            warningNotice: "目前版本是 Beta 测试版本，支持网易云音乐与 QQ 音乐。"
            summary: "逐字歌词性能与双平台体验增强"
            items: [
                "【逐字歌词性能】逐字波浪组件 memo 化，慢歌长句每帧仅更新正在唱的一个字，逐字点亮流畅不卡顿。",
                "【歌词时间轴】直连音频实时媒体时钟并做指数平滑，消除慢歌逐字抖动与时间外推漂移。",
                "【高亮增强】激活歌词光晕更亮一档（逐字与非逐字），随点亮进度平滑淡入。",
                "【前奏倒计时】三个圆点覆盖网易云与 QQ 模式，消失时机锚定真实开唱时间；QQ 歌词元数据过滤升级（标题/词曲行，兼容全角连字符、括号副标题与 [ti:] 前置 meta）。",
                "【歌词切换时间微调】全屏歌词音量条下方新增滑块，按每首歌独立调整歌词行切换偏移（-2000ms ~ +2000ms），播放下一首自动恢复默认 0ms。",
                "【窗口行为】移除自定义最小化/恢复动画，回归 Windows 系统默认窗口动画。",
                "【检查更新】修复版本比较逻辑（旧标签不再误报新版本）、版本号统一读取、区分 API 限流与网络失败、启动检查 6 小时节流。",
                "【设置】「性能与卡顿优化建议」更新并新增「一键设置」，一键仅开启流体背景并关闭全部歌词动效。",
                "【逐字歌词】新增网易云逐字歌词（YRC）支持，行级联动海浪式非线性果冻动画，唱到哪亮到哪、快歌不闪现，字渐亮缓出收敛、发光平滑渐入。",
                "【安全加固】恢复 webSecurity 与窗口沙箱、注入内容安全策略（CSP）、app-audio 本地音频协议白名单校验、本地 API 仅绑定 127.0.0.1、修复端口占用崩溃与本地音乐加载链路。",
                "【QQ 音乐识别修复】VIP 判定改为以“播放受限”为准（安和桥等高品质付费歌曲不再误标 VIP），榜单接入权威付费信息校验，严格匹配防同名翻唱/DJ 版错配。",
                "【播放修复】修复内容安全策略误拦截 http 音源导致的“音源播放失败”，QQ 封面跨域注入修复流体背景取色。",
                "【进度条交互】播放进度条支持拖拽滑动（拖动实时预览、松手定位），修复拖动不跟手与卡顿。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.7"; date: "2026-08-06"
            summary: "QQ 音乐深度集成与播放性能重构"
            items: [
                "【QQ音乐深度集成】彻底修复 QQ 音乐模式下登录界面与提示错乱，支持双平台独立 Web 窗口登录与凭证绑定。",
                "【QQ音乐封面修复】修复 QQ 音乐 API 封面错乱与加载破损问题，支持全零 albummid 自动降级与全局图片加载容错。",
                "【榜单与歌单优化】修复 QQ 音乐推荐歌单曲目重复缺陷，实现巅峰热歌榜、飙升榜、新歌榜权威榜单独立映射。",
                "【播放性能重构】重构切歌与音源派发机制，取消空音源打断，实现单次原子化状态更新，彻底解决需手动暂停再播放问题。",
                "【音源歌词解耦】歌词拉取改为后台静默非阻塞加载，加入播放器 onStalled / onWaiting 智能恢复机制。",
                "【底栏收藏实时同步】修复底栏爱心收藏状态延迟缺陷，补充状态监听与多平台曲目 ID 规范匹配，实现秒级红心切换。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.6"; date: "2026-08-06"
            summary: "界面动效优化与首页推荐交互"
            items: [
                "修复浅色主题下播放器进度条与拖动圆点对比度不足、几乎不可见的问题。",
                "重做全屏歌词液态背景，加入实时流动的液体光团与高光带，不再只是封面放大模糊。",
                "升级歌词切换为非线性果冻缓动，并优化歌词滚动弹簧效果，减少切换顿挫。",
                "增加主窗口、最大化/还原、最小化及全屏进出过渡动画，恢复全屏前的窗口尺寸。",
                "优化窗口圆角、半透明毛玻璃和全屏歌词交互状态，提升整体视觉一致性。",
                "修复首页推荐偶尔播放预制歌曲的问题，“查看全部”现在会正确进入每日推荐歌单。",
                "首页推荐封面新增悬停交互和点击播放，搜索历史下拉层恢复不透明并支持完整点击操作。",
                "登录弹窗隐藏底部播放栏，统一 Beta Music Player 应用名称、图标和 Windows 打包身份。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.5"; date: "2026-08-02"
            summary: "纯歌词全屏模式与网易云 VIP 播放修复"
            items: [
                "新增纯歌词全屏模式与经典双栏歌词模式切换。",
                "桌面歌词支持长歌词自动横向滚动显示。",
                "优化网易云 VIP 音源鉴权、解析、缓存与播放启动速度。",
                "修复 VIP 音源解析失败停留在 0:00、Cookie 外发和音频切换卡顿问题。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.4"; date: "2026-07-24"
            summary: "独立桌面歌词、全屏覆盖与音量平滑渐变"
            items: [
                "【网易云同款独立桌面歌词】新增独立透明置顶桌面歌词窗口，支持随屏幕自由拖拽、快捷锁定（鼠标穿透）与一键解封播控；内置 6 组炫彩/霓虹渐变配色，一键切换并持久化。",
                "【全屏歌词窗口全屏覆盖】全屏歌词顶部新增【全屏覆盖/取消全屏覆盖】按钮，界面按钮与系统窗口状态实时双向同步。",
                "【音频播控平滑淡入淡出】播放、暂停及切歌引入余弦曲线音量渐变，旧歌柔和渐隐、新歌平滑渐现，告别生硬爆音。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.3"; date: "2026-07-24"
            summary: "歌单无上限加载与元数据清洗"
            items: [
                "【歌单歌曲无上限全量加载】突破歌单单页 50 首限制，多页自动循环拉取，无上限全量载入并完整展示。",
                "【元数据空字符清洗】修复歌曲名/歌手/专辑末尾异常多出数字“0”的问题，剔除 Null 字符与转义异常。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.1"; date: "2026-07-23"
            summary: "本地 ID3 解析、系统托盘与浏览视图"
            items: [
                "【本地音乐 ID3 解析】导入 MP3/FLAC 自动识别歌曲名、歌手、专辑名及封面，告别“未知歌手”与占位封面。",
                "【系统托盘后台常驻】关闭主窗口自动最小化至系统托盘，右键托盘一键显示/播放/切歌/退出。",
                "【「浏览」探索视图】解耦“现在就听”与“浏览”，打造热歌榜、飙升榜、新歌榜、原创榜、ACG 榜、欧美榜及热门曲风标签。"
            ]
        }

        VersionCard {
            latest: false; version: "v1.0.0"; date: "2026-07-23"
            summary: "初始正式版发布"
            items: [
                "响应式流体光斑背景与毛玻璃高斯模糊面板。",
                "全景双行歌词平滑滚动、歌词发光与阶梯景深模糊效果。",
                "网易云音乐扫码登录、同步个人歌单与喜欢列表。",
                "本地音频文件拖拽播放与 IndexedDB 本地资料库管理。"
            ]
        }
    }

    component VersionCard: Item {
        id: card
        property bool latest: false
        property string version: ""
        property string date: ""
        property string warningNotice: ""
        property string summary: ""
        property var items: []
        Layout.fillWidth: true
        Layout.preferredHeight: cardContent.implicitHeight + 44

        GlassSurface {
            anchors.fill: parent
            radius: 15
            variant: "card"
        }

        ColumnLayout {
            id: cardContent
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 22
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Text { text: card.version; color: root.tc.textTitle; font.pixelSize: 22; font.bold: true }
                Rectangle { visible: card.latest; width: 58; height: 22; radius: 11; color: "#ff2d55"; Text { anchors.centerIn: parent; text: "最新版本"; color: "white"; font.pixelSize: 9; font.bold: true } }
                Item { Layout.fillWidth: true }
                Text { text: card.date; color: "#929aa7"; font.pixelSize: 10; font.family: "Consolas" }
            }

            Rectangle {
                visible: !!card.warningNotice
                Layout.fillWidth: true
                Layout.preferredHeight: warnRow.implicitHeight + 20
                radius: 10
                color: bridge.darkMode ? "#22f59e0b" : "#fffbeb"
                border.color: bridge.darkMode ? "#44f59e0b" : "#fde68a"
                border.width: 1

                RowLayout {
                    id: warnRow
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10
                    AppIcon {
                        name: "info"
                        color: "#d97706"
                        width: 14
                        height: 14
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 2
                    }
                    Text {
                        Layout.fillWidth: true
                        text: card.warningNotice
                        color: bridge.darkMode ? "#fcd34d" : "#92400e"
                        font.pixelSize: 11
                        font.bold: true
                        wrapMode: Text.WordWrap
                        lineHeight: 1.4
                    }
                }
            }

            Text { Layout.fillWidth: true; text: card.summary; color: root.tc.textBody; font.pixelSize: 12; font.weight: Font.DemiBold; wrapMode: Text.WordWrap }
            Rectangle { Layout.fillWidth: true; height: 1; color: root.glassDivider }
            Repeater {
                model: card.items
                delegate: RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text { text: "•"; color: card.latest ? "#ff2d55" : root.tc.textMuted; font.pixelSize: 13; Layout.alignment: Qt.AlignTop; Layout.topMargin: 1 }
                    Text { Layout.fillWidth: true; text: modelData; color: root.tc.textSecondary; font.pixelSize: 11; wrapMode: Text.WordWrap; lineHeight: 1.48 }
                }
            }
        }
    }
}
