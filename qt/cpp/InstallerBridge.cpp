#include "InstallerBridge.h"

#include <QCoreApplication>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QMetaObject>
#include <QSettings>
#include <QStandardPaths>
#include <QStorageInfo>

#include <algorithm>
#include <cmath>

namespace {
constexpr qint64 kRequiredBytes = 250LL * 1024LL * 1024LL; // ~250 MB safety headroom

QString formatByteSize(qint64 bytes)
{
    if (bytes <= 0) return QStringLiteral("0 MB");
    const double gb = double(bytes) / (1024.0 * 1024.0 * 1024.0);
    if (gb >= 1.0) return QStringLiteral("%1 GB").arg(gb, 0, 'f', 1);
    const double mb = double(bytes) / (1024.0 * 1024.0);
    return QStringLiteral("%1 MB").arg(mb, 0, 'f', 0);
}

QString resolveExistingRoot(const QString &path)
{
    QDir dir(path);
    while (!dir.exists()) {
        if (!dir.cdUp()) break;
    }
    return dir.absolutePath();
}

bool shouldSkipInstallerRuntimeEntry(const QString &relPath)
{
    const QString lower = relPath.toLower();
    if (lower == QStringLiteral("betamusicinstaller.exe")) return true;
    if (lower == QStringLiteral("installer_ui") || lower.startsWith(QStringLiteral("installer_ui/"))) return true;
    if (lower.startsWith(QStringLiteral("nsis")) || lower.endsWith(QStringLiteral(".tmp"))) return true;
    return false;
}
} // namespace

InstallerBridge::InstallerBridge(const QString &setupExePath,
                                 const QString &runtimeDirPath,
                                 const QString &version,
                                 const QString &defaultInstallDir,
                                 QObject *parent)
    : QObject(parent)
    , m_setupExePath(setupExePath)
    , m_runtimeDirPath(runtimeDirPath)
    , m_version(version.isEmpty() ? QStringLiteral(BETA_APP_VERSION) : version)
{
    QString initialDir = defaultInstallDir;
#ifdef Q_OS_WIN
    QSettings reg(QStringLiteral("HKEY_CURRENT_USER\\Software\\BetaMusicPlayer"), QSettings::NativeFormat);
    const QString existing = reg.value(QStringLiteral("InstallDir")).toString().trimmed();
    if (!existing.isEmpty()) initialDir = existing;
#endif
    if (initialDir.isEmpty()) {
        const QString localAppData = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
        initialDir = QDir(localAppData).filePath(QStringLiteral("Programs/Beta Music Player"));
    }
    m_installDir = QDir::toNativeSeparators(QDir::cleanPath(initialDir));
    refreshTargetInfo();

    m_pollTimer.setInterval(65);
    connect(&m_pollTimer, &QTimer::timeout, this, [this] {
        if (m_setupExePath.isEmpty()) {
            runDemoInstallStep();
        } else {
            pollExtractProgress();
        }
    });
}

InstallerBridge::~InstallerBridge()
{
    m_cancelRequested.store(true);
    m_pollTimer.stop();
    if (m_copyThread.joinable()) m_copyThread.join();
    if (m_extractProcess) {
        if (m_extractProcess->state() != QProcess::NotRunning) {
            m_extractProcess->kill();
            m_extractProcess->waitForFinished(2000);
        }
        m_extractProcess->deleteLater();
        m_extractProcess = nullptr;
    }
    if (!m_progressFilePath.isEmpty()) {
        QFile::remove(m_progressFilePath);
    }
}

void InstallerBridge::setWindow(QWindow *window)
{
    m_window = window;
}

void InstallerBridge::setInstallDir(const QString &dir)
{
    const QString cleaned = QDir::toNativeSeparators(QDir::cleanPath(dir.trimmed()));
    if (cleaned.isEmpty() || cleaned == m_installDir) return;
    m_installDir = cleaned;
    refreshTargetInfo();
    emit installDirChanged();
}

void InstallerBridge::setCreateDesktopShortcut(bool enabled)
{
    if (m_createDesktopShortcut == enabled) return;
    m_createDesktopShortcut = enabled;
    emit optionsChanged();
}

void InstallerBridge::setCreateStartMenuShortcut(bool enabled)
{
    if (m_createStartMenuShortcut == enabled) return;
    m_createStartMenuShortcut = enabled;
    emit optionsChanged();
}

void InstallerBridge::setLaunchAfterInstall(bool enabled)
{
    if (m_launchAfterInstall == enabled) return;
    m_launchAfterInstall = enabled;
    emit optionsChanged();
}

void InstallerBridge::refreshTargetInfo()
{
    m_isUpgrade = QFileInfo::exists(QDir(m_installDir).filePath(QStringLiteral("BetaMusicPlayer.exe")));
    const QStorageInfo storage(resolveExistingRoot(m_installDir));
    if (storage.isValid() && storage.isReady()) {
        const qint64 avail = storage.bytesAvailable();
        m_hasEnoughSpace = avail >= kRequiredBytes;
        m_availableSpaceText = QStringLiteral("可用空间 %1 · 预计需要 215 MB").arg(formatByteSize(avail));
    } else {
        m_hasEnoughSpace = true;
        m_availableSpaceText = QStringLiteral("预计需要 215 MB 磁盘空间");
    }
}

void InstallerBridge::browseInstallDir()
{
    if (m_installing) return;
    const QString startDir = resolveExistingRoot(m_installDir);
    const QString picked = QFileDialog::getExistingDirectory(
        nullptr, QStringLiteral("选择 Beta Music Player 安装位置"), startDir);
    if (picked.isEmpty()) return;

    QDir dir(picked);
    QString finalPath = dir.absolutePath();
    if (!dir.dirName().contains(QStringLiteral("Beta"), Qt::CaseInsensitive)) {
        finalPath = dir.filePath(QStringLiteral("Beta Music Player"));
    }
    setInstallDir(finalPath);
}

void InstallerBridge::setProgressState(double value, int stage, const QString &status, const QString &detail)
{
    m_progress = std::clamp(value, 0.0, 1.0);
    m_currentStage = stage;
    m_statusText = status;
    m_currentDetail = detail;
    emit progressChanged();
}

void InstallerBridge::failInstall(const QString &message)
{
    m_pollTimer.stop();
    m_installing = false;
    m_finished = false;
    m_hasError = true;
    m_errorMessage = message;
    m_statusText = QStringLiteral("安装未能完成");
    m_currentDetail = message;
    emit progressChanged();
    emit stateChanged();
}

void InstallerBridge::startInstall()
{
    if (m_installing || m_finished) return;
    if (!m_hasEnoughSpace) {
        failInstall(QStringLiteral("目标磁盘空间不足，请至少保留 250 MB 可用空间。"));
        return;
    }

    m_installing = true;
    m_finished = false;
    m_hasError = false;
    m_errorMessage.clear();
    emit stateChanged();

    setProgressState(0.03, 0, QStringLiteral("正在准备安装环境…"), QStringLiteral("检查目标目录与旧版进程"));

    if (m_setupExePath.isEmpty()) {
        // Standalone UI preview mode when launched directly from build directory.
        m_pollTimer.start();
        return;
    }

    if (m_copyThread.joinable()) m_copyThread.join();
    m_cancelRequested.store(false);
    m_copyThread = std::thread([this] { runRuntimeCopyWorker(); });
}

void InstallerBridge::runRuntimeCopyWorker()
{
#ifdef Q_OS_WIN
    // Gracefully terminate any running BetaMusicPlayer instance so DLLs can be updated cleanly.
    QProcess::execute(QStringLiteral("taskkill.exe"),
                      {QStringLiteral("/F"), QStringLiteral("/IM"), QStringLiteral("BetaMusicPlayer.exe")});
    QProcess::execute(QStringLiteral("taskkill.exe"),
                      {QStringLiteral("/F"), QStringLiteral("/IM"), QStringLiteral("BetaMusicPlayerCpp.exe")});
#endif

    QDir targetDir(m_installDir);
    if (!targetDir.exists() && !targetDir.mkpath(QStringLiteral("."))) {
        QMetaObject::invokeMethod(this, [this] {
            failInstall(QStringLiteral("无法创建安装目录，请检查目录权限或更换路径。"));
        }, Qt::QueuedConnection);
        return;
    }

    // Collect shared Qt runtime files already extracted in m_runtimeDirPath.
    QStringList relFiles;
    if (!m_runtimeDirPath.isEmpty() && QDir(m_runtimeDirPath).exists()) {
        QDir runtimeDir(m_runtimeDirPath);
        QDirIterator it(m_runtimeDirPath, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString absPath = it.next();
            const QString relPath = runtimeDir.relativeFilePath(absPath);
            if (!shouldSkipInstallerRuntimeEntry(relPath)) {
                relFiles.append(relPath);
            }
        }
    }

    const int total = std::max(1, int(relFiles.size()));
    for (int i = 0; i < relFiles.size(); ++i) {
        if (m_cancelRequested.load()) return;
        const QString &relPath = relFiles.at(i);
        const QString srcPath = QDir(m_runtimeDirPath).filePath(relPath);
        const QString dstPath = targetDir.filePath(relPath);

        const QFileInfo dstInfo(dstPath);
        if (!dstInfo.dir().exists()) {
            dstInfo.dir().mkpath(QStringLiteral("."));
        }
        if (QFile::exists(dstPath)) {
            QFile::setPermissions(dstPath, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
            QFile::remove(dstPath);
        }
        if (!QFile::copy(srcPath, dstPath)) {
            const QString failedFile = relPath;
            QMetaObject::invokeMethod(this, [this, failedFile] {
                failInstall(QStringLiteral("写入核心运行库失败：%1（请关闭占用该目录的程序后重试）").arg(failedFile));
            }, Qt::QueuedConnection);
            return;
        }

        if (i % 4 == 0 || i + 1 == relFiles.size()) {
            const double p = 0.08 + 0.22 * (double(i + 1) / double(total));
            const QString detail = relPath;
            QMetaObject::invokeMethod(this, [this, p, detail] {
                setProgressState(p, 1, QStringLiteral("正在部署界面渲染与系统运行库…"), detail);
            }, Qt::QueuedConnection);
        }
    }

    QMetaObject::invokeMethod(this, [this] {
        launchPayloadExtractor();
    }, Qt::QueuedConnection);
}

void InstallerBridge::launchPayloadExtractor()
{
    if (m_cancelRequested.load()) return;
    setProgressState(0.32, 2, QStringLiteral("正在解压主程序与双平台音乐服务…"),
                     QStringLiteral("解压 BetaMusicPlayer.exe 与音频引擎"));

    m_progressFilePath = QDir::temp().filePath(
        QStringLiteral("beta_music_install_%1.progress").arg(QCoreApplication::applicationPid()));
    QFile::remove(m_progressFilePath);

    if (m_extractProcess) {
        m_extractProcess->deleteLater();
        m_extractProcess = nullptr;
    }
    m_extractProcess = new QProcess(this);
    m_extractProcess->setProgram(m_setupExePath);

#ifdef Q_OS_WIN
    // NSIS requires /D=<path> to be the final argument with NO surrounding quotes.
    const QString nativeArgs = QStringLiteral("/EXTRACT /DESKTOP=%1 /STARTMENU=%2 /PROGRESS=\"%3\" /D=%4")
        .arg(m_createDesktopShortcut ? 1 : 0)
        .arg(m_createStartMenuShortcut ? 1 : 0)
        .arg(QDir::toNativeSeparators(m_progressFilePath))
        .arg(QDir::toNativeSeparators(m_installDir));
    m_extractProcess->setNativeArguments(nativeArgs);
#else
    m_extractProcess->setArguments({
        QStringLiteral("/EXTRACT"),
        QStringLiteral("/DESKTOP=%1").arg(m_createDesktopShortcut ? 1 : 0),
        QStringLiteral("/STARTMENU=%1").arg(m_createStartMenuShortcut ? 1 : 0),
        QStringLiteral("/PROGRESS=%1").arg(m_progressFilePath),
        QStringLiteral("/D=%1").arg(m_installDir)
    });
#endif

    connect(m_extractProcess, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        failInstall(QStringLiteral("启动安装包解压进程失败，请尝试重新运行安装程序。"));
    });
    connect(m_extractProcess, qOverload<int, QProcess::ExitStatus>(&QProcess::finished),
            this, &InstallerBridge::onExtractorFinished);

    m_extractProcess->start();
    m_pollTimer.start();
}

void InstallerBridge::pollExtractProgress()
{
    QString latestStage;
    if (!m_progressFilePath.isEmpty()) {
        QFile f(m_progressFilePath);
        if (f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            const QString content = QString::fromUtf8(f.readAll()).trimmed();
            const QStringList lines = content.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            if (!lines.isEmpty()) latestStage = lines.last().trimmed();
        }
    }

    double targetCeiling = 0.52;
    int stage = 2;
    QString status = QStringLiteral("正在解压主程序与音频解码组件…");
    QString detail = QStringLiteral("正在写入 BetaMusicPlayer.exe 与 QML 界面模块");

    if (latestStage == QStringLiteral("STAGE:APP")) {
        targetCeiling = 0.56;
        stage = 2;
        status = QStringLiteral("正在部署主程序与界面资源…");
        detail = QStringLiteral("BetaMusicPlayer.exe · 流体着色器 · 逐字歌词模块");
    } else if (latestStage == QStringLiteral("STAGE:NODE")) {
        targetCeiling = 0.78;
        stage = 2;
        status = QStringLiteral("正在部署本地音乐解析引擎…");
        detail = QStringLiteral("Node.js 独立回环运行时");
    } else if (latestStage == QStringLiteral("STAGE:MODULES")) {
        targetCeiling = 0.90;
        stage = 2;
        status = QStringLiteral("正在配置网易云与 QQ 音乐接口组件…");
        detail = QStringLiteral("本地服务依赖与 Cookie 转发补丁");
    } else if (latestStage == QStringLiteral("STAGE:SHORTCUTS")) {
        targetCeiling = 0.97;
        stage = 3;
        status = QStringLiteral("正在创建快捷方式与卸载注册信息…");
        detail = QStringLiteral("写入开始菜单、桌面快捷方式与控制面板项");
    } else if (latestStage == QStringLiteral("STAGE:DONE")) {
        targetCeiling = 0.99;
        stage = 3;
        status = QStringLiteral("正在校验安装完整性…");
        detail = QStringLiteral("即将完成");
    }

    const double nextProgress = m_progress < targetCeiling
        ? std::min(targetCeiling, m_progress + std::max(0.004, (targetCeiling - m_progress) * 0.08))
        : m_progress;
    setProgressState(nextProgress, stage, status, detail);
}

void InstallerBridge::onExtractorFinished(int exitCode, QProcess::ExitStatus exitStatus)
{
    m_pollTimer.stop();
    if (!m_progressFilePath.isEmpty()) {
        QFile::remove(m_progressFilePath);
    }

    if (exitStatus != QProcess::NormalExit || exitCode != 0) {
        failInstall(QStringLiteral("安装包解压过程异常退出（错误码 %1），请检查磁盘空间或关闭杀毒软件拦截后重试。").arg(exitCode));
        return;
    }

    const QString installedExe = QDir(m_installDir).filePath(QStringLiteral("BetaMusicPlayer.exe"));
    if (!QFileInfo::exists(installedExe)) {
        failInstall(QStringLiteral("未在目标目录检测到主程序文件，安装未能完成。"));
        return;
    }

    m_installing = false;
    m_finished = true;
    m_hasError = false;
    setProgressState(1.0, 4, QStringLiteral("安装完成"), QStringLiteral("Beta Music Player 已就绪"));
    emit stateChanged();
}

void InstallerBridge::runDemoInstallStep()
{
    const double next = std::min(1.0, m_progress + 0.025);
    if (next < 0.28) {
        setProgressState(next, 1, QStringLiteral("正在部署界面渲染与系统运行库…"), QStringLiteral("Qt6Quick.dll · 流体渲染引擎"));
    } else if (next < 0.72) {
        setProgressState(next, 2, QStringLiteral("正在解压主程序与双平台音乐服务…"), QStringLiteral("BetaMusicPlayer.exe · 3D 环绕音引擎"));
    } else if (next < 0.98) {
        setProgressState(next, 3, QStringLiteral("正在创建快捷方式与卸载注册信息…"), QStringLiteral("写入桌面快捷方式与系统应用目录"));
    } else {
        m_pollTimer.stop();
        m_installing = false;
        m_finished = true;
        setProgressState(1.0, 4, QStringLiteral("安装完成"), QStringLiteral("Beta Music Player 已就绪"));
        emit stateChanged();
    }
}

void InstallerBridge::launchInstalledAppAndQuit()
{
    const QString exePath = QDir(m_installDir).filePath(QStringLiteral("BetaMusicPlayer.exe"));
    if (QFileInfo::exists(exePath)) {
        QProcess::startDetached(exePath, {}, m_installDir);
    }
    QCoreApplication::quit();
}

void InstallerBridge::finishAndQuit()
{
    if (m_finished && m_launchAfterInstall) {
        launchInstalledAppAndQuit();
        return;
    }
    QCoreApplication::quit();
}

void InstallerBridge::minimizeWindow()
{
    if (m_window) m_window->showMinimized();
}

void InstallerBridge::closeWindow()
{
    if (m_installing) return;
    QCoreApplication::quit();
}

void InstallerBridge::startWindowDrag()
{
    if (m_window) m_window->startSystemMove();
}
