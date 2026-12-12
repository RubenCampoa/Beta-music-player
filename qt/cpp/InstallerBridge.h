#pragma once

#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QString>
#include <QTimer>
#include <QWindow>

#include <atomic>
#include <thread>

class InstallerBridge final : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString appVersion READ appVersion CONSTANT)
    Q_PROPERTY(QString installDir READ installDir WRITE setInstallDir NOTIFY installDirChanged)
    Q_PROPERTY(bool isUpgrade READ isUpgrade NOTIFY installDirChanged)
    Q_PROPERTY(bool createDesktopShortcut READ createDesktopShortcut WRITE setCreateDesktopShortcut NOTIFY optionsChanged)
    Q_PROPERTY(bool createStartMenuShortcut READ createStartMenuShortcut WRITE setCreateStartMenuShortcut NOTIFY optionsChanged)
    Q_PROPERTY(bool launchAfterInstall READ launchAfterInstall WRITE setLaunchAfterInstall NOTIFY optionsChanged)
    Q_PROPERTY(bool installing READ installing NOTIFY stateChanged)
    Q_PROPERTY(bool finished READ finished NOTIFY stateChanged)
    Q_PROPERTY(bool hasError READ hasError NOTIFY stateChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY stateChanged)
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged)
    Q_PROPERTY(QString statusText READ statusText NOTIFY progressChanged)
    Q_PROPERTY(QString currentDetail READ currentDetail NOTIFY progressChanged)
    Q_PROPERTY(int currentStage READ currentStage NOTIFY progressChanged)
    Q_PROPERTY(QString availableSpaceText READ availableSpaceText NOTIFY installDirChanged)
    Q_PROPERTY(bool hasEnoughSpace READ hasEnoughSpace NOTIFY installDirChanged)

public:
    explicit InstallerBridge(const QString &setupExePath,
                             const QString &runtimeDirPath,
                             const QString &version,
                             const QString &defaultInstallDir,
                             QObject *parent = nullptr);
    ~InstallerBridge() override;

    void setWindow(QWindow *window);

    QString appVersion() const { return m_version; }
    QString installDir() const { return m_installDir; }
    void setInstallDir(const QString &dir);
    bool isUpgrade() const { return m_isUpgrade; }

    bool createDesktopShortcut() const { return m_createDesktopShortcut; }
    void setCreateDesktopShortcut(bool enabled);
    bool createStartMenuShortcut() const { return m_createStartMenuShortcut; }
    void setCreateStartMenuShortcut(bool enabled);
    bool launchAfterInstall() const { return m_launchAfterInstall; }
    void setLaunchAfterInstall(bool enabled);

    bool installing() const { return m_installing; }
    bool finished() const { return m_finished; }
    bool hasError() const { return m_hasError; }
    QString errorMessage() const { return m_errorMessage; }

    double progress() const { return m_progress; }
    QString statusText() const { return m_statusText; }
    QString currentDetail() const { return m_currentDetail; }
    int currentStage() const { return m_currentStage; }

    QString availableSpaceText() const { return m_availableSpaceText; }
    bool hasEnoughSpace() const { return m_hasEnoughSpace; }

    Q_INVOKABLE void browseInstallDir();
    Q_INVOKABLE void startInstall();
    Q_INVOKABLE void launchInstalledAppAndQuit();
    Q_INVOKABLE void finishAndQuit();
    Q_INVOKABLE void minimizeWindow();
    Q_INVOKABLE void closeWindow();
    Q_INVOKABLE void startWindowDrag();

signals:
    void installDirChanged();
    void optionsChanged();
    void stateChanged();
    void progressChanged();

private:
    void refreshTargetInfo();
    void setProgressState(double value, int stage, const QString &status, const QString &detail);
    void failInstall(const QString &message);
    void runRuntimeCopyWorker();
    void launchPayloadExtractor();
    void pollExtractProgress();
    void onExtractorFinished(int exitCode, QProcess::ExitStatus exitStatus);
    void runDemoInstallStep();

    QPointer<QWindow> m_window;
    QString m_setupExePath;
    QString m_runtimeDirPath;
    QString m_version;
    QString m_installDir;
    bool m_isUpgrade = false;
    bool m_createDesktopShortcut = true;
    bool m_createStartMenuShortcut = true;
    bool m_launchAfterInstall = true;

    bool m_installing = false;
    bool m_finished = false;
    bool m_hasError = false;
    QString m_errorMessage;

    double m_progress = 0.0;
    QString m_statusText;
    QString m_currentDetail;
    int m_currentStage = 0;
    QString m_availableSpaceText;
    bool m_hasEnoughSpace = true;

    QString m_progressFilePath;
    QProcess *m_extractProcess = nullptr;
    QTimer m_pollTimer;
    std::thread m_copyThread;
    std::atomic<bool> m_cancelRequested{false};
};
