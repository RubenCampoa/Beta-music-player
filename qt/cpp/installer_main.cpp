#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <QApplication>
#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QScreen>
#include <QSurfaceFormat>
#include <QTimer>
#include <QUrl>
#include <QWindow>

#include "InstallerBridge.h"
#include "WindowsFrame.h"

int main(int argc, char *argv[])
{
#ifdef Q_OS_WIN
    const QString runtimeDirectory = QFileInfo(QString::fromLocal8Bit(argv[0])).absolutePath();
    const QString bundledPlatformDirectory = QDir(runtimeDirectory).filePath(QStringLiteral("platforms"));
    if (QFileInfo::exists(QDir(bundledPlatformDirectory).filePath(QStringLiteral("qwindows.dll")))) {
        qputenv("QT_QPA_PLATFORM", QByteArrayLiteral("windows"));
        qputenv("QT_QPA_PLATFORM_PLUGIN_PATH", QDir::toNativeSeparators(bundledPlatformDirectory).toUtf8());
    }
#endif

    QSurfaceFormat format = QSurfaceFormat::defaultFormat();
    format.setSamples(0);
    format.setAlphaBufferSize(8);
    QSurfaceFormat::setDefaultFormat(format);

    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("BetaMusicInstaller"));
    app.setOrganizationName(QStringLiteral("BetaMusicPlayer"));
    app.setApplicationVersion(QStringLiteral(BETA_APP_VERSION));

    const QString exeDir = QCoreApplication::applicationDirPath();
    const QStringList iconCandidates = {
        QDir(exeDir).filePath(QStringLiteral("installer_ui/app-icon.png")),
        QDir(exeDir).filePath(QStringLiteral("app-icon.png")),
        QDir(exeDir).filePath(QStringLiteral("../../app-icon.png")),
#ifdef BETA_DEV_APP_ICON_PATH
        QStringLiteral(BETA_DEV_APP_ICON_PATH),
#endif
    };
    for (const QString &candidate : iconCandidates) {
        if (QFileInfo::exists(candidate)) {
            app.setWindowIcon(QIcon(candidate));
            break;
        }
    }

    QCommandLineParser parser;
    parser.addHelpOption();
    QCommandLineOption setupExeOpt(QStringLiteral("setup-exe"), QStringLiteral("Path to outer setup exe"), QStringLiteral("path"));
    QCommandLineOption runtimeDirOpt(QStringLiteral("runtime-dir"), QStringLiteral("Path to extracted Qt runtime"), QStringLiteral("dir"));
    QCommandLineOption versionOpt(QStringLiteral("version"), QStringLiteral("Version label"), QStringLiteral("ver"));
    QCommandLineOption defaultDirOpt(QStringLiteral("default-dir"), QStringLiteral("Default install directory"), QStringLiteral("dir"));
    QCommandLineOption selfTestOpt(QStringLiteral("self-test"), QStringLiteral("Verify QML load and exit"));
    parser.addOption(setupExeOpt);
    parser.addOption(runtimeDirOpt);
    parser.addOption(versionOpt);
    parser.addOption(defaultDirOpt);
    parser.addOption(selfTestOpt);
    parser.process(app);

    const QString setupExe = parser.value(setupExeOpt);
    const QString runtimeDir = parser.isSet(runtimeDirOpt) ? parser.value(runtimeDirOpt) : exeDir;
    const QString version = parser.isSet(versionOpt) ? parser.value(versionOpt) : QStringLiteral(BETA_APP_VERSION);
    const QString defaultDir = parser.value(defaultDirOpt);
    const bool selfTest = parser.isSet(selfTestOpt);

    InstallerBridge bridge(setupExe, runtimeDir, version, defaultDir);

    QQmlApplicationEngine engine;
    const QString bundledQml = QDir(exeDir).filePath(QStringLiteral("qml"));
    if (QDir(bundledQml).exists()) {
        engine.addImportPath(bundledQml);
    }

    engine.rootContext()->setContextProperty(QStringLiteral("installer"), &bridge);
    engine.rootContext()->setContextProperty(QStringLiteral("appVersion"), version);

    QString qmlPath;
    const QStringList qmlCandidates = {
        QDir(exeDir).filePath(QStringLiteral("installer_ui/InstallerMain.qml")),
        QDir(exeDir).filePath(QStringLiteral("../../installer_ui/InstallerMain.qml")),
#ifdef BETA_DEV_INSTALLER_QML_PATH
        QStringLiteral(BETA_DEV_INSTALLER_QML_PATH),
#endif
    };
    for (const QString &candidate : qmlCandidates) {
        if (QFileInfo::exists(candidate)) {
            qmlPath = QFileInfo(candidate).absoluteFilePath();
            break;
        }
    }

    if (qmlPath.isEmpty()) {
        return 2;
    }

    engine.load(QUrl::fromLocalFile(qmlPath));
    if (engine.rootObjects().isEmpty()) {
        return 3;
    }

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    WindowsFrame frame;
    if (window) {
        bridge.setWindow(window);
        // Center on primary screen cleanly
        if (QScreen *screen = QGuiApplication::primaryScreen()) {
            const QRect avail = screen->availableGeometry();
            window->setPosition(avail.center().x() - window->width() / 2,
                                avail.center().y() - window->height() / 2);
        }
        frame.attach(window);
        app.installNativeEventFilter(&frame);
        window->show();
        QTimer::singleShot(0, window, [&frame] { frame.applyFrameStyle(); });
    }

    if (selfTest) {
        QTimer::singleShot(600, &app, &QCoreApplication::quit);
    }

    return app.exec();
}
