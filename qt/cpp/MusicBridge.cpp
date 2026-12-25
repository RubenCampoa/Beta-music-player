#include "MusicBridge.h"
#include "LyricParser.h"

#ifdef Q_OS_WIN
#  include <windows.h>
#  include <dpapi.h>
#endif

#include <QClipboard>
#include <QDesktopServices>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFileDialog>
#include <QFontMetrics>
#include <QGuiApplication>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QHostAddress>
#include <QHash>
#include <QImage>
#include <QColor>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QPainter>
#include <QPainterPath>
#include <QSettings>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QMediaMetaData>
#include <QMediaDevices>
#include <QAudioDevice>
#include <QStandardPaths>
#include <QTcpSocket>
#include <QTcpServer>
#include <QThread>
#include <QThreadPool>
#include <QElapsedTimer>
#include <QUuid>
#include <QUrlQuery>
#include <QWindow>
#include <QRegularExpression>
#include <QSaveFile>
#include <QRandomGenerator>
#include <QJsonParseError>
#include <algorithm>
#include <cmath>
#include <utility>

void SidecarNetworkAccessManager::setSidecarIdentity(quint16 neteasePort, quint16 qqPort,
                                                     const QByteArray &token)
{
    m_neteasePort = neteasePort;
    m_qqPort = qqPort;
    m_token = token;
}

void SidecarNetworkAccessManager::setSidecarCookies(const QByteArray &neteaseCookie,
                                                    const QByteArray &qqCookie)
{
    m_neteaseCookie = neteaseCookie;
    m_qqCookie = qqCookie;
}

QNetworkReply *SidecarNetworkAccessManager::createRequest(
    Operation operation, const QNetworkRequest &sourceRequest, QIODevice *outgoingData)
{
    QNetworkRequest request(sourceRequest);
    const QUrl url = request.url();
    const bool isLoopback = url.host() == QStringLiteral("127.0.0.1")
        || url.host().compare(QStringLiteral("localhost"), Qt::CaseInsensitive) == 0;
    if (isLoopback && !m_token.isEmpty()
        && (url.port() == m_neteasePort || url.port() == m_qqPort)) {
        request.setRawHeader("X-Beta-Sidecar-Token", m_token);
        const QByteArray cookie = url.port() == m_neteasePort ? m_neteaseCookie : m_qqCookie;
        if (!cookie.isEmpty()) request.setRawHeader("Cookie", cookie);
        // The provider can forward upstream Set-Cookie headers. If Qt stores
        // those against 127.0.0.1, a later anonymous cookie may replace the
        // explicitly selected account and turn VIP URLs into 30-second trials.
        // Sidecar authentication is managed by MusicBridge, so keep Qt's
        // automatic cookie jar out of both request and response handling.
        request.setAttribute(QNetworkRequest::CookieLoadControlAttribute,
                             QNetworkRequest::Manual);
        request.setAttribute(QNetworkRequest::CookieSaveControlAttribute,
                             QNetworkRequest::Manual);
    }
    return QNetworkAccessManager::createRequest(operation, request, outgoingData);
}

namespace {
#ifndef BETA_APP_VERSION
#define BETA_APP_VERSION "1.0.9"
#endif
constexpr auto kNeteaseBase = "https://music.163.com";
constexpr qint64 kMaximumImageBytes = 16LL * 1024 * 1024;

void limitImageDownload(QNetworkReply *reply)
{
    QObject::connect(reply, &QNetworkReply::downloadProgress, reply,
                     [reply](qint64 received, qint64 total) {
        if (received > kMaximumImageBytes || total > kMaximumImageBytes)
            reply->abort();
    });
}

void pruneCacheDirectory(const QString &path, qint64 maximumBytes, int maximumAgeDays)
{
    QDir root(path);
    if (!root.exists()) return;

    const QDateTime cutoff = QDateTime::currentDateTimeUtc().addDays(-maximumAgeDays);
    QList<QFileInfo> retained;
    qint64 totalBytes = 0;
    QDirIterator iterator(path, QDir::Files | QDir::NoDotAndDotDot | QDir::NoSymLinks,
                          QDirIterator::Subdirectories);
    while (iterator.hasNext()) {
        const QFileInfo info(iterator.next());
        if (info.lastModified().toUTC() < cutoff) {
            QFile::remove(info.absoluteFilePath());
            continue;
        }
        retained.push_back(info);
        totalBytes += info.size();
    }
    if (totalBytes <= maximumBytes) return;

    std::sort(retained.begin(), retained.end(), [](const QFileInfo &left, const QFileInfo &right) {
        return left.lastModified() < right.lastModified();
    });
    for (const QFileInfo &info : std::as_const(retained)) {
        if (totalBytes <= maximumBytes) break;
        if (QFile::remove(info.absoluteFilePath())) totalBytes -= info.size();
    }
}

bool probeSidecar(quint16 port, const QByteArray &service, const QByteArray &token,
                  int timeoutMilliseconds)
{
    if (!port || token.isEmpty()) return false;
    QTcpSocket probe;
    probe.connectToHost(QHostAddress::LocalHost, port);
    if (!probe.waitForConnected(timeoutMilliseconds)) return false;

    QByteArray request = "GET /__beta_health HTTP/1.1\r\nHost: 127.0.0.1\r\n"
                         "Connection: close\r\nX-Beta-Sidecar-Token: ";
    request += token;
    request += "\r\n\r\n";
    if (probe.write(request) != request.size()
        || !probe.waitForBytesWritten(timeoutMilliseconds))
        return false;

    QByteArray response;
    QElapsedTimer timer;
    timer.start();
    while (timer.elapsed() < timeoutMilliseconds) {
        const int remaining = timeoutMilliseconds - int(timer.elapsed());
        if (!probe.waitForReadyRead(std::max(1, remaining))) break;
        response += probe.readAll();
        if (response.contains("\r\n\r\n") && response.contains("\"ok\":true")) break;
    }
    response += probe.readAll();
    const QByteArray expectedHeader = QByteArray("X-Beta-Sidecar: ") + service;
    const QByteArray expectedBody = QByteArray("\"service\":\"") + service + '"';
    return response.startsWith("HTTP/1.1 200")
        && response.contains(expectedHeader)
        && response.contains(expectedBody);
}

void appendTrace(const QByteArray &message)
{
    const QString path = qEnvironmentVariable("BETA_STARTUP_TRACE");
    if (path.isEmpty()) return;
    QFile file(path);
    if (file.open(QIODevice::WriteOnly | QIODevice::Append)) {
        file.write(message + '\n');
        file.flush();
    }
}

QJsonObject songObject(qint64 id, const QString &name, const QString &artist,
                       const QString &album, const QString &cover, int duration)
{
    return {
        {"id", QStringLiteral("netease-") + QString::number(id)},
        {"platformId", QString::number(id)},
        {"name", name}, {"artist", artist}, {"album", album},
        {"cover", cover}, {"duration", duration}, {"source", "netease"},
        {"vip", false}, {"isLiked", false}
    };
}

int jsonInteger(const QJsonValue &value, int fallback = 0)
{
    if (value.isDouble()) return value.toInt(fallback);
    if (value.isBool()) return value.toBool() ? 1 : 0;
    if (value.isString()) {
        bool ok = false;
        const int parsed = value.toString().trimmed().toInt(&ok);
        return ok ? parsed : fallback;
    }
    return fallback;
}

bool jsonPositive(const QJsonValue &value)
{
    if (value.isBool()) return value.toBool();
    if (value.isString()) {
        const QString text = value.toString().trimmed();
        if (text.compare(QStringLiteral("true"), Qt::CaseInsensitive) == 0
            || text.compare(QStringLiteral("vip"), Qt::CaseInsensitive) == 0
            || text.compare(QStringLiteral("paid"), Qt::CaseInsensitive) == 0
            || text.compare(QStringLiteral("charge"), Qt::CaseInsensitive) == 0)
            return true;
    }
    return jsonInteger(value) > 0;
}

qint64 jsonInt64(const QJsonValue &value)
{
    if (value.isDouble()) return qint64(value.toDouble());
    if (value.isString()) {
        bool ok = false;
        const qint64 result = value.toString().toLongLong(&ok);
        if (ok) return result;
    }
    return 0;
}

bool isShortTrialResponse(const QJsonObject &media, const QJsonObject &song)
{
    const QJsonValue trialInfo = media.value(QStringLiteral("freeTrialInfo"));
    if (!trialInfo.isUndefined() && !trialInfo.isNull()) {
        // Some third-party providers serialize null as the literal string
        // "null". Do not mistake that compatibility value for a real trial.
        if (!trialInfo.isString()
            || trialInfo.toString().trimmed().compare(QStringLiteral("null"),
                                                       Qt::CaseInsensitive) != 0)
            return true;
    }

    const qint64 returnedMs = jsonInt64(media.value(QStringLiteral("time")));
    const qint64 expectedMs = jsonInt64(song.value(QStringLiteral("duration"))) * 1000;
    return expectedMs >= 120000 && returnedMs >= 10000 && returnedMs <= 60000
        && returnedMs + 30000 < expectedMs;
}

QString expiryDateText(qint64 milliseconds)
{
    if (milliseconds <= 0) return {};
    return QDateTime::fromMSecsSinceEpoch(milliseconds).date().toString(QStringLiteral("yyyy-MM-dd"));
}

QDate latestQqExpiry(const QJsonObject &identity, const QJsonObject &data)
{
    QDate latest;
    const QStringList keys = {
        QStringLiteral("HugeVipEnd"), QStringLiteral("GroupVipEnd"),
        QStringLiteral("eightEnd"), QStringLiteral("twelveEnd"),
        QStringLiteral("LMEnd"), QStringLiteral("CPLoverEnd")
    };
    for (const QString &key : keys) {
        const QDate date = QDate::fromString(identity.value(key).toString(), Qt::ISODate);
        if (date.isValid() && (!latest.isValid() || date > latest)) latest = date;
    }
    for (const QString &key : {QStringLiteral("send"), QStringLiteral("starend"),
                               QStringLiteral("ystarend")}) {
        const QDate date = QDate::fromString(data.value(key).toString(), Qt::ISODate);
        if (date.isValid() && (!latest.isValid() || date > latest)) latest = date;
    }
    return latest;
}

#ifdef Q_OS_WIN
QByteArray dpapiProtect(const QByteArray &plain)
{
    if (plain.isEmpty()) return {};
    DATA_BLOB input;
    DATA_BLOB output;
    input.pbData = reinterpret_cast<BYTE *>(const_cast<char *>(plain.constData()));
    input.cbData = static_cast<DWORD>(plain.size());
    output.pbData = nullptr;
    output.cbData = 0;
    if (!CryptProtectData(&input, L"BetaMusicPlayerQt", nullptr, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &output))
        return {};
    const QByteArray encrypted(reinterpret_cast<const char *>(output.pbData),
                               int(output.cbData));
    LocalFree(output.pbData);
    return encrypted.toBase64();
}

QByteArray dpapiUnprotect(const QByteArray &base64)
{
    if (base64.isEmpty()) return {};
    const QByteArray encrypted = QByteArray::fromBase64(base64);
    if (encrypted.isEmpty()) return {};
    DATA_BLOB input;
    DATA_BLOB output;
    input.pbData = reinterpret_cast<BYTE *>(const_cast<char *>(encrypted.constData()));
    input.cbData = static_cast<DWORD>(encrypted.size());
    output.pbData = nullptr;
    output.cbData = 0;
    if (!CryptUnprotectData(&input, nullptr, nullptr, nullptr, nullptr,
                            CRYPTPROTECT_UI_FORBIDDEN, &output))
        return {};
    const QByteArray plain(reinterpret_cast<const char *>(output.pbData),
                           int(output.cbData));
    LocalFree(output.pbData);
    return plain;
}
#endif

QByteArray coverReferer(const QString &url)
{
    if (url.contains(QStringLiteral("gtimg.cn"))
        || url.contains(QStringLiteral("q.qlogo.cn"))
        || url.contains(QStringLiteral("y.qq.com")))
        return QByteArray("https://y.qq.com/");
    return QByteArray("https://music.163.com/");
}

QString findImageUrlInJson(const QJsonValue &value, int depth = 0)
{
    if (depth > 5 || value.isNull() || value.isUndefined()) return {};
    if (value.isString()) {
        QString candidate = value.toString().trimmed();
        if (candidate.startsWith(QStringLiteral("//")))
            candidate.prepend(QStringLiteral("https:"));
        else if (candidate.startsWith(QStringLiteral("http://")))
            candidate.replace(0, 7, QStringLiteral("https://"));
        const QString pathPart = candidate.section(QChar('?'), 0, 0);
        const bool looksLikeImage = pathPart.endsWith(QStringLiteral(".jpg"), Qt::CaseInsensitive)
            || pathPart.endsWith(QStringLiteral(".jpeg"), Qt::CaseInsensitive)
            || pathPart.endsWith(QStringLiteral(".png"), Qt::CaseInsensitive)
            || pathPart.endsWith(QStringLiteral(".webp"), Qt::CaseInsensitive)
            || pathPart.endsWith(QStringLiteral(".gif"), Qt::CaseInsensitive);
        if (candidate.startsWith(QStringLiteral("https://")) && looksLikeImage)
            return candidate;
        return {};
    }
    if (value.isArray()) {
        const QJsonArray array = value.toArray();
        for (const QJsonValue &item : array) {
            const QString found = findImageUrlInJson(item, depth + 1);
            if (!found.isEmpty()) return found;
        }
        return {};
    }
    if (value.isObject()) {
        const QJsonObject object = value.toObject();
        static const char *priorityKeys[] = {
            "album_cover", "album_img", "album_pic", "album_imgurl", "albumCover",
            "image", "img", "imgurl", "img_url", "pic", "cover", "cover_url",
            "coverUrl", "sizable_cover", "trans_param", "info", "data", "body"
        };
        for (const char *key : priorityKeys) {
            const QString found = findImageUrlInJson(object.value(QString::fromLatin1(key)), depth + 1);
            if (!found.isEmpty()) return found;
        }
        for (auto it = object.constBegin(); it != object.constEnd(); ++it) {
            bool alreadyScanned = false;
            for (const char *key : priorityKeys) {
                if (it.key() == QString::fromLatin1(key)) { alreadyScanned = true; break; }
            }
            if (alreadyScanned) continue;
            const QString found = findImageUrlInJson(it.value(), depth + 1);
            if (!found.isEmpty()) return found;
        }
    }
    return {};
}

QString cookieValue(const QString &cookie, const QString &name)
{
    for (const QString &part : cookie.split(QLatin1Char(';'))) {
        const QString trimmed = part.trimmed();
        if (trimmed.startsWith(name + QLatin1Char('='))) {
            return QUrl::fromPercentEncoding(trimmed.mid(name.size() + 1).toUtf8());
        }
    }
    return {};
}

QString findAudioUrlInJson(const QJsonValue &value, int depth = 0)
{
    if (depth > 7 || value.isNull() || value.isUndefined()) return {};
    if (value.isString()) {
        QString candidate = value.toString().trimmed();
        if (candidate.startsWith(QStringLiteral("//")))
            candidate.prepend(QStringLiteral("https:"));
        return (candidate.startsWith(QStringLiteral("http://"))
                || candidate.startsWith(QStringLiteral("https://"))) ? candidate : QString();
    }
    if (value.isArray()) {
        const QJsonArray array = value.toArray();
        for (const QJsonValue &item : array) {
            const QString found = findAudioUrlInJson(item, depth + 1);
            if (!found.isEmpty()) return found;
        }
        return {};
    }
    if (value.isObject()) {
        const QJsonObject object = value.toObject();
        static const char *priorityKeys[] = {
            "url", "play_url", "playUrl", "audio_url", "audioUrl",
            "file_url", "fileUrl", "backup_url", "backupUrl", "downurl",
            "down_url", "url_128", "url_320", "url_flac", "high_url"
        };
        for (const char *key : priorityKeys) {
            const QString found = findAudioUrlInJson(object.value(QString::fromLatin1(key)), depth + 1);
            if (!found.isEmpty()) return found;
        }
        static const char *containerKeys[] = {
            "body", "data", "urls", "info", "result", "response", "extra",
            "play_info", "playInfo"
        };
        for (const char *key : containerKeys) {
            const QString found = findAudioUrlInJson(object.value(QString::fromLatin1(key)), depth + 1);
            if (!found.isEmpty()) return found;
        }
    }
    return {};
}


QJsonArray findFirstPlaylistArrayInJson(const QJsonValue &value, int depth = 0)
{
    if (depth > 6 || value.isNull() || value.isUndefined()) return {};
    if (value.isArray()) {
        const QJsonArray array = value.toArray();
        bool looksLikePlaylistArray = false;
        for (const QJsonValue &itemValue : array) {
            const QJsonObject item = itemValue.toObject();
            if (item.isEmpty()) continue;
            if (item.contains("dissid") || item.contains("dissname")
                || item.contains("tid") || item.contains("songnum")
                || item.contains("song_cnt") || item.contains("songCount")
                || (item.contains("logo") && (item.contains("title") || item.contains("name")))) {
                looksLikePlaylistArray = true;
                break;
            }
        }
        if (looksLikePlaylistArray) return array;
        for (const QJsonValue &itemValue : array) {
            const QJsonArray found = findFirstPlaylistArrayInJson(itemValue, depth + 1);
            if (!found.isEmpty()) return found;
        }
        return {};
    }
    if (value.isObject()) {
        const QJsonObject object = value.toObject();
        for (auto it = object.constBegin(); it != object.constEnd(); ++it) {
            const QJsonArray found = findFirstPlaylistArrayInJson(it.value(), depth + 1);
            if (!found.isEmpty()) return found;
        }
    }
    return {};
}
}

QJsonObject MusicBridge::qqPlaylistFromJson(const QJsonObject &item)
{
    QString id;
    const char *idKeys[] = {"dissid", "diss_id", "tid", "cid", "id", "dirid", "dir_id", "mid"};
    for (const char *key : idKeys) {
        const QString candidate = item.value(QString::fromLatin1(key)).toVariant().toString().trimmed();
        if (!candidate.isEmpty()) { id = candidate; break; }
    }
    if (id.isEmpty() || id == QStringLiteral("0")) return {};
    const auto firstString = [&item](std::initializer_list<const char *> keys, const QString &fallback = {}) {
        for (const char *key : keys) {
            const QString candidate = item.value(QString::fromLatin1(key)).toString().trimmed();
            if (!candidate.isEmpty()) return candidate;
        }
        return fallback;
    };
    const auto firstCount = [&item](std::initializer_list<const char *> keys) {
        for (const char *key : keys) {
            const QJsonValue val = item.value(QString::fromLatin1(key));
            if (val.isDouble() || val.isString()) {
                const int count = val.toVariant().toInt();
                if (count > 0) return count;
            }
        }
        return 0;
    };
    return QJsonObject{
        {"id", id},
        {"name", firstString({"dissname", "diss_name", "dirName", "dirname", "title", "name"}, QStringLiteral("QQ音乐歌单"))},
        {"cover", highResolutionCover(firstString({"logo", "cover", "imgurl", "picurl", "picUrl", "bigpicUrl", "coverUrl", "pic_url"}), "qq")},
        {"trackCount", firstCount({"songnum", "songNum", "song_cnt", "songCount", "total_song_num", "total", "count"})},
        {"source", "qq"}
    };
}

MusicBridge::MusicBridge(QObject *parent)
    : QObject(parent), m_songsModel(this), m_queueModel(this),
      m_lyricsModel(this), m_playlistsModel(this), m_homePlaylistsModel(this),
      m_localSongsModel(this), m_playHistoryModel(this)
{
    appendTrace("bridge:begin");
    m_storageSaveTimer.setSingleShot(true);
    m_storageSaveTimer.setInterval(300);
    connect(&m_storageSaveTimer, &QTimer::timeout, this, &MusicBridge::flushLegacyStorage);
    m_player.setVolume(0.80f);
    prepareAudioOutput();
    m_settings = {{"audioQuality", "high"}, {"audioEffectMode", "stereo"}, {"channelBalance", 0},
                  {"eqEnabled", false}, {"eqPreset", "flat"},
                  {"eqBands", QJsonArray{0, 0, 0, 0, 0, 0, 0, 0, 0, 0}},
                  {"crossfadeMs", 0}, {"crossPlatformFallback", true},
                  {"themeMode", "light"},
                  {"lyricAnimation", true},
                  {"lyricGlow", true}, {"lyricBlur", true},
                  {"lyricZoom", true}, {"lyricFade", true},
                  {"lyricStagger", true}, {"karaokeAnimation", "slide"},
                  {"fluidBackground", true}, {"artworkAnimation", true},
                  {"enableKaraoke", true}, {"lyricFontSize", "normal"},
                  {"lyricSwitchOffsetMs", 0}, {"smoothAnimations", true},
                  {"autoDesktopLyric", false}, {"autoCheckUpdate", true},
                  {"desktopLyricColor", 0}, {"desktopLyricFontSize", "normal"},
                  {"desktopLyricLocked", false}};
    m_fluidColors = {QStringLiteral("#4473b8"), QStringLiteral("#c0608f"),
                     QStringLiteral("#d98c46"), QStringLiteral("#44a392")};
    loadLegacyStorage();
    refreshSystemTheme();
    m_themePollTimer.setInterval(3000);
    connect(&m_themePollTimer, &QTimer::timeout, this, &MusicBridge::refreshSystemTheme);
    m_themePollTimer.start();
    refreshSidecarCookies();
    appendTrace("bridge:storage-loaded");
    QTimer::singleShot(2500, [] {
        const QString cacheRoot = QDir(QStandardPaths::writableLocation(QStandardPaths::CacheLocation))
                                      .filePath(QStringLiteral("BetaMusicPlayerQt"));
        QThreadPool::globalInstance()->start([cacheRoot] {
            pruneCacheDirectory(QDir(cacheRoot).filePath(QStringLiteral("covers")),
                                256LL * 1024 * 1024, 60);
            pruneCacheDirectory(QDir(cacheRoot).filePath(QStringLiteral("avatars")),
                                32LL * 1024 * 1024, 60);
            pruneCacheDirectory(QDir(cacheRoot).filePath(QStringLiteral("playlists")),
                                64LL * 1024 * 1024, 30);
        });
    });
    restoreLocalLibrary();
    appendTrace("bridge:library-restored");

    // 仅在构造阶段绑定一次侧车进程信号，确保后续异常崩溃自动重启时不会重复触发槽函数。
    m_localApi.setProcessChannelMode(QProcess::MergedChannels);
    connect(&m_localApi, &QProcess::readyReadStandardOutput, this, [this] {
        const QByteArray output = m_localApi.readAllStandardOutput();
        if (output.contains("[NetEase API] Ready")) {
            m_sidecarNeteaseLogged = true;
            appendTrace("sidecar:netease-ready");
        }
        if (output.contains("[QQ Music API] Ready")) {
            m_sidecarQqLogged = true;
            appendTrace("sidecar:qq-ready");
        }
        if (output.contains("Startup failed") || output.contains("Server error"))
            appendTrace("sidecar:provider-error");
        if (m_sidecarNeteaseLogged && m_sidecarQqLogged && !m_sidecarReady && m_sidecarStarting) {
            const quint64 gen = m_sidecarGeneration;
            QTimer::singleShot(0, this, [this, gen] {
                if (gen == m_sidecarGeneration && !m_sidecarReady)
                    probeLocalApi(60, gen);
            });
        }
    });
    connect(&m_localApi, &QProcess::errorOccurred, this, [](QProcess::ProcessError error) {
        appendTrace(QByteArray("sidecar:error=") + QByteArray::number(int(error)));
    });
    connect(&m_localApi, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this,
            [this](int code, QProcess::ExitStatus status) {
        appendTrace(QByteArray("sidecar:finished code=") + QByteArray::number(code)
                    + " status=" + QByteArray::number(int(status)));
        m_sidecarReady = false;
        m_sidecarStarting = false;
        m_ownsLocalApi = false;
        if (m_shuttingDown
            || QCoreApplication::arguments().contains(QStringLiteral("--sidecar-self-test")))
            return;
        if (m_sidecarRestartCount < 5) {
            ++m_sidecarRestartCount;
            const int backoffMs = 1000 * m_sidecarRestartCount;
            appendTrace(QByteArray("sidecar:auto-restart attempt=")
                        + QByteArray::number(m_sidecarRestartCount));
            QTimer::singleShot(backoffMs, this, [this] {
                if (!m_shuttingDown && !m_sidecarReady && !m_sidecarStarting
                    && m_localApi.state() == QProcess::NotRunning) {
                    ensureLocalApi();
                }
            });
        }
    });

    ensureLocalApi();
    appendTrace(QByteArray("bridge:sidecar=") + (m_sidecarReady ? "ready" : "failed"));

    connect(this, &MusicBridge::songsChanged, this, [this] { m_songsModel.setItems(m_songs); });
    connect(this, &MusicBridge::queueChanged, this, [this] { m_queueModel.setItems(m_queue); });
    connect(this, &MusicBridge::lyricsChanged, this, [this] { m_lyricsModel.setItems(m_lyrics); });
    connect(this, &MusicBridge::userPlaylistsChanged, this, [this] { m_playlistsModel.setItems(m_userPlaylists); });
    connect(this, &MusicBridge::localSongsChanged, this, [this] { m_localSongsModel.setItems(m_localSongs); });
    m_songsModel.setItems(m_songs);
    m_queueModel.setItems(m_queue);
    m_lyricsModel.setItems(m_lyrics);
    m_playlistsModel.setItems(m_userPlaylists);
    m_homePlaylistsModel.setItems(m_homePlaylists);
    m_localSongsModel.setItems(m_localSongs);
    m_playHistoryModel.setItems(m_playHistory);

    m_loginTimer.setInterval(1800);
    connect(&m_loginTimer, &QTimer::timeout, this, &MusicBridge::pollLoginQr);

    connect(&m_player, &SpatialAudioPlayer::positionChanged, this, &MusicBridge::refreshPosition);
    connect(&m_player, &SpatialAudioPlayer::durationChanged, this, [this](qint64 value) {
        emit durationChanged(int(value));
        const QString source = m_current.value(QStringLiteral("source")).toString();
        const QJsonObject account = m_accounts.value(source).toObject();
        const qint64 expectedMs = jsonInt64(m_current.value(QStringLiteral("duration"))) * 1000;
        const bool looksLikeTrial = account.value(QStringLiteral("vipActive")).toBool()
            && expectedMs >= 120000 && value >= 10000 && value <= 60000
            && value + 30000 < expectedMs;
        if (!looksLikeTrial || m_playRecoveryAttempted || source == QStringLiteral("local"))
            return;

        // A provider can return an apparently valid CDN URL whose media is only
        // the 30-second preview. Invalidate the prefetched URL and resolve once
        // more with the current VIP cookie instead of silently playing the clip.
        m_playRecoveryAttempted = true;
        const QString expectedKey = playCacheKey(m_current);
        invalidatePlayUrlCache();
        m_player.stop();
        show_toast(QStringLiteral("检测到试听音源，正在使用会员凭据刷新完整歌曲"));
        QTimer::singleShot(0, this, [this, expectedKey] {
            if (playCacheKey(m_current) == expectedKey)
                requestPlayUrl(m_current, true);
        });
    });
    connect(&m_player, &SpatialAudioPlayer::playbackStateChanged, this, [this] {
        emit playingChanged(isPlaying());
        if (isPlaying()) {
            m_consecutivePlaybackFailures = 0;
            m_handlingPlaybackFailure = false;
        }
        if (isPlaying() && m_settings.value(QStringLiteral("autoDesktopLyric")).toBool(false)
            && !m_desktopLyricActive)
            toggle_desktop_lyric();
    });
    connect(&m_player, &SpatialAudioPlayer::errorOccurred, this, [this](QMediaPlayer::Error, const QString &message) {
        appendTrace(QByteArray("player:error=") + message.toUtf8());
        if (!m_current.isEmpty() && m_current.value(QStringLiteral("source")).toString() != QStringLiteral("local")
            && m_playFallbackQualityStep < 2) {
            ++m_playFallbackQualityStep;
            m_playRecoveryAttempted = true;
            const QString key = playCacheKey(m_current);
            m_playUrlCache.remove(key);
            m_playUrlCachedAt.remove(key);
            show_toast(m_playFallbackQualityStep == 1
                ? QStringLiteral("当前音质加载失败，正在自动降级重试…")
                : QStringLiteral("播放连接已失效，正在切换备用音源…"));
            requestPlayUrl(m_current, true, -1, m_playFallbackQualityStep);
            return;
        }
        if (m_playFallbackQualityStep >= 2
            && !m_current.isEmpty()
            && m_current.value(QStringLiteral("source")).toString() != QStringLiteral("local")
            && !m_crossPlatformAttempted
            && m_settings.value(QStringLiteral("crossPlatformFallback")).toBool(true)) {
            attemptCrossPlatformFallback(m_current, true, m_playRequestSerial, -1,
                message.isEmpty() ? QStringLiteral("当前歌曲无法播放") : message);
            return;
        }
        skipUnavailableTrack(message.isEmpty()
            ? QStringLiteral("当前歌曲无法播放") : message);
    });
    connect(&m_player, &SpatialAudioPlayer::mediaStatusChanged, this, [this](QMediaPlayer::MediaStatus status) {
        appendTrace(QByteArray("player:status=") + QByteArray::number(int(status)));
        if (status != QMediaPlayer::EndOfMedia) return;
        // 与原版 AudioController 一致：单曲循环只重播当前曲，其余模式切下一首。
        if (m_repeatMode == QStringLiteral("one") && m_currentIndex >= 0) {
            m_player.setPosition(0);
            m_player.play();
        } else {
            next();
        }
    });

    // 本地音乐元数据读取器（仅读 metaData，不参与播放）。
    connect(&m_metaReader, &QMediaPlayer::mediaStatusChanged, this, [this](QMediaPlayer::MediaStatus status) {
        if (status == QMediaPlayer::LoadedMedia) {
            applyLocalMetadata();
        } else if (status == QMediaPlayer::InvalidMedia) {
            m_metaSongIndex = -1;
            probeNextLocalMetadata();
        }
    });

    m_songs = fallbackSongs();
    applyFavoriteStates(m_songs);
    m_queue = m_songs;
    m_songsModel.setItems(m_songs);
    m_queueModel.setItems(m_queue);
    // Normal launches finish sidecar health checks asynchronously and trigger
    // this load from probeLocalApi(). Synchronous self-tests already have a
    // ready sidecar, but do not enter an event loop long enough to need home.
    if (m_sidecarReady
        && !QCoreApplication::arguments().contains(QStringLiteral("--sidecar-self-test")))
        QTimer::singleShot(0, this, &MusicBridge::load_home_recommendations);
    if (m_settings.value(QStringLiteral("autoCheckUpdate")).toBool(true))
        QTimer::singleShot(1800, this, [this] { checkForUpdates(true); });
    appendTrace("bridge:end");
}

MusicBridge::~MusicBridge()
{
    appendTrace("bridge:~begin");
    m_shuttingDown = true;
    m_themePollTimer.stop();
    m_loginTimer.stop();
    m_storageSaveTimer.stop();
    m_localApi.disconnect(this);
    if (m_storageDirty)
        flushLegacyStorage();
    if (m_ownsLocalApi && m_localApi.state() != QProcess::NotRunning) {
        m_localApi.terminate();
        if (!m_localApi.waitForFinished(1500)) {
            m_localApi.kill();
            m_localApi.waitForFinished(1500);
        }
    }
    appendTrace("bridge:~end");
}

void MusicBridge::ensureSidecarReadyOnWake()
{
    m_network.clearConnectionCache();
    prepareAudioOutput();
    if (m_sidecarReady && m_localApi.state() == QProcess::Running) {
        if (probeSidecar(m_neteasePort, "netease", m_sidecarToken, 120)
            && probeSidecar(m_qqPort, "qq", m_sidecarToken, 120)) {
            if (QDateTime::currentMSecsSinceEpoch() - m_lastAccountRefreshMs > 10 * 60 * 1000)
                refreshAllAccountsOnLaunch();
            return;
        }
        appendTrace("sidecar:wake-probe-failed");
        m_sidecarReady = false;
        if (m_localApi.state() != QProcess::NotRunning) {
            m_localApi.kill();
            m_localApi.waitForFinished(1000);
        }
        m_ownsLocalApi = false;
    }
    if (!m_sidecarStarting && m_localApi.state() == QProcess::NotRunning) {
        m_sidecarRestartCount = 0;
        ensureLocalApi();
    }
}

void MusicBridge::setWindow(QWindow *window) { m_window = window; }
void MusicBridge::setDesktopLyricWindow(QWindow *window) { m_desktopLyricWindow = window; }
void MusicBridge::prepareAudioOutput()
{
    const QAudioDevice device = QMediaDevices::defaultAudioOutput();
    if (!device.isNull())
        m_player.setAudioDevice(device);
    m_player.setVolume(float(std::clamp(m_volume, 0, 100)) / 100.0f);
    m_player.setMuted(m_muted);
    appendTrace(QByteArray("audio:device=") + device.description().toUtf8()
                + " volume=" + QByteArray::number(m_volume)
                + " muted=" + (m_muted ? "1" : "0"));
}
QString MusicBridge::compactJson(const QJsonValue &value)
{
    if (value.isArray())
        return QString::fromUtf8(QJsonDocument(value.toArray()).toJson(QJsonDocument::Compact));
    if (value.isObject())
        return QString::fromUtf8(QJsonDocument(value.toObject()).toJson(QJsonDocument::Compact));
    return QStringLiteral("{}");
}
QString MusicBridge::songs() const { return compactJson(m_songs); }
QVariantMap MusicBridge::currentSong() const { return m_current.toVariantMap(); }
QString MusicBridge::lyrics() const { return compactJson(m_lyrics); }
bool MusicBridge::isPlaying() const { return m_player.playbackState() == QMediaPlayer::PlayingState; }
int MusicBridge::positionMs() const { return int(m_player.position()); }
int MusicBridge::durationMs() const { return int(m_player.duration()); }
QString MusicBridge::platform() const { return m_platform; }
QString MusicBridge::viewMode() const { return m_viewMode; }
QVariantList MusicBridge::fluidColors() const { return m_fluidColors.toVariantList(); }
bool MusicBridge::fullLyrics() const { return m_fullLyrics; }
bool MusicBridge::windowFullscreen() const { return m_fullscreen; }
bool MusicBridge::desktopLyricActive() const { return m_desktopLyricActive; }
QString MusicBridge::repeatMode() const { return m_repeatMode; }
bool MusicBridge::isShuffle() const { return m_shuffle; }
int MusicBridge::volume() const { return m_volume; }
QString MusicBridge::queueList() const { return compactJson(m_queue); }
QString MusicBridge::toastMessage() const { return m_toast; }
bool MusicBridge::isQueueDrawerOpen() const { return m_queueDrawerOpen; }
bool MusicBridge::isLoginModalOpen() const { return m_loginModalOpen; }
QVariantMap MusicBridge::playlistDetail() const { return m_playlistDetail.toVariantMap(); }
QString MusicBridge::searchQuery() const { return m_searchQuery; }
QStringList MusicBridge::searchHistory() const { return m_searchHistory; }
QVariantList MusicBridge::searchArtists() const { return m_searchArtists; }
QVariantList MusicBridge::searchAlbums() const { return m_searchAlbums; }
QVariantList MusicBridge::searchPlaylists() const { return m_searchPlaylists; }
QVariantMap MusicBridge::settings() const { return m_settings.toVariantMap(); }
QString MusicBridge::loginPlatform() const { return m_loginPlatform; }
QString MusicBridge::loginStatus() const { return m_loginStatus; }
QString MusicBridge::loginQrImage() const { return m_loginQrImage; }
QVariantMap MusicBridge::account() const { return m_accounts.value(m_platform).toObject().toVariantMap(); }
QVariantMap MusicBridge::accounts() const { return m_accounts.toVariantMap(); }
QString MusicBridge::userPlaylists() const { return compactJson(m_userPlaylists); }
QString MusicBridge::localSongs() const { return compactJson(m_localSongs); }

void MusicBridge::loadLegacyStorage()
{
    QString base = qEnvironmentVariable("LOCALAPPDATA");
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    m_storagePath = QDir(base).filePath(QStringLiteral("BetaMusicPlayerQt/storage.json"));
    QFile file(m_storagePath);
    if (!file.open(QIODevice::ReadOnly)) return;
    const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
    if (!document.isObject()) return;
    m_storageRoot = document.object();
    const QString storedPlatform = m_storageRoot.value(QStringLiteral("activePlatform")).toString();
    if (storedPlatform == QStringLiteral("netease") || storedPlatform == QStringLiteral("qq"))
        m_platform = storedPlatform;
    const QJsonObject auth = m_storageRoot.value("auth").toObject();
    const auto decodeStoredCookie = [](const QString &value) -> QString {
        if (value.startsWith(QStringLiteral("dpapi:"))) {
#ifdef Q_OS_WIN
            const QByteArray plain = dpapiUnprotect(value.mid(6).toUtf8());
            if (!plain.isEmpty()) return QString::fromUtf8(plain);
#else
            Q_UNUSED(value)
#endif
            return QString();
        }
        return value;
    };
    m_cookie = decodeStoredCookie(auth.value("netease").toString());
    m_qqCookie = decodeStoredCookie(auth.value("qq").toString());
    m_storageRoot["auth"] = QJsonObject{{"netease", auth.value("netease")}, {"qq", auth.value("qq")}};
    m_accounts = m_storageRoot.value("accounts").toObject();
    for (auto accountIt = m_accounts.begin(); accountIt != m_accounts.end(); ++accountIt) {
        QJsonObject profile = accountIt.value().toObject();
        const QString avatar = highResolutionCover(profile.value("avatarUrl").toString(), accountIt.key());
        if (!avatar.isEmpty()) profile.insert("avatarUrl", avatar);
        accountIt.value() = profile;
    }
    m_userPlaylistsByPlatform = m_storageRoot.value("userPlaylists").toObject();
    m_homeSongsByPlatform = m_storageRoot.value(QStringLiteral("homeSongs")).toObject();
    m_homePlaylistsByPlatform = m_storageRoot.value(QStringLiteral("homePlaylists")).toObject();
    const auto retainSupportedPlatforms = [](QJsonObject &map) {
        QJsonObject supported;
        for (const QString &key : {QStringLiteral("netease"), QStringLiteral("qq")}) {
            if (map.contains(key)) supported.insert(key, map.value(key));
        }
        map = supported;
    };
    retainSupportedPlatforms(m_accounts);
    retainSupportedPlatforms(m_userPlaylistsByPlatform);
    retainSupportedPlatforms(m_homeSongsByPlatform);
    retainSupportedPlatforms(m_homePlaylistsByPlatform);
    m_userPlaylists = m_userPlaylistsByPlatform.value(m_platform).toArray();
    m_favorites = m_storageRoot.value("favorites").toObject();
    m_lyricOffsets = m_storageRoot.value(QStringLiteral("lyricOffsets")).toObject();
    m_playHistory = m_storageRoot.value(QStringLiteral("playHistory")).toArray();
    m_listeningStats = m_storageRoot.value(QStringLiteral("listeningStats")).toObject();
    // Older Qt builds stored the song snapshot without an isLiked field.  The
    // object key is the source of truth, so migrate the snapshot in memory and
    // let the next normal storage flush persist the normalized representation.
    for (auto favorite = m_favorites.begin(); favorite != m_favorites.end(); ++favorite) {
        QJsonObject song = favorite.value().toObject();
        if (!song.contains(QStringLiteral("id")))
            song.insert(QStringLiteral("id"), favorite.key());
        if (!song.contains(QStringLiteral("platformId"))
            && song.contains(QStringLiteral("platform_id")))
            song.insert(QStringLiteral("platformId"), song.value(QStringLiteral("platform_id")));
        song.insert(QStringLiteral("isLiked"), true);
        favorite.value() = song;
    }
    const QJsonArray storedHistory = m_storageRoot.value("searchHistory").toArray();
    m_searchHistory.clear();
    for (const QJsonValue &entry : storedHistory)
        m_searchHistory << entry.toString();
    const QJsonObject storedSettings = m_storageRoot.value("settings").toObject();
    for (auto it = storedSettings.begin(); it != storedSettings.end(); ++it)
        m_settings.insert(it.key(), it.value());
    m_volume = std::clamp(m_settings.value("volume").toInt(80), 0, 100);
    m_repeatMode = m_settings.value("repeatMode").toString("off");
    if (m_repeatMode != QStringLiteral("off") && m_repeatMode != QStringLiteral("all")
        && m_repeatMode != QStringLiteral("one"))
        m_repeatMode = QStringLiteral("off");
    m_shuffle = m_settings.value("shuffle").toBool(false);
    m_muted = m_settings.value(QStringLiteral("muted")).toBool(false);
    m_volumeBeforeMute = std::max(1, m_settings.value(QStringLiteral("volumeBeforeMute")).toInt(m_volume));
    m_player.setVolume(float(m_volume) / 100.0f);
    m_player.setMuted(m_muted);
    m_player.setEffectMode(m_settings.value(QStringLiteral("audioEffectMode")).toString(QStringLiteral("stereo")));
    m_player.setChannelBalance(float(std::clamp(m_settings.value(QStringLiteral("channelBalance")).toInt(0), -100, 100)) / 100.0f);
    m_player.setCrossfadeMs(std::clamp(m_settings.value(QStringLiteral("crossfadeMs")).toInt(0), 0, 8000));
    syncEqToPlayer();
    for (auto accountIt = m_accounts.constBegin(); accountIt != m_accounts.constEnd(); ++accountIt)
        cacheAvatar(accountIt.value().toObject().value("avatarUrl").toString(), accountIt.key());
}

void MusicBridge::saveLegacyStorage()
{
    if (m_storagePath.isEmpty()) return;
    m_storageDirty = true;
    // Slider drags and rapid setting changes used to rewrite the complete JSON
    // file for every mouse move. Coalesce them into one atomic write.
    m_storageSaveTimer.start();
}

void MusicBridge::flushLegacyStorage()
{
    if (m_storagePath.isEmpty()) return;
    m_storageSaveTimer.stop();
    QJsonObject auth = m_storageRoot.value("auth").toObject();
    const auto encodeStoredCookie = [](const QString &value) -> QString {
        if (value.isEmpty()) return QString();
#ifdef Q_OS_WIN
        const QByteArray protectedValue = dpapiProtect(value.toUtf8());
        if (protectedValue.isEmpty()) return QString();
        return QStringLiteral("dpapi:") + QString::fromUtf8(protectedValue);
#else
        return value;
#endif
    };
    const QString neteaseCookie = encodeStoredCookie(m_cookie);
    const QString qqCookie = encodeStoredCookie(m_qqCookie);
    if (neteaseCookie.isEmpty()) auth.remove("netease"); else auth.insert("netease", neteaseCookie);
    if (qqCookie.isEmpty()) auth.remove("qq"); else auth.insert("qq", qqCookie);
    m_storageRoot.insert("auth", auth);
    m_storageRoot.insert(QStringLiteral("activePlatform"), m_platform);
    m_storageRoot.insert("accounts", m_accounts);
    m_userPlaylistsByPlatform.insert(m_platform, m_userPlaylists);
    m_storageRoot.insert("userPlaylists", m_userPlaylistsByPlatform);
    m_storageRoot.insert(QStringLiteral("homeSongs"), m_homeSongsByPlatform);
    m_storageRoot.insert(QStringLiteral("homePlaylists"), m_homePlaylistsByPlatform);
    m_storageRoot.insert("favorites", m_favorites);
    m_storageRoot.insert(QStringLiteral("lyricOffsets"), m_lyricOffsets);
    m_storageRoot.insert(QStringLiteral("playHistory"), m_playHistory);
    m_storageRoot.insert(QStringLiteral("listeningStats"), m_listeningStats);
    QJsonArray history;
    for (const QString &entry : m_searchHistory) history.append(entry);
    m_storageRoot.insert("searchHistory", history);
    m_settings.insert("volume", m_volume);
    m_settings.insert("repeatMode", m_repeatMode);
    m_settings.insert("shuffle", m_shuffle);
    m_settings.insert(QStringLiteral("muted"), m_muted);
    m_settings.insert(QStringLiteral("volumeBeforeMute"), m_volumeBeforeMute);
    m_storageRoot.insert(QStringLiteral("localLibrary"), m_localSongs);
    m_storageRoot.insert("settings", m_settings);
    QDir().mkpath(QFileInfo(m_storagePath).absolutePath());
    QSaveFile file(m_storagePath);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(m_storageRoot).toJson(QJsonDocument::Compact));
        if (file.commit())
            m_storageDirty = false;
    }
}

void MusicBridge::restoreLocalLibrary()
{
    m_localSongs = m_storageRoot.value(QStringLiteral("localLibrary")).toArray();
    QJsonArray existing;
    QSet<QString> seen;
    for (const QJsonValue &value : std::as_const(m_localSongs)) {
        const QJsonObject song = value.toObject();
        const QString path = QUrl(song.value(QStringLiteral("audioUrl")).toString()).toLocalFile();
        const QString canonical = QFileInfo(path).canonicalFilePath();
        if (canonical.isEmpty() || seen.contains(canonical)) continue;
        seen.insert(canonical);
        existing.append(song);
    }
    m_localSongs = existing;
    applyFavoriteStates(m_localSongs);
}

void MusicBridge::persistLocalLibrary()
{
    m_storageRoot.insert(QStringLiteral("localLibrary"), m_localSongs);
    saveLegacyStorage();
    emit localSongsChanged();
}

void MusicBridge::ensureLocalApi()
{
    if (m_shuttingDown) return;
    if (m_sidecarStarting && m_localApi.state() != QProcess::NotRunning) return;
    if (m_localApi.state() != QProcess::NotRunning) {
        m_localApi.kill();
        m_localApi.waitForFinished(1000);
    }

    const quint64 generation = ++m_sidecarGeneration;
    m_sidecarReady = false;
    m_sidecarStarting = true;
    m_sidecarNeteaseLogged = false;
    m_sidecarQqLogged = false;
    m_ownsLocalApi = false;

    const QString appDirectory = QCoreApplication::applicationDirPath();
    QString script = QDir(appDirectory).absoluteFilePath(QStringLiteral("netease_server.js"));
    bool bundledSidecar = QFileInfo::exists(script);
    if (!bundledSidecar) {
        const QString developmentScript = QString::fromUtf8(BETA_DEV_SIDECAR_PATH);
        if (QFileInfo(developmentScript).isFile()) script = developmentScript;
    }
    if (!QFile::exists(script)) {
        m_sidecarStarting = false;
        setLastError(QStringLiteral("内置音乐平台服务文件缺失"));
        QTimer::singleShot(0, this, [this] { show_toast(m_lastError); });
        return;
    }

    QTcpServer neteaseReservation;
    QTcpServer qqReservation;
    const bool portsReserved = neteaseReservation.listen(QHostAddress::LocalHost, 0)
        && qqReservation.listen(QHostAddress::LocalHost, 0);
    if (portsReserved) {
        m_neteasePort = neteaseReservation.serverPort();
        m_qqPort = qqReservation.serverPort();
    }
    if (!m_neteasePort || !m_qqPort) {
        m_sidecarStarting = false;
        setLastError(QStringLiteral("无法分配本地音乐平台服务端口"));
        QTimer::singleShot(0, this, [this] { show_toast(m_lastError); });
        return;
    }
    neteaseReservation.close();
    qqReservation.close();
    m_sidecarToken = (QUuid::createUuid().toString(QUuid::WithoutBraces)
                      + QUuid::createUuid().toString(QUuid::WithoutBraces)).toUtf8();
    m_network.setSidecarIdentity(m_neteasePort, m_qqPort, m_sidecarToken);
    const QString bundledNode = QDir(QFileInfo(script).absolutePath())
                                    .filePath(QStringLiteral("node/node.exe"));
    if (QFileInfo::exists(bundledNode)) {
        m_localApi.setProgram(bundledNode);
    } else if (!bundledSidecar) {
        const QString developmentNode = QStandardPaths::findExecutable(QStringLiteral("node"));
        if (developmentNode.isEmpty()) {
            m_sidecarStarting = false;
            setLastError(QStringLiteral("开发环境未找到 Node.js；请先在 qt 目录安装侧车依赖"));
            QTimer::singleShot(0, this, [this] { show_toast(m_lastError); });
            return;
        }
        m_localApi.setProgram(developmentNode);
    } else {
        m_sidecarStarting = false;
        setLastError(QStringLiteral("内置 Node.js 运行时缺失，拒绝从系统 PATH 启动"));
        QTimer::singleShot(0, this, [this] { show_toast(m_lastError); });
        return;
    }
    m_localApi.setArguments({script});
    m_localApi.setWorkingDirectory(QFileInfo(script).absolutePath());
    QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
    environment.insert(QStringLiteral("BETA_NETEASE_PORT"), QString::number(m_neteasePort));
    environment.insert(QStringLiteral("BETA_QQ_PORT"), QString::number(m_qqPort));
    environment.insert(QStringLiteral("BETA_PARENT_PID"),
                       QString::number(QCoreApplication::applicationPid()));
    environment.insert(QStringLiteral("BETA_SIDECAR_TOKEN"), QString::fromUtf8(m_sidecarToken));
    m_localApi.setProcessEnvironment(environment);

    appendTrace(QByteArray("sidecar:start program=") + m_localApi.program().toUtf8()
                + " ports=" + QByteArray::number(m_neteasePort) + ','
                + QByteArray::number(m_qqPort));
    m_localApi.start();
    // 冷启动（重启后/杀毒扫描 92MB node.exe 时）进程拉起可能耗时 2~4 秒，放宽启动等待上限。
    m_ownsLocalApi = m_localApi.waitForStarted(5000);
    if (!m_ownsLocalApi) {
        m_sidecarStarting = false;
        setLastError(QStringLiteral("内置音乐平台服务启动失败"));
        QTimer::singleShot(0, this, [this] { show_toast(m_lastError); });
        return;
    }
    if (QCoreApplication::arguments().contains(QStringLiteral("--sidecar-self-test"))) {
        for (int attempt = 0; attempt < 150; ++attempt) {
            if (probeSidecar(m_neteasePort, "netease", m_sidecarToken, 120)
                && probeSidecar(m_qqPort, "qq", m_sidecarToken, 120)) {
                m_sidecarReady = true;
                m_sidecarStarting = false;
                return;
            }
            QThread::msleep(100);
        }
        m_sidecarStarting = false;
        setLastError(QStringLiteral("内置音乐平台服务健康检查失败"));
        m_localApi.kill();
        m_localApi.waitForFinished(1000);
        m_ownsLocalApi = false;
        return;
    }
    // 常规桌面启动最多等待 25.5 秒（170 * 150ms），避免冷盘或杀毒扫描期间误杀正在初始化的 node.exe。
    QTimer::singleShot(150, this, [this, generation] { probeLocalApi(170, generation); });
}

bool MusicBridge::ensureSidecarAlive()
{
    if (m_sidecarReady && m_localApi.state() == QProcess::Running)
        return true;
    if (m_localApi.state() == QProcess::NotRunning && !m_sidecarStarting) {
        m_sidecarRestartCount = 0;
        ensureLocalApi();
    }
    return false;
}

void MusicBridge::probeLocalApi(int attemptsRemaining, quint64 generation)
{
    if (m_shuttingDown || generation != m_sidecarGeneration || m_sidecarReady)
        return;
    if (probeSidecar(m_neteasePort, "netease", m_sidecarToken, 100)
        && probeSidecar(m_qqPort, "qq", m_sidecarToken, 100)) {
        m_sidecarReady = true;
        m_sidecarStarting = false;
        m_sidecarRestartCount = 0;
        m_network.clearConnectionCache();
        setLastError({});
        appendTrace("sidecar:ready");

        if (m_hasPendingPlay) {
            const QJsonObject pendingSong = m_pendingPlaySong;
            const bool pendingAutoplay = m_pendingPlayAutoplay;
            const qint64 pendingResume = m_pendingPlayResumeMs;
            m_hasPendingPlay = false;
            m_pendingPlaySong = QJsonObject{};
            if (!pendingSong.isEmpty()
                && pendingSong.value(QStringLiteral("id")) == m_current.value(QStringLiteral("id"))) {
                requestPlayUrl(pendingSong, pendingAutoplay, pendingResume);
                requestLyrics(pendingSong);
            }
        }

        refreshAllAccountsOnLaunch();
        load_home_recommendations();
        return;
    }
    if (attemptsRemaining > 1 && m_localApi.state() != QProcess::NotRunning) {
        QTimer::singleShot(150, this, [this, attemptsRemaining, generation] {
            probeLocalApi(attemptsRemaining - 1, generation);
        });
        return;
    }
    m_sidecarStarting = false;
    setLastError(QStringLiteral("内置音乐平台服务启动超时，点击播放将自动重试"));
    appendTrace(QByteArray("sidecar:health-failed state=")
                + QByteArray::number(int(m_localApi.state())));
    if (m_localApi.state() != QProcess::NotRunning) {
        m_localApi.kill();
        m_localApi.waitForFinished(1000);
    }
    m_ownsLocalApi = false;
    show_toast(m_lastError);
}

QUrl MusicBridge::localApiUrl(const QString &path, const QUrlQuery &sourceQuery) const
{
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_neteasePort) + path);
    QUrlQuery query(sourceQuery);
    query.addQueryItem(QStringLiteral("timestamp"), QString::number(QDateTime::currentMSecsSinceEpoch()));
    url.setQuery(query);
    return url;
}

void MusicBridge::refreshSidecarCookies()
{
    QString neteaseCookie = m_cookie;
    if (!neteaseCookie.isEmpty()
        && !neteaseCookie.contains(QRegularExpression(QStringLiteral("(?:^|;\\s*)os=")))) {
        neteaseCookie += QStringLiteral("; os=pc");
    }
    m_network.setSidecarCookies(neteaseCookie.toUtf8(), m_qqCookie.toUtf8());
    appendTrace(QByteArray("auth:sidecar netease=")
                + (m_cookie.isEmpty() ? "empty"
                   : m_cookie.contains(QStringLiteral("MUSIC_U=")) ? "music-u" : "other")
                + " qq=" + (m_qqCookie.isEmpty() ? "empty" : "present"));
}

int MusicBridge::activeIndex() const
{
    // 默认提前 +250ms 补偿音频输出/解码延迟，并叠加单曲歌词快慢偏移（正 = 提前）。
    constexpr int kDefaultLyricCompensationMs = 250;
    return lyric_index_at(int(positionMs() + kDefaultLyricCompensationMs + m_lyricOffset));
}

int MusicBridge::lyric_index_at(int adjustedMilliseconds) const
{
    const double seconds = adjustedMilliseconds / 1000.0;
    // Lyrics are sorted by the parsers. This getter is evaluated by several
    // QML bindings on every media position notification, so use an upper-bound
    // search instead of scanning all elapsed lines for each binding.
    int first = 0;
    int last = m_lyrics.size();
    while (first < last) {
        const int middle = first + (last - first) / 2;
        if (m_lyrics.at(middle).toObject().value("time").toDouble() <= seconds)
            first = middle + 1;
        else
            last = middle;
    }
    return first - 1;
}

QString MusicBridge::highResolutionCover(QString url, const QString &source)
{
    url = url.trimmed().replace("&amp;", "&");
    if (url.startsWith(QStringLiteral("//")))
        url.prepend(QStringLiteral("https:"));
    else if (url.startsWith(QStringLiteral("http://")))
        url.replace(0, 4, QStringLiteral("https"));

    if (url.isEmpty() || url.contains(QStringLiteral("00000000000000"))) return {};

    // The providers often return a 150/300 px thumbnail by default.  Keep a
    // 1200 px master in the model so every QML surface can decode its own
    // DPR-aware texture instead of upscaling the first tiny list thumbnail.
    if (source == "netease" || url.contains("music.126.net"))
        return url.section('?', 0, 0) + "?param=1200y1200";

    if (source == "qq" || url.contains("gtimg.cn") || url.contains("q.qlogo.cn")) {
        url.replace("y.qq.com/music/photo_new/", "y.gtimg.cn/music/photo_new/");
        url.replace(QRegularExpression(QStringLiteral("R\\d+x\\d+M")), QStringLiteral("R800x800M"));
        url.replace("music/photo/album_300/", "music/photo/album_800/");
        url.replace(QRegularExpression(QStringLiteral("/(?:150|300|480|600)_albumpic_")), QStringLiteral("/800_albumpic_"));
        if (url.contains("q.qlogo.cn/headimg_dl")) {
            QUrl avatar(url);
            QUrlQuery avatarQuery(avatar);
            avatarQuery.removeAllQueryItems("spec");
            avatarQuery.addQueryItem("spec", "640");
            avatar.setQuery(avatarQuery);
            return avatar.toString();
        }
        return url;
    }

    return url;
}

QJsonArray MusicBridge::fallbackSongs()
{
    return {
        songObject(1824020871, QStringLiteral("热爱105°C的你"), QStringLiteral("阿肆"), QStringLiteral("热爱105°C的你"), QString(), 196),
        songObject(1824045033, QStringLiteral("漠河舞厅"), QStringLiteral("柳爽"), QStringLiteral("漠河舞厅"), QString(), 261),
        songObject(186016, QStringLiteral("晴天"), QStringLiteral("周杰伦"), QStringLiteral("叶惠美"), QString(), 269)
    };
}

void MusicBridge::show_toast(const QString &message) { m_toast = message; emit toastChanged(message); }
void MusicBridge::set_platform(const QString &value)
{
    if (value != QStringLiteral("netease") && value != QStringLiteral("qq")) return;
    if (value == m_platform) return;
    ++m_contentRequestSerial;
    ++m_playlistRequestSerial;
    m_activePlaylistKey.clear();
    m_platform = value;
    m_songs = {};
    m_queue = {};
    m_homePlaylists = {};
    emit songsChanged();
    emit queueChanged();
    m_homePlaylistsModel.setItems(m_homePlaylists);
    m_playlistDetail = {};
    emit playlistDetailChanged();
    m_userPlaylists = m_userPlaylistsByPlatform.value(m_platform).toArray();
    emit platformChanged(value);
    emit accountChanged();
    emit userPlaylistsChanged();
    saveLegacyStorage();
    load_home_recommendations();

    // 切换平台时，如果已登录但歌单列表为空，自动刷新用户歌单
    if (m_userPlaylists.isEmpty()) {
        if (m_platform == "qq" && m_accounts.contains("qq")) {
            requestQqUserPlaylists(m_accounts.value("qq").toObject().value("userId").toString());
        } else if (m_platform == "netease" && m_accounts.contains("netease")) {
            requestUserPlaylists(m_accounts.value("netease").toObject().value("userId").toString());
        }
    }
}
void MusicBridge::load_home_recommendations()
{
    ++m_contentRequestSerial;
    setLastError({});
    const QJsonArray cachedSongs = m_homeSongsByPlatform.value(m_platform).toArray();
    const QJsonArray cachedPlaylists = m_homePlaylistsByPlatform.value(m_platform).toArray();
    if (!cachedPlaylists.isEmpty()) setHomePlaylists(cachedPlaylists);
    if (!cachedSongs.isEmpty()) setSongs(cachedSongs);
    else setBusy(true);
    if (!ensureSidecarAlive()) return;
    if (m_platform == QStringLiteral("qq")) {
        requestQqHome();
        requestFastHomeSongs();
        return;
    }
    if (m_platform == "netease") requestHome();
    else { setSongs(fallbackSongs()); setBusy(false); }
}
void MusicBridge::load_browse(const QString &category)
{
    m_searchQuery = category == "all" ? QStringLiteral("热门歌曲") : category;
    emit searchQueryChanged(m_searchQuery);
    set_view_mode(QStringLiteral("browse"));
    requestSearch(m_searchQuery);
}
void MusicBridge::open_playlist(const QString &name, const QString &query, const QString &cover)
{
    m_playlistDetail = {{"name", name}, {"description", QStringLiteral("精选热门曲目")}, {"cover", cover}, {"source", m_platform}, {"count", 0}};
    emit playlistDetailChanged();
    m_searchQuery = query.isEmpty() ? name : query;
    emit searchQueryChanged(m_searchQuery);
    set_view_mode("playlist_detail");
    requestSearch(m_searchQuery);
}
void MusicBridge::set_view_mode(const QString &mode)
{
    const bool changed = (m_viewMode != mode);
    if (changed) {
        m_viewMode = mode;
        emit viewModeChanged(mode);
    }
    if (changed && mode == QStringLiteral("discover")) {
        m_activePlaylistKey.clear();
        const QJsonArray cachedHome = m_homeSongsByPlatform.value(m_platform).toArray();
        if (!cachedHome.isEmpty()) {
            if (m_songs != cachedHome) setSongs(cachedHome);
        } else if (m_sidecarReady) {
            load_home_recommendations();
        }
    }
}

void MusicBridge::requestHome()
{
    const quint64 contentSerial = m_contentRequestSerial;
    requestNeteaseHomePlaylists();
    // 主页推荐使用网易云精选歌单 3778678，其歌曲带
    // 真实的 fee/privileges（VIP 信息正确）。/personalized/newsong 返回的歌
    // 曲几乎全是 fee=8 的试听曲，导致 VIP 标记无法正确识别。
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_neteasePort)
             + QStringLiteral("/playlist/track/all"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("id"), QStringLiteral("3778678"));
    query.addQueryItem(QStringLiteral("limit"), QStringLiteral("100"));
    query.addQueryItem(QStringLiteral("offset"), QStringLiteral("0"));
    url.setQuery(query);
    QNetworkRequest request{url};
    request.setTransferTimeout(15000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, contentSerial] {
        const auto data = reply->readAll(); const auto error = reply->error(); reply->deleteLater();
        if (contentSerial != m_contentRequestSerial || m_platform != QStringLiteral("netease")) return;
        appendTrace(QByteArray("home:reply error=") + QByteArray::number(int(error))
                    + " bytes=" + QByteArray::number(data.size()));
        if (error == QNetworkReply::NoError && !data.isEmpty()) handleNeteaseHomeSongs(data);
        else { setBusy(false); setLastError(QStringLiteral("网易云推荐加载失败")); show_toast(m_lastError); }
    });
}

void MusicBridge::requestFastHomeSongs()
{
    const QString source = m_platform;
    const quint64 contentSerial = m_contentRequestSerial;
    if (source != QStringLiteral("qq")) return;

    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort)
             + QStringLiteral("/getNewSongs"));
    QUrlQuery params;
    params.addQueryItem(QStringLiteral("type"), QStringLiteral("5"));
    url.setQuery(params);

    QNetworkRequest request(url);
    request.setTransferTimeout(12000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, source, contentSerial] {
        const QByteArray payload = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        reply->deleteLater();
        if (!ok || payload.isEmpty() || source != m_platform
            || contentSerial != m_contentRequestSerial) return;

        const QJsonObject root = QJsonDocument::fromJson(payload).object();
        const QJsonArray songlist = root.value(QStringLiteral("response")).toObject()
            .value(QStringLiteral("new_song")).toObject()
            .value(QStringLiteral("data")).toObject()
            .value(QStringLiteral("songlist")).toArray();
        if (songlist.isEmpty()) return;

        const QByteArray normalized = QJsonDocument(
            QJsonObject{{QStringLiteral("data"), QJsonObject{{QStringLiteral("list"), songlist}}}})
            .toJson(QJsonDocument::Compact);
        const QJsonArray prevSongs = m_songs;
        const QJsonArray prevQueue = m_queue;
        handleQqSongs(normalized);
        if (!m_songs.isEmpty()) {
            m_homeSongsByPlatform.insert(QStringLiteral("qq"), m_songs);
            saveLegacyStorage();
            // 如果请求回来时用户已经切去了歌单详情/搜索页，只静默更新首页缓存，不覆盖当前页面列表和播放队列
            if (m_viewMode != QStringLiteral("discover") && !prevSongs.isEmpty()) {
                m_songs = prevSongs;
                m_queue = prevQueue;
                emit songsChanged();
                emit queueChanged();
            }
        }
    });
}

void MusicBridge::requestNeteaseHomePlaylists()
{
    const quint64 contentSerial = m_contentRequestSerial;
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("limit"), QStringLiteral("6"));
    query.addQueryItem(QStringLiteral("timestamp"), QString::number(QDateTime::currentMSecsSinceEpoch()));
    QNetworkRequest request{localApiUrl(QStringLiteral("/personalized"), query)};
    request.setTransferTimeout(15000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, contentSerial] {
        const QByteArray payload = reply->readAll();
        const auto error = reply->error();
        reply->deleteLater();
        if (contentSerial != m_contentRequestSerial || m_platform != QStringLiteral("netease")) return;
        if (error != QNetworkReply::NoError || payload.isEmpty()) return;
        const QJsonArray raw = QJsonDocument::fromJson(payload).object().value(QStringLiteral("result")).toArray();
        QJsonArray playlists;
        for (const QJsonValue &value : raw) {
            const QJsonObject item = value.toObject();
            const QString id = QString::number(item.value(QStringLiteral("id")).toInteger());
            if (id == QStringLiteral("0")) continue;
            playlists.append(QJsonObject{
                {QStringLiteral("id"), id},
                {QStringLiteral("name"), item.value(QStringLiteral("name")).toString()},
                {QStringLiteral("description"), item.value(QStringLiteral("copywriter")).toString()},
                {QStringLiteral("cover"), highResolutionCover(item.value(QStringLiteral("picUrl")).toString(), QStringLiteral("netease"))},
                {QStringLiteral("trackCount"), item.value(QStringLiteral("trackCount")).toInt()},
                {QStringLiteral("source"), QStringLiteral("netease")}
            });
        }
        if (!playlists.isEmpty()) setHomePlaylists(playlists);
    });
}
void MusicBridge::search(const QString &query)
{
    if (query.trimmed().isEmpty()) return;
    m_searchQuery = query; emit searchQueryChanged(query); set_view_mode("search");
    add_search_history(query);
    m_searchArtists.clear();
    m_searchAlbums.clear();
    m_searchPlaylists.clear();
    m_searchPlaylistsJson = {};
    emit searchExtrasChanged();
    setBusy(true);
    setLastError({});
    if (!ensureSidecarAlive()) {
        show_toast(QStringLiteral("本地音乐服务正在恢复，请稍候片刻重试搜索"));
        setBusy(false);
        return;
    }
    requestSearch(query);
}
void MusicBridge::add_search_history(const QString &query)
{
    const QString trimmed = query.trimmed();
    if (trimmed.isEmpty()) return;
    m_searchHistory.removeAll(trimmed);
    m_searchHistory.prepend(trimmed);
    while (m_searchHistory.size() > 10) m_searchHistory.removeLast();
    saveLegacyStorage();
    emit searchHistoryChanged();
}
void MusicBridge::remove_search_history_item(const QString &query)
{
    m_searchHistory.removeAll(query);
    saveLegacyStorage();
    emit searchHistoryChanged();
}
void MusicBridge::clear_search_history()
{
    m_searchHistory.clear();
    saveLegacyStorage();
    emit searchHistoryChanged();
}
void MusicBridge::requestSearch(const QString &query)
{
    const quint64 contentSerial = ++m_contentRequestSerial;
    if (m_viewMode == QStringLiteral("search"))
        requestSearchExtras(query, contentSerial);
    if (m_platform == "qq") { requestQqSearch(query); return; }
    QNetworkRequest request{QUrl(QString::fromLatin1(kNeteaseBase) + "/api/cloudsearch/pc")};
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/x-www-form-urlencoded");
    request.setRawHeader("User-Agent", "Mozilla/5.0"); request.setRawHeader("Referer", "https://music.163.com/");
    request.setTransferTimeout(15000);
    QUrlQuery form; form.addQueryItem("s", query); form.addQueryItem("type", "1"); form.addQueryItem("limit", "30"); form.addQueryItem("offset", "0");
    auto *reply = m_network.post(request, form.query(QUrl::FullyEncoded).toUtf8());
    connect(reply, &QNetworkReply::finished, this, [this, reply, query, contentSerial] {
        const auto data = reply->readAll(); const auto error = reply->error(); reply->deleteLater();
        if (contentSerial != m_contentRequestSerial || m_platform != QStringLiteral("netease")
            || query != m_searchQuery) return;
        if (error == QNetworkReply::NoError && !data.isEmpty()) handleSongs(data, false);
        else { setBusy(false); setLastError(QStringLiteral("网易云搜索失败")); show_toast(m_lastError); }
    });
}

void MusicBridge::requestSearchExtras(const QString &query, quint64 contentSerial)
{
    const QString platform = m_platform;
    if (platform == QStringLiteral("netease")) {
        auto fetchType = [this, query, contentSerial](const QString &typeCode, auto handler) {
            QNetworkRequest req{QUrl(QString::fromLatin1(kNeteaseBase) + QStringLiteral("/api/cloudsearch/pc"))};
            req.setHeader(QNetworkRequest::ContentTypeHeader, "application/x-www-form-urlencoded");
            req.setRawHeader("User-Agent", "Mozilla/5.0");
            req.setRawHeader("Referer", "https://music.163.com/");
            req.setTransferTimeout(15000);
            QUrlQuery form;
            form.addQueryItem(QStringLiteral("s"), query);
            form.addQueryItem(QStringLiteral("type"), typeCode);
            form.addQueryItem(QStringLiteral("limit"), QStringLiteral("18"));
            form.addQueryItem(QStringLiteral("offset"), QStringLiteral("0"));
            auto *reply = m_network.post(req, form.query(QUrl::FullyEncoded).toUtf8());
            connect(reply, &QNetworkReply::finished, this, [this, reply, query, contentSerial, handler] {
                const QByteArray payload = reply->readAll();
                const bool ok = reply->error() == QNetworkReply::NoError;
                reply->deleteLater();
                if (!ok || payload.isEmpty() || contentSerial != m_contentRequestSerial
                    || m_platform != QStringLiteral("netease") || query != m_searchQuery)
                    return;
                handler(QJsonDocument::fromJson(payload).object().value(QStringLiteral("result")).toObject());
                emit searchExtrasChanged();
            });
        };

        fetchType(QStringLiteral("100"), [this](const QJsonObject &res) {
            QVariantList out;
            for (const QJsonValue &v : res.value(QStringLiteral("artists")).toArray()) {
                const QJsonObject a = v.toObject();
                const QString id = QString::number(a.value(QStringLiteral("id")).toInteger());
                const QString name = a.value(QStringLiteral("name")).toString();
                if (id == QStringLiteral("0") || name.isEmpty()) continue;
                QString cover = a.value(QStringLiteral("picUrl")).toString(a.value(QStringLiteral("img1v1Url")).toString());
                out.append(QVariantMap{
                    {QStringLiteral("id"), id},
                    {QStringLiteral("name"), name},
                    {QStringLiteral("cover"), highResolutionCover(cover, QStringLiteral("netease"))},
                    {QStringLiteral("albumCount"), a.value(QStringLiteral("albumSize")).toInt()},
                    {QStringLiteral("songCount"), a.value(QStringLiteral("musicSize")).toInt()},
                    {QStringLiteral("source"), QStringLiteral("netease")}
                });
            }
            m_searchArtists = out;
        });

        fetchType(QStringLiteral("10"), [this](const QJsonObject &res) {
            QVariantList out;
            for (const QJsonValue &v : res.value(QStringLiteral("albums")).toArray()) {
                const QJsonObject al = v.toObject();
                const QString id = QString::number(al.value(QStringLiteral("id")).toInteger());
                const QString name = al.value(QStringLiteral("name")).toString();
                if (id == QStringLiteral("0") || name.isEmpty()) continue;
                const QString artist = al.value(QStringLiteral("artist")).toObject().value(QStringLiteral("name")).toString();
                const qint64 pubMs = al.value(QStringLiteral("publishTime")).toInteger();
                const QString year = pubMs > 0 ? QDateTime::fromMSecsSinceEpoch(pubMs).toString(QStringLiteral("yyyy-MM-dd")) : QString();
                out.append(QVariantMap{
                    {QStringLiteral("id"), id},
                    {QStringLiteral("name"), name},
                    {QStringLiteral("artist"), artist},
                    {QStringLiteral("cover"), highResolutionCover(al.value(QStringLiteral("picUrl")).toString(), QStringLiteral("netease"))},
                    {QStringLiteral("publishDate"), year},
                    {QStringLiteral("songCount"), al.value(QStringLiteral("size")).toInt()},
                    {QStringLiteral("source"), QStringLiteral("netease")}
                });
            }
            m_searchAlbums = out;
        });

        fetchType(QStringLiteral("1000"), [this](const QJsonObject &res) {
            QVariantList out;
            QJsonArray rawJson;
            for (const QJsonValue &v : res.value(QStringLiteral("playlists")).toArray()) {
                const QJsonObject pl = v.toObject();
                const QString id = QString::number(pl.value(QStringLiteral("id")).toInteger());
                const QString name = pl.value(QStringLiteral("name")).toString();
                if (id == QStringLiteral("0") || name.isEmpty()) continue;
                const QString cover = highResolutionCover(pl.value(QStringLiteral("coverImgUrl")).toString(), QStringLiteral("netease"));
                const QString creator = pl.value(QStringLiteral("creator")).toObject().value(QStringLiteral("nickname")).toString();
                const int count = pl.value(QStringLiteral("trackCount")).toInt();
                out.append(QVariantMap{
                    {QStringLiteral("id"), id},
                    {QStringLiteral("name"), name},
                    {QStringLiteral("creator"), creator},
                    {QStringLiteral("cover"), cover},
                    {QStringLiteral("trackCount"), count},
                    {QStringLiteral("playCount"), pl.value(QStringLiteral("playCount")).toInteger()},
                    {QStringLiteral("source"), QStringLiteral("netease")}
                });
                rawJson.append(QJsonObject{
                    {QStringLiteral("id"), id},
                    {QStringLiteral("name"), name},
                    {QStringLiteral("description"), creator.isEmpty() ? QStringLiteral("网易云歌单") : QStringLiteral("创建者：%1").arg(creator)},
                    {QStringLiteral("cover"), cover},
                    {QStringLiteral("count"), count},
                    {QStringLiteral("source"), QStringLiteral("netease")}
                });
            }
            m_searchPlaylists = out;
            m_searchPlaylistsJson = rawJson;
        });
        return;
    }

    if (platform == QStringLiteral("qq")) {
        // 1. QQ Smartbox：快速获取匹配的歌手与专辑
        QUrl sbUrl(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/getSmartbox"));
        QUrlQuery sbParams;
        sbParams.addQueryItem(QStringLiteral("key"), query);
        sbUrl.setQuery(sbParams);
        QNetworkRequest sbReq(sbUrl);
        sbReq.setTransferTimeout(12000);
        auto *sbReply = m_network.get(sbReq);
        connect(sbReply, &QNetworkReply::finished, this, [this, sbReply, query, contentSerial] {
            const QByteArray payload = sbReply->readAll();
            const bool ok = sbReply->error() == QNetworkReply::NoError;
            sbReply->deleteLater();
            if (!ok || payload.isEmpty() || contentSerial != m_contentRequestSerial
                || m_platform != QStringLiteral("qq") || query != m_searchQuery)
                return;
            const QJsonObject root = QJsonDocument::fromJson(payload).object();
            const QJsonObject data = root.value(QStringLiteral("response")).toObject().value(QStringLiteral("data")).toObject();

            QSet<QString> seenArtists;
            for (const QVariant &existing : m_searchArtists)
                seenArtists.insert(existing.toMap().value(QStringLiteral("id")).toString());
            QVariantList newArtists;
            for (const QJsonValue &v : data.value(QStringLiteral("singer")).toObject().value(QStringLiteral("itemlist")).toArray()) {
                const QJsonObject s = v.toObject();
                const QString mid = s.value(QStringLiteral("mid")).toString();
                const QString name = s.value(QStringLiteral("name")).toString();
                if (mid.isEmpty() || name.isEmpty() || seenArtists.contains(mid)) continue;
                seenArtists.insert(mid);
                QString cover = s.value(QStringLiteral("pic")).toString();
                if (cover.isEmpty())
                    cover = QStringLiteral("https://y.gtimg.cn/music/photo_new/T001R300x300M000%1.jpg").arg(mid);
                newArtists.append(QVariantMap{
                    {QStringLiteral("id"), mid},
                    {QStringLiteral("name"), name},
                    {QStringLiteral("cover"), cover},
                    {QStringLiteral("albumCount"), 0},
                    {QStringLiteral("songCount"), 0},
                    {QStringLiteral("source"), QStringLiteral("qq")}
                });
            }
            if (!newArtists.isEmpty()) {
                for (const QVariant &e : m_searchArtists) newArtists.append(e);
                m_searchArtists = newArtists;
            }

            QSet<QString> seenAlbums;
            for (const QVariant &existing : m_searchAlbums)
                seenAlbums.insert(existing.toMap().value(QStringLiteral("id")).toString());
            QVariantList newAlbums;
            for (const QJsonValue &v : data.value(QStringLiteral("album")).toObject().value(QStringLiteral("itemlist")).toArray()) {
                const QJsonObject al = v.toObject();
                const QString mid = al.value(QStringLiteral("mid")).toString();
                const QString name = al.value(QStringLiteral("name")).toString();
                if (mid.isEmpty() || name.isEmpty() || seenAlbums.contains(mid)) continue;
                seenAlbums.insert(mid);
                QString cover = al.value(QStringLiteral("pic")).toString();
                if (cover.isEmpty())
                    cover = QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R500x500M000%1.jpg").arg(mid);
                newAlbums.append(QVariantMap{
                    {QStringLiteral("id"), mid},
                    {QStringLiteral("name"), name},
                    {QStringLiteral("artist"), al.value(QStringLiteral("singer")).toString()},
                    {QStringLiteral("cover"), highResolutionCover(cover, QStringLiteral("qq"))},
                    {QStringLiteral("publishDate"), QString()},
                    {QStringLiteral("songCount"), 0},
                    {QStringLiteral("source"), QStringLiteral("qq")}
                });
            }
            if (!newAlbums.isEmpty()) {
                for (const QVariant &e : m_searchAlbums) newAlbums.append(e);
                m_searchAlbums = newAlbums;
            }
            emit searchExtrasChanged();
        });

        // 2. QQ 专辑搜索（t=8）补齐完整专辑列表与发行日期
        QUrl alUrl(QStringLiteral("https://c.y.qq.com/soso/fcgi-bin/client_search_cp"));
        QUrlQuery alParams;
        alParams.addQueryItem(QStringLiteral("w"), query);
        alParams.addQueryItem(QStringLiteral("t"), QStringLiteral("8"));
        alParams.addQueryItem(QStringLiteral("p"), QStringLiteral("1"));
        alParams.addQueryItem(QStringLiteral("n"), QStringLiteral("18"));
        alParams.addQueryItem(QStringLiteral("format"), QStringLiteral("json"));
        alUrl.setQuery(alParams);
        QNetworkRequest alReq(alUrl);
        alReq.setRawHeader("Referer", "https://y.qq.com/");
        alReq.setRawHeader("User-Agent", "Mozilla/5.0");
        alReq.setTransferTimeout(12000);
        auto *alReply = m_network.get(alReq);
        connect(alReply, &QNetworkReply::finished, this, [this, alReply, query, contentSerial] {
            const QByteArray payload = alReply->readAll();
            const bool ok = alReply->error() == QNetworkReply::NoError;
            alReply->deleteLater();
            if (!ok || payload.isEmpty() || contentSerial != m_contentRequestSerial
                || m_platform != QStringLiteral("qq") || query != m_searchQuery)
                return;
            const QJsonArray list = QJsonDocument::fromJson(payload).object()
                .value(QStringLiteral("data")).toObject()
                .value(QStringLiteral("album")).toObject()
                .value(QStringLiteral("list")).toArray();
            if (list.isEmpty()) return;
            QSet<QString> seen;
            for (const QVariant &existing : m_searchAlbums)
                seen.insert(existing.toMap().value(QStringLiteral("id")).toString());
            for (const QJsonValue &v : list) {
                const QJsonObject al = v.toObject();
                const QString mid = al.value(QStringLiteral("albumMID")).toString();
                const QString name = al.value(QStringLiteral("albumName")).toString();
                if (mid.isEmpty() || name.isEmpty() || seen.contains(mid)) continue;
                seen.insert(mid);
                QString cover = al.value(QStringLiteral("albumPic")).toString();
                if (cover.isEmpty())
                    cover = QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R500x500M000%1.jpg").arg(mid);
                m_searchAlbums.append(QVariantMap{
                    {QStringLiteral("id"), mid},
                    {QStringLiteral("name"), name},
                    {QStringLiteral("artist"), al.value(QStringLiteral("singerName")).toString()},
                    {QStringLiteral("cover"), highResolutionCover(cover, QStringLiteral("qq"))},
                    {QStringLiteral("publishDate"), al.value(QStringLiteral("publicTime")).toString()},
                    {QStringLiteral("songCount"), al.value(QStringLiteral("song_count")).toInt()},
                    {QStringLiteral("source"), QStringLiteral("qq")}
                });
            }
            emit searchExtrasChanged();
        });
    }
}

void MusicBridge::open_artist_detail(const QString &artistId, const QString &name,
                                     const QString &cover, const QString &source)
{
    const QString src = source.isEmpty() ? m_platform : source;
    const quint64 contentSerial = ++m_contentRequestSerial;
    m_activePlaylistKey = src + QStringLiteral(":artist:") + artistId;
    m_playlistDetail = {
        {QStringLiteral("id"), artistId},
        {QStringLiteral("name"), name},
        {QStringLiteral("description"), QStringLiteral("歌手热门单曲")},
        {QStringLiteral("cover"), cover},
        {QStringLiteral("source"), src},
        {QStringLiteral("kind"), QStringLiteral("artist")},
        {QStringLiteral("count"), 0}
    };
    emit playlistDetailChanged();
    setSongs({});
    set_view_mode(QStringLiteral("playlist_detail"));
    setBusy(true);

    if (src == QStringLiteral("netease") && m_neteasePort > 0 && !artistId.isEmpty()) {
        // 拉取歌手简介与高清头像，同时分页拉取歌手全部热门歌曲（突破 /artists 仅返回 50 首的限制）
        QUrl infoUrl(QStringLiteral("http://127.0.0.1:") + QString::number(m_neteasePort) + QStringLiteral("/artists"));
        QUrlQuery infoQ;
        infoQ.addQueryItem(QStringLiteral("id"), artistId);
        infoUrl.setQuery(infoQ);
        QNetworkRequest infoReq(infoUrl);
        infoReq.setTransferTimeout(12000);
        auto *infoReply = m_network.get(infoReq);
        connect(infoReply, &QNetworkReply::finished, this, [this, infoReply, contentSerial] {
            const QByteArray payload = infoReply->readAll();
            const bool ok = infoReply->error() == QNetworkReply::NoError;
            infoReply->deleteLater();
            if (!ok || payload.isEmpty() || contentSerial != m_contentRequestSerial) return;
            const QJsonObject artist = QJsonDocument::fromJson(payload).object().value(QStringLiteral("artist")).toObject();
            const QString brief = artist.value(QStringLiteral("briefDesc")).toString().trimmed();
            const QString pic = highResolutionCover(artist.value(QStringLiteral("picUrl")).toString(), QStringLiteral("netease"));
            if (!brief.isEmpty()) m_playlistDetail.insert(QStringLiteral("description"), brief);
            if (!pic.isEmpty()) m_playlistDetail.insert(QStringLiteral("cover"), pic);
            emit playlistDetailChanged();
        });

        fetchNeteaseArtistPage(artistId, name, 0, {}, contentSerial);
        return;
    }

    if (src == QStringLiteral("qq") && m_qqPort > 0 && !artistId.isEmpty()) {
        fetchQqArtistPage(artistId, name, 1, {}, contentSerial);
        return;
    }

    m_searchQuery = name;
    requestSearch(name);
}

void MusicBridge::fetchNeteaseArtistPage(const QString &artistId, const QString &name,
                                         int offset, const QJsonArray &accumulated,
                                         quint64 contentSerial)
{
    constexpr int kPageLimit = 100;
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_neteasePort) + QStringLiteral("/artist/songs"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("id"), artistId);
    q.addQueryItem(QStringLiteral("order"), QStringLiteral("hot"));
    q.addQueryItem(QStringLiteral("limit"), QString::number(kPageLimit));
    q.addQueryItem(QStringLiteral("offset"), QString::number(offset));
    url.setQuery(q);
    QNetworkRequest req(url);
    req.setTransferTimeout(15000);
    auto *reply = m_network.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, artistId, name, offset, accumulated, contentSerial] {
        const QByteArray payload = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        reply->deleteLater();
        if (contentSerial != m_contentRequestSerial) return;
        setBusy(false);

        QJsonArray merged = accumulated;
        QSet<QString> seen;
        for (const QJsonValue &v : merged) seen.insert(v.toObject().value(QStringLiteral("id")).toString());

        bool hasMore = false;
        int added = 0;
        if (ok && !payload.isEmpty()) {
            const QJsonObject root = QJsonDocument::fromJson(payload).object();
            hasMore = root.value(QStringLiteral("more")).toBool(false);
            const QJsonArray songs = root.value(QStringLiteral("songs")).toArray();
            for (const QJsonValue &entry : songs) {
                const QJsonObject item = entry.toObject();
                const qint64 id = item.value(QStringLiteral("id")).toInteger();
                if (!id) continue;
                const QString fullId = QStringLiteral("ncm-") + QString::number(id);
                if (seen.contains(fullId)) continue;
                seen.insert(fullId);
                const QJsonObject album = item.value(QStringLiteral("al")).toObject();
                QStringList names;
                for (const QJsonValue &ar : item.value(QStringLiteral("ar")).toArray())
                    names << ar.toObject().value(QStringLiteral("name")).toString();
                if (names.isEmpty()) names << name;
                int fee = jsonInteger(item.value(QStringLiteral("privilege")).toObject().value(QStringLiteral("fee")),
                                      jsonInteger(item.value(QStringLiteral("fee"))));
                QString cover = highResolutionCover(album.value(QStringLiteral("picUrl")).toString(), QStringLiteral("netease"));
                if (cover.isEmpty()) cover = m_playlistDetail.value(QStringLiteral("cover")).toString();
                QJsonObject song = songObject(id, item.value(QStringLiteral("name")).toString(),
                                              names.join(QStringLiteral(", ")),
                                              album.value(QStringLiteral("name")).toString(),
                                              cover,
                                              int(item.value(QStringLiteral("dt")).toDouble() / 1000.0));
                song.insert(QStringLiteral("vip"), fee == 1 || fee == 4);
                merged.append(song);
                ++added;
            }
        }

        if (!merged.isEmpty()) {
            m_playlistDetail.insert(QStringLiteral("count"), merged.size());
            emit playlistDetailChanged();
            setSongs(merged);
            if (hasMore && added > 0) {
                fetchNeteaseArtistPage(artistId, name, offset + kPageLimit, merged, contentSerial);
            }
            return;
        }

        if (offset == 0) {
            m_searchQuery = name;
            requestSearch(name);
        }
    });
}

void MusicBridge::fetchQqArtistPage(const QString &artistId, const QString &name,
                                    int page, const QJsonArray &accumulated,
                                    quint64 contentSerial)
{
    constexpr int kPageLimit = 100;
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/getSingerHotsong"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("singermid"), artistId);
    q.addQueryItem(QStringLiteral("limit"), QString::number(kPageLimit));
    q.addQueryItem(QStringLiteral("page"), QString::number(page));
    url.setQuery(q);
    QNetworkRequest req(url);
    req.setTransferTimeout(15000);
    auto *reply = m_network.get(req);
    connect(reply, &QNetworkReply::finished, this, [this, reply, artistId, name, page, accumulated, contentSerial] {
        const QByteArray payload = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        reply->deleteLater();
        if (contentSerial != m_contentRequestSerial) return;
        setBusy(false);

        QJsonArray merged = accumulated;
        QSet<QString> seen;
        for (const QJsonValue &v : merged) seen.insert(v.toObject().value(QStringLiteral("id")).toString());

        int rawCount = 0;
        int added = 0;
        if (ok && !payload.isEmpty()) {
            const QJsonObject root = QJsonDocument::fromJson(payload).object();
            const QJsonObject resp = root.value(QStringLiteral("response")).toObject();
            const QJsonObject singerData = resp.value(QStringLiteral("singer")).toObject().value(QStringLiteral("data")).toObject();
            QJsonArray raw = singerData.value(QStringLiteral("songlist")).toArray();
            if (raw.isEmpty()) raw = resp.value(QStringLiteral("data")).toObject().value(QStringLiteral("list")).toArray();
            rawCount = raw.size();
            for (const QJsonValue &entry : raw) {
                QJsonObject item = entry.toObject();
                if (item.contains(QStringLiteral("songInfo"))) item = item.value(QStringLiteral("songInfo")).toObject();
                else if (item.contains(QStringLiteral("musicData"))) item = item.value(QStringLiteral("musicData")).toObject();
                const QString mid = item.value(QStringLiteral("mid")).toString(item.value(QStringLiteral("songmid")).toString());
                if (mid.isEmpty()) continue;
                const QString fullId = QStringLiteral("qq-") + mid;
                if (seen.contains(fullId)) continue;
                seen.insert(fullId);
                QStringList artists;
                for (const QJsonValue &s : item.value(QStringLiteral("singer")).toArray())
                    artists << s.toObject().value(QStringLiteral("name")).toString();
                if (artists.isEmpty()) artists << name;
                const QJsonObject album = item.value(QStringLiteral("album")).toObject();
                const QString albumMid = album.value(QStringLiteral("mid")).toString(item.value(QStringLiteral("albummid")).toString());
                const QString coverUrl = albumMid.isEmpty()
                    ? QString()
                    : QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R800x800M000%1.jpg").arg(albumMid);
                const QJsonObject pay = item.value(QStringLiteral("pay")).toObject();
                const int payPlay = jsonInteger(pay.value(QStringLiteral("pay_play")), jsonInteger(pay.value(QStringLiteral("payplay")), -1));
                const QString mediaMid = item.value(QStringLiteral("file")).toObject().value(QStringLiteral("media_mid")).toString(
                    item.value(QStringLiteral("strMediaMid")).toString());
                merged.append(QJsonObject{
                    {QStringLiteral("id"), fullId},
                    {QStringLiteral("platformId"), mid},
                    {QStringLiteral("songId"), jsonInt64(item.value(QStringLiteral("id"))) > 0 ? jsonInt64(item.value(QStringLiteral("id"))) : jsonInt64(item.value(QStringLiteral("songid")))},
                    {QStringLiteral("mediaMid"), mediaMid},
                    {QStringLiteral("name"), item.value(QStringLiteral("name")).toString(item.value(QStringLiteral("songname")).toString())},
                    {QStringLiteral("artist"), artists.join(QStringLiteral(", "))},
                    {QStringLiteral("album"), album.value(QStringLiteral("name")).toString(item.value(QStringLiteral("albumname")).toString())},
                    {QStringLiteral("cover"), highResolutionCover(coverUrl, QStringLiteral("qq"))},
                    {QStringLiteral("duration"), item.value(QStringLiteral("interval")).toInt(item.value(QStringLiteral("duration")).toInt())},
                    {QStringLiteral("source"), QStringLiteral("qq")},
                    {QStringLiteral("vip"), payPlay == 1},
                    {QStringLiteral("isLiked"), false}
                });
                ++added;
            }
        }

        if (!merged.isEmpty()) {
            m_playlistDetail.insert(QStringLiteral("count"), merged.size());
            emit playlistDetailChanged();
            setSongs(merged);
            if (rawCount >= kPageLimit && added > 0) {
                fetchQqArtistPage(artistId, name, page + 1, merged, contentSerial);
            }
            return;
        }

        if (page == 1) {
            m_searchQuery = name;
            requestQqSearch(name);
        }
    });
}

void MusicBridge::open_album_detail(const QString &albumId, const QString &name,
                                    const QString &artist, const QString &cover,
                                    const QString &source)
{
    const QString src = source.isEmpty() ? m_platform : source;
    const quint64 contentSerial = ++m_contentRequestSerial;
    m_activePlaylistKey = src + QStringLiteral(":album:") + albumId;
    m_playlistDetail = {
        {QStringLiteral("id"), albumId},
        {QStringLiteral("name"), name},
        {QStringLiteral("description"), artist.isEmpty() ? QStringLiteral("精选专辑曲目") : QStringLiteral("歌手：%1").arg(artist)},
        {QStringLiteral("cover"), cover},
        {QStringLiteral("source"), src},
        {QStringLiteral("kind"), QStringLiteral("album")},
        {QStringLiteral("count"), 0}
    };
    emit playlistDetailChanged();
    setSongs({});
    set_view_mode(QStringLiteral("playlist_detail"));
    setBusy(true);

    if (src == QStringLiteral("netease") && m_neteasePort > 0 && !albumId.isEmpty()) {
        QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_neteasePort) + QStringLiteral("/album"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("id"), albumId);
        url.setQuery(q);
        QNetworkRequest req(url);
        req.setTransferTimeout(15000);
        auto *reply = m_network.get(req);
        connect(reply, &QNetworkReply::finished, this, [this, reply, contentSerial, name, artist, cover] {
            const QByteArray payload = reply->readAll();
            const bool ok = reply->error() == QNetworkReply::NoError;
            reply->deleteLater();
            if (contentSerial != m_contentRequestSerial) return;
            setBusy(false);
            if (ok && !payload.isEmpty()) {
                const QJsonObject root = QJsonDocument::fromJson(payload).object();
                const QJsonObject al = root.value(QStringLiteral("album")).toObject();
                const QJsonArray songs = root.value(QStringLiteral("songs")).toArray();
                const QString alCover = highResolutionCover(al.value(QStringLiteral("picUrl")).toString(cover), QStringLiteral("netease"));
                QJsonArray parsed;
                for (const QJsonValue &entry : songs) {
                    const QJsonObject item = entry.toObject();
                    const qint64 id = item.value(QStringLiteral("id")).toInteger();
                    if (!id) continue;
                    QStringList names;
                    for (const QJsonValue &ar : item.value(QStringLiteral("ar")).toArray())
                        names << ar.toObject().value(QStringLiteral("name")).toString();
                    int fee = jsonInteger(item.value(QStringLiteral("privilege")).toObject().value(QStringLiteral("fee")),
                                          jsonInteger(item.value(QStringLiteral("fee"))));
                    QJsonObject song = songObject(id, item.value(QStringLiteral("name")).toString(),
                                                  names.isEmpty() ? artist : names.join(QStringLiteral(", ")),
                                                  al.value(QStringLiteral("name")).toString(name),
                                                  alCover,
                                                  int(item.value(QStringLiteral("dt")).toDouble() / 1000.0));
                    song.insert(QStringLiteral("vip"), fee == 1 || fee == 4);
                    parsed.append(song);
                }
                if (!parsed.isEmpty()) {
                    const QString desc = al.value(QStringLiteral("description")).toString().trimmed();
                    if (!desc.isEmpty()) m_playlistDetail.insert(QStringLiteral("description"), desc);
                    if (!alCover.isEmpty()) m_playlistDetail.insert(QStringLiteral("cover"), alCover);
                    m_playlistDetail.insert(QStringLiteral("count"), parsed.size());
                    emit playlistDetailChanged();
                    setSongs(parsed);
                    return;
                }
            }
            m_searchQuery = artist.isEmpty() ? name : (name + QLatin1Char(' ') + artist);
            requestSearch(m_searchQuery);
        });
        return;
    }

    if (src == QStringLiteral("qq") && m_qqPort > 0 && !albumId.isEmpty()) {
        QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/getAlbumSongs"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("albummid"), albumId);
        q.addQueryItem(QStringLiteral("limit"), QStringLiteral("9999"));
        url.setQuery(q);
        QNetworkRequest req(url);
        req.setTransferTimeout(15000);
        auto *reply = m_network.get(req);
        connect(reply, &QNetworkReply::finished, this, [this, reply, contentSerial, albumId, name, artist, cover] {
            const QByteArray payload = reply->readAll();
            const bool ok = reply->error() == QNetworkReply::NoError;
            reply->deleteLater();
            if (contentSerial != m_contentRequestSerial) return;
            setBusy(false);
            if (ok && !payload.isEmpty()) {
                const QJsonObject root = QJsonDocument::fromJson(payload).object();
                const QJsonObject resp = root.value(QStringLiteral("response")).toObject();
                QJsonArray raw = resp.value(QStringLiteral("albumSonglist")).toObject()
                    .value(QStringLiteral("data")).toObject().value(QStringLiteral("songList")).toArray();
                if (raw.isEmpty())
                    raw = resp.value(QStringLiteral("data")).toObject().value(QStringLiteral("list")).toArray();
                const QString alCover = cover.isEmpty()
                    ? QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R800x800M000%1.jpg").arg(albumId)
                    : highResolutionCover(cover, QStringLiteral("qq"));
                QJsonArray parsed;
                for (const QJsonValue &entry : raw) {
                    QJsonObject item = entry.toObject();
                    if (item.contains(QStringLiteral("songInfo"))) item = item.value(QStringLiteral("songInfo")).toObject();
                    const QString mid = item.value(QStringLiteral("mid")).toString(item.value(QStringLiteral("songmid")).toString());
                    if (mid.isEmpty()) continue;
                    QStringList artists;
                    for (const QJsonValue &s : item.value(QStringLiteral("singer")).toArray())
                        artists << s.toObject().value(QStringLiteral("name")).toString();
                    if (artists.isEmpty()) artists << artist;
                    const QJsonObject pay = item.value(QStringLiteral("pay")).toObject();
                    const int payPlay = jsonInteger(pay.value(QStringLiteral("pay_play")), jsonInteger(pay.value(QStringLiteral("payplay")), -1));
                    const QString mediaMid = item.value(QStringLiteral("file")).toObject().value(QStringLiteral("media_mid")).toString(
                        item.value(QStringLiteral("strMediaMid")).toString());
                    parsed.append(QJsonObject{
                        {QStringLiteral("id"), QStringLiteral("qq-") + mid},
                        {QStringLiteral("platformId"), mid},
                        {QStringLiteral("songId"), jsonInt64(item.value(QStringLiteral("id"))) > 0 ? jsonInt64(item.value(QStringLiteral("id"))) : jsonInt64(item.value(QStringLiteral("songid")))},
                        {QStringLiteral("mediaMid"), mediaMid},
                        {QStringLiteral("name"), item.value(QStringLiteral("name")).toString(item.value(QStringLiteral("songname")).toString())},
                        {QStringLiteral("artist"), artists.join(QStringLiteral(", "))},
                        {QStringLiteral("album"), name},
                        {QStringLiteral("cover"), alCover},
                        {QStringLiteral("duration"), item.value(QStringLiteral("interval")).toInt(item.value(QStringLiteral("duration")).toInt())},
                        {QStringLiteral("source"), QStringLiteral("qq")},
                        {QStringLiteral("vip"), payPlay == 1},
                        {QStringLiteral("isLiked"), false}
                    });
                }
                if (!parsed.isEmpty()) {
                    m_playlistDetail.insert(QStringLiteral("count"), parsed.size());
                    emit playlistDetailChanged();
                    setSongs(parsed);
                    return;
                }
            }
            m_searchQuery = artist.isEmpty() ? name : (name + QLatin1Char(' ') + artist);
            requestQqSearch(m_searchQuery);
        });
        return;
    }

    m_searchQuery = artist.isEmpty() ? name : (name + QLatin1Char(' ') + artist);
    requestSearch(m_searchQuery);
}

void MusicBridge::open_search_playlist(int index)
{
    if (index < 0 || index >= m_searchPlaylistsJson.size()) return;
    requestPlaylistDetail(m_searchPlaylistsJson.at(index).toObject());
}

void MusicBridge::requestQqSearch(const QString &query)
{
    const quint64 contentSerial = m_contentRequestSerial;
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/getSearchByKey"));
    QUrlQuery params;
    params.addQueryItem("key", query);
    params.addQueryItem("limit", "30");
    params.addQueryItem("page", "1");
    url.setQuery(params);
    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, query, reply, contentSerial] {
        const QByteArray payload = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        reply->deleteLater();
        if (contentSerial != m_contentRequestSerial || m_platform != QStringLiteral("qq")
            || query != m_searchQuery) return;
        if (!ok || payload.isEmpty()) {
            requestQqPublicSearch(query);
            return;
        }
        handleQqSongs(payload);
    });
}

void MusicBridge::requestQqHome()
{
    const quint64 contentSerial = m_contentRequestSerial;
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort)
             + QStringLiteral("/getSongLists"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("limit"), QStringLiteral("20"));
    query.addQueryItem(QStringLiteral("page"), QStringLiteral("0"));
    query.addQueryItem(QStringLiteral("sortId"), QStringLiteral("5"));
    query.addQueryItem(QStringLiteral("categoryId"), QStringLiteral("10000000"));
    url.setQuery(query);

    auto *reply = m_network.get(QNetworkRequest(url));
    connect(reply, &QNetworkReply::finished, this, [this, reply, query, contentSerial] {
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        const auto error = reply->error();
        reply->deleteLater();
        if (contentSerial != m_contentRequestSerial || m_platform != QStringLiteral("qq")) return;
        const QJsonArray list = root.value(QStringLiteral("response")).toObject()
            .value(QStringLiteral("data")).toObject().value(QStringLiteral("list")).toArray();
        if (error != QNetworkReply::NoError || list.isEmpty()) {
            setBusy(false);
            setLastError(QStringLiteral("QQ 音乐推荐歌单加载失败"));
            show_toast(m_lastError);
            return;
        }
        QJsonArray playlists;
        for (int i = 0; i < qMin(6, list.size()); ++i) {
            const QJsonObject candidate = list.at(i).toObject();
            QString candidateId = candidate.value(QStringLiteral("dissid")).toVariant().toString();
            if (candidateId.isEmpty()) candidateId = candidate.value(QStringLiteral("id")).toVariant().toString();
            if (candidateId.isEmpty()) continue;
            playlists.append(QJsonObject{
                {QStringLiteral("id"), QStringLiteral("qq_pl_") + candidateId},
                {QStringLiteral("name"), candidate.value(QStringLiteral("dissname")).toString(candidate.value(QStringLiteral("name")).toString())},
                {QStringLiteral("description"), candidate.value(QStringLiteral("desc")).toString(candidate.value(QStringLiteral("introduction")).toString())},
                {QStringLiteral("cover"), highResolutionCover(candidate.value(QStringLiteral("imgurl")).toString(candidate.value(QStringLiteral("logo")).toString()), QStringLiteral("qq"))},
                {QStringLiteral("trackCount"), candidate.value(QStringLiteral("songnum")).toInt()},
                {QStringLiteral("source"), QStringLiteral("qq")}
            });
        }
        if (!playlists.isEmpty()) setHomePlaylists(playlists);
        // 首页推荐单曲已由 requestFastHomeSongs() 通过 /getNewSongs 直接拉取，
        // 不再拿推荐列表第一张（常为私密歌单）去回退搜索歌单标题导致全是同名翻唱。
        setBusy(false);
    });
}

void MusicBridge::requestQqPublicSearch(const QString &query)
{
    const quint64 contentSerial = m_contentRequestSerial;
    QUrl url(QStringLiteral("https://c.y.qq.com/soso/fcgi-bin/client_search_cp"));
    QUrlQuery params;
    params.addQueryItem("w", query);
    params.addQueryItem("p", "1");
    params.addQueryItem("n", "30");
    params.addQueryItem("format", "json");
    params.addQueryItem("ct", "24");
    params.addQueryItem("cv", "0");
    url.setQuery(params);

    QNetworkRequest request(url);
    request.setRawHeader("User-Agent", "Mozilla/5.0");
    request.setRawHeader("Referer", "https://y.qq.com/");
    request.setTransferTimeout(15000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, query, contentSerial] {
        setBusy(false);
        const QByteArray payload = reply->readAll();
        reply->deleteLater();
        if (contentSerial != m_contentRequestSerial || m_platform != QStringLiteral("qq")
            || query != m_searchQuery) return;
        if (!payload.isEmpty()) {
            const auto doc = QJsonDocument::fromJson(payload);
            if (doc.isObject()) {
                const QJsonObject data = doc.object().value("data").toObject();
                const QJsonArray songList = data.value("song").toObject().value("list").toArray();
                QJsonArray parsed;
                for (const QJsonValue &val : songList) {
                    const QJsonObject item = val.toObject();
                    const QString songmid = item.value("songmid").toString();
                    if (songmid.isEmpty()) continue;
                    const QString albummid = item.value("albummid").toString();
                    QStringList singers;
                    for (const auto &s : item.value("singer").toArray()) singers << s.toObject().value("name").toString();
                    QString cover;
                    if (!albummid.isEmpty() && albummid != QStringLiteral("00000000000000"))
                        cover = QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R800x800M000") + albummid + QStringLiteral(".jpg");
                    const QString mediaMid = item.value(QStringLiteral("strMediaMid")).toString(
                        item.value(QStringLiteral("file")).toObject().value(QStringLiteral("media_mid")).toString());
                    parsed.append(QJsonObject{
                        {"id", QStringLiteral("qq-") + songmid},
                        {"platformId", songmid},
                        {"songId", jsonInt64(item.value("songid")) > 0 ? jsonInt64(item.value("songid")) : jsonInt64(item.value("id"))},
                        {"mediaMid", mediaMid},
                        {"name", item.value("songname").toString()},
                        {"artist", singers.join(QStringLiteral(", "))},
                        {"album", item.value("albumname").toString()},
                        {"cover", highResolutionCover(cover, "qq")},
                        {"duration", item.value("interval").toInt()},
                        {"source", "qq"},
                        {"vip", jsonInteger(item.value("pay").toObject().value("payplay")) == 1},
                        {"isLiked", false}
                    });
                }
                if (!parsed.isEmpty()) {
                    setSongs(parsed);
                    return;
                }
            }
        }
        show_toast(QStringLiteral("QQ 音乐未返回可用歌曲"));
    });
}

void MusicBridge::handleQqSongs(const QByteArray &payload)
{
    setBusy(false);
    const QJsonObject root = QJsonDocument::fromJson(payload).object();
    const QJsonObject response = root.value("response").toObject();
    const QJsonObject data = response.value("data").toObject().isEmpty()
        ? root.value("data").toObject() : response.value("data").toObject();
    QJsonArray raw = data.value("song").toObject().value("list").toArray();
    if (raw.isEmpty()) raw = data.value("list").toArray();
    QJsonArray parsed;
    for (const QJsonValue &value : raw) {
        const QJsonObject item = value.toObject();
        const QString mid = item.value("songmid").toString(item.value("mid").toString());
        if (mid.isEmpty()) continue;
        QStringList artists;
        const QJsonArray singers = item.value("singer").toArray();
        for (const QJsonValue &singer : singers)
            artists << singer.toObject().value("name").toString();
        if (artists.isEmpty()) artists << item.value("singerName").toString();
        const QJsonObject album = item.value("album").toObject();
        QString albumMid = item.value("albummid").toString(album.value("mid").toString());
        QString cover = item.value("cover").toString(item.value("pic").toString());
        if (cover.isEmpty() && !albumMid.isEmpty())
            cover = QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R800x800M000") + albumMid + QStringLiteral(".jpg");
        const QJsonObject pay = item.value("pay").toObject();
        const int payPlay = jsonInteger(pay.value("payplay"),
                                        jsonInteger(pay.value("pay_play"), -1));
        const bool vip = payPlay >= 0 ? payPlay == 1
                                      : jsonPositive(item.value("isvip"))
                                            || jsonPositive(item.value("is_vip"))
                                            || jsonPositive(item.value("vip"))
                                            || jsonInteger(item.value("vip_type")) > 0;
        const QString mediaMid = item.value(QStringLiteral("strMediaMid")).toString(
            item.value(QStringLiteral("file")).toObject().value(QStringLiteral("media_mid")).toString());
        QJsonObject song{{"id", QStringLiteral("qq-") + mid}, {"platformId", mid},
            {"songId", jsonInt64(item.value("songid")) > 0 ? jsonInt64(item.value("songid")) : jsonInt64(item.value("id"))},
            {"mediaMid", mediaMid},
            {"name", item.value("songname").toString(item.value("name").toString())},
            {"artist", artists.join(QStringLiteral(", "))},
            {"album", item.value("albumname").toString(album.value("name").toString())},
            {"cover", highResolutionCover(cover, "qq")},
            {"duration", item.value("interval").toInt(item.value("duration").toInt())},
            {"source", "qq"}, {"vip", vip}, {"isLiked", false}};
        parsed.append(song);
    }
    if (parsed.isEmpty()) { show_toast(QStringLiteral("QQ 音乐未返回可用歌曲")); return; }
    // 在搜索页从 QQ 单曲结果补充提取去重歌手与专辑，确保“歌手/专辑”页签始终饱满
    if (m_viewMode == QStringLiteral("search")) {
        QSet<QString> seenA, seenAl;
        for (const QVariant &v : m_searchArtists) seenA.insert(v.toMap().value(QStringLiteral("id")).toString());
        for (const QVariant &v : m_searchAlbums) seenAl.insert(v.toMap().value(QStringLiteral("id")).toString());
        bool extrasUpdated = false;
        for (const QJsonValue &value : raw) {
            const QJsonObject item = value.toObject();
            for (const QJsonValue &sVal : item.value(QStringLiteral("singer")).toArray()) {
                const QJsonObject s = sVal.toObject();
                const QString smid = s.value(QStringLiteral("mid")).toString();
                const QString sname = s.value(QStringLiteral("name")).toString();
                if (!smid.isEmpty() && !sname.isEmpty() && !seenA.contains(smid) && m_searchArtists.size() < 18) {
                    seenA.insert(smid);
                    m_searchArtists.append(QVariantMap{
                        {QStringLiteral("id"), smid},
                        {QStringLiteral("name"), sname},
                        {QStringLiteral("cover"), QStringLiteral("https://y.gtimg.cn/music/photo_new/T001R300x300M000%1.jpg").arg(smid)},
                        {QStringLiteral("albumCount"), 0},
                        {QStringLiteral("songCount"), 0},
                        {QStringLiteral("source"), QStringLiteral("qq")}
                    });
                    extrasUpdated = true;
                }
            }
            const QJsonObject album = item.value(QStringLiteral("album")).toObject();
            const QString amid = item.value(QStringLiteral("albummid")).toString(album.value(QStringLiteral("mid")).toString());
            const QString aname = item.value(QStringLiteral("albumname")).toString(album.value(QStringLiteral("name")).toString());
            if (!amid.isEmpty() && !aname.isEmpty() && !seenAl.contains(amid) && m_searchAlbums.size() < 18) {
                seenAl.insert(amid);
                QStringList artists;
                for (const QJsonValue &sVal : item.value(QStringLiteral("singer")).toArray())
                    artists << sVal.toObject().value(QStringLiteral("name")).toString();
                m_searchAlbums.append(QVariantMap{
                    {QStringLiteral("id"), amid},
                    {QStringLiteral("name"), aname},
                    {QStringLiteral("artist"), artists.join(QStringLiteral(", "))},
                    {QStringLiteral("cover"), QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R500x500M000%1.jpg").arg(amid)},
                    {QStringLiteral("publishDate"), QString()},
                    {QStringLiteral("songCount"), 0},
                    {QStringLiteral("source"), QStringLiteral("qq")}
                });
                extrasUpdated = true;
            }
        }
        if (extrasUpdated) emit searchExtrasChanged();
    }
    setSongs(parsed);
}

void MusicBridge::handleSongs(const QByteArray &payload, bool home)
{
    setBusy(false);
    const auto doc = QJsonDocument::fromJson(payload); if (!doc.isObject()) return;
    const QJsonObject root = doc.object(); QJsonArray raw;
    if (home) raw = root.value("result").toArray(); else raw = root.value("result").toObject().value("songs").toArray();
    QJsonArray parsed;
    for (const QJsonValue &entry : raw) {
        const QJsonObject rawEntry = entry.toObject();
        const QJsonObject item = home ? rawEntry.value("song").toObject() : rawEntry;
        const QJsonObject album = item.value(home ? "album" : "al").toObject();
        const QJsonArray artists = item.value(home ? "artists" : "ar").toArray();
        QStringList names; for (const auto &artist : artists) names << artist.toObject().value("name").toString();
        const qint64 id = item.value("id").toInteger(); if (!id) continue;
        int fee = jsonInteger(item.value("privilege").toObject().value("fee"),
                              jsonInteger(item.value("fee")));
        const bool vip = fee == 1 || fee == 4;
        const QString cover = home ? rawEntry.value("picUrl").toString(album.value("picUrl").toString())
                                   : album.value("picUrl").toString();
        QJsonObject song = songObject(id, item.value("name").toString(), names.join(QStringLiteral(", ")),
                                      album.value("name").toString(), highResolutionCover(cover, "netease"),
                                      int((item.value("dt").toDouble(item.value("duration").toDouble())) / 1000));
        song.insert("vip", vip); parsed.append(song);
    }
    appendTrace(QByteArray("home:parsed=") + QByteArray::number(parsed.size()));
    if (!parsed.isEmpty()) setSongs(parsed);
}
void MusicBridge::handleNeteaseHomeSongs(const QByteArray &payload)
{
    setBusy(false);
    const QJsonObject root = QJsonDocument::fromJson(payload).object();
    QJsonArray raw = root.value("songs").toArray();
    QJsonArray privileges = root.value("privileges").toArray();
    QHash<QString, int> feeById;
    for (const QJsonValue &value : privileges) {
        const QJsonObject item = value.toObject();
        feeById.insert(QString::number(item.value("id").toInteger()),
                       item.value("fee").toInt());
    }
    QJsonArray parsed;
    for (const QJsonValue &value : raw) {
        const QJsonObject item = value.toObject();
        const qint64 numericId = item.value("id").toInteger();
        if (!numericId) continue;
        const QJsonObject album = item.value("al").toObject();
        QStringList artistNames;
        for (const QJsonValue &artist : item.value("ar").toArray())
            artistNames << artist.toObject().value("name").toString();
        const int fee = feeById.value(QString::number(numericId), item.value("fee").toInt());
        QJsonObject song = songObject(numericId, item.value("name").toString(),
            artistNames.join(QStringLiteral(", ")), album.value("name").toString(),
            highResolutionCover(album.value("picUrl").toString(), QStringLiteral("netease")),
            int(item.value("dt").toDouble() / 1000));
        song.insert(QStringLiteral("vip"), fee == 1 || fee == 4);
        parsed.append(song);
    }
    appendTrace(QByteArray("home:parsed=") + QByteArray::number(parsed.size()));
    if (!parsed.isEmpty()) {
        setSongs(parsed);
        cacheCurrentHomeSongs();
    }
    else { setLastError(QStringLiteral("网易云推荐加载失败")); show_toast(m_lastError); }
}
void MusicBridge::setSongs(QJsonArray songs)
{
    for (int i = 0; i < songs.size(); ++i) {
        QJsonObject song = songs.at(i).toObject();
        const QString source = song.value("source").toString("netease");
        song.insert("cover", highResolutionCover(song.value("cover").toString(), source));
        songs[i] = song;
    }
    applyFavoriteStates(songs);
    m_songs = std::move(songs); m_queue = m_songs; emit songsChanged(); emit queueChanged();
    if (!m_songs.isEmpty())
        appendTrace(QByteArray("songs:first-cover=")
                    + m_songs.first().toObject().value("cover").toString().toUtf8());
    setBusy(false);
    setLastError({});
    // Preload only the first visible rows. Eagerly downloading every cover in
    // a 200/1000-track playlist saturates the network queue and makes the
    // detail page feel stuck even after its song data has arrived.
    const int preloadCount = qMin(16, int(m_songs.size()));
    for (int index = 0; index < preloadCount; ++index)
        cacheCover(m_songs.at(index).toObject().value("cover").toString());
}

void MusicBridge::cacheCurrentHomeSongs()
{
    if (m_platform == QStringLiteral("netease") || m_platform == QStringLiteral("qq")) {
        m_homeSongsByPlatform.insert(m_platform, m_songs);
        saveLegacyStorage();
    }
}

bool MusicBridge::isFavorite(const QString &songId) const
{
    if (songId.isEmpty()) return false;
    if (m_favorites.contains(songId)) return true;
    for (auto favorite = m_favorites.constBegin(); favorite != m_favorites.constEnd(); ++favorite) {
        const QJsonObject stored = favorite.value().toObject();
        if (stored.value(QStringLiteral("id")).toVariant().toString() == songId)
            return true;
        const QString storedPlatformId = stored.value(QStringLiteral("platformId")).toVariant().toString();
        if (!storedPlatformId.isEmpty() && storedPlatformId == songId)
            return true;
    }
    return false;
}

bool MusicBridge::songIsFavorite(const QJsonObject &song) const
{
    if (song.value(QStringLiteral("isLiked")).toBool()) return true;
    const QString id = song.value(QStringLiteral("id")).toVariant().toString();
    if (!id.isEmpty() && isFavorite(id)) return true;

    const QString source = song.value(QStringLiteral("source")).toString();
    QString platformId = song.value(QStringLiteral("platformId")).toVariant().toString();
    if (platformId.isEmpty())
        platformId = song.value(QStringLiteral("platform_id")).toVariant().toString();
    if (!platformId.isEmpty() && isFavorite(platformId)) return true;
    if (!source.isEmpty() && !platformId.isEmpty()) {
        if (isFavorite(source + QLatin1Char('-') + platformId)
            || isFavorite(source + QLatin1Char('_') + platformId))
            return true;
    }

    for (auto favorite = m_favorites.constBegin(); favorite != m_favorites.constEnd(); ++favorite) {
        const QJsonObject stored = favorite.value().toObject();
        if (!id.isEmpty()
            && stored.value(QStringLiteral("id")).toVariant().toString() == id)
            return true;
        const QString storedSource = stored.value(QStringLiteral("source")).toString();
        QString storedPlatformId = stored.value(QStringLiteral("platformId")).toVariant().toString();
        if (storedPlatformId.isEmpty())
            storedPlatformId = stored.value(QStringLiteral("platform_id")).toVariant().toString();
        if (!source.isEmpty() && source == storedSource && !platformId.isEmpty()
            && platformId == storedPlatformId)
            return true;
    }
    return false;
}

void MusicBridge::applyFavoriteStates(QJsonArray &songs) const
{
    for (int index = 0; index < songs.size(); ++index) {
        QJsonObject song = songs.at(index).toObject();
        song.insert(QStringLiteral("isLiked"), songIsFavorite(song));
        songs[index] = song;
    }
}

void MusicBridge::mergeSongsIntoFavorites(const QJsonArray &songs)
{
    for (const QJsonValue &value : songs) {
        QJsonObject song = value.toObject();
        const QString id = song.value(QStringLiteral("id")).toVariant().toString();
        if (id.isEmpty()) continue;
        song.insert(QStringLiteral("isLiked"), true);
        m_favorites.insert(id, song);
    }
    applyFavoriteStates(m_songs);
    applyFavoriteStates(m_queue);
    if (songIsFavorite(m_current)) {
        m_current.insert(QStringLiteral("isLiked"), true);
        emit currentSongChanged();
    }
    saveLegacyStorage();
    emit favoritesChanged();
    emit songsChanged();
    emit queueChanged();
}

void MusicBridge::setHomePlaylists(QJsonArray playlists)
{
    for (int i = 0; i < playlists.size(); ++i) {
        QJsonObject playlist = playlists.at(i).toObject();
        const QString source = playlist.value(QStringLiteral("source")).toString(m_platform);
        playlist.insert(QStringLiteral("cover"), highResolutionCover(playlist.value(QStringLiteral("cover")).toString(), source));
        playlists[i] = playlist;
    }
    m_homePlaylists = std::move(playlists);
    if (!m_homePlaylists.isEmpty()) {
        const QString source = m_homePlaylists.first().toObject()
                                   .value(QStringLiteral("source")).toString(m_platform);
        if (!source.isEmpty()) {
            m_homePlaylistsByPlatform.insert(source, m_homePlaylists);
            saveLegacyStorage();
        }
    }
    m_homePlaylistsModel.setItems(m_homePlaylists);
    for (const QJsonValue &value : std::as_const(m_homePlaylists))
        cacheCover(value.toObject().value(QStringLiteral("cover")).toString());
}

void MusicBridge::play(int index) { setCurrentIndex(index); }
void MusicBridge::play_search_result(int index)
{
    if (index < 0 || index >= m_songs.size()) return;
    // The search view is backed by songsModel. Rebuild the queue from that
    // exact model immediately before playback so a late page/cover update or
    // a previously opened playlist cannot leave play(index) addressing a
    // different queue.
    m_queue = m_songs;
    emit queueChanged();
    setCurrentIndex(index);
}
void MusicBridge::play_local(int index)
{
    if (index < 0 || index >= m_localSongs.size()) return;
    m_songs = m_localSongs;
    m_queue = m_localSongs;
    emit songsChanged();
    emit queueChanged();
    setCurrentIndex(index);
}
void MusicBridge::play_queue_index(int index) { setCurrentIndex(index); }
void MusicBridge::setCurrentIndex(int index, bool autoplay, bool resetFailureCount)
{
    if (index < 0 || index >= m_queue.size()) return;
    if (resetFailureCount) m_consecutivePlaybackFailures = 0;
    m_handlingPlaybackFailure = false;
    // 立即终止上一首，避免用户点击后旧歌曲还继续播放、造成“切歌没响应”的感觉。
    m_player.stop();
    m_playRecoveryAttempted = false;
    m_playFallbackQualityStep = 0;
    m_crossPlatformAttempted = false;
    m_usingCrossPlatformSource = false;
    m_crossfadeTriggeredSerial = 0;
    m_lastListeningTickMs = 0;
    prepareAudioOutput();
    m_currentIndex = index; m_current = m_queue.at(index).toObject();
    const QString songKey = m_current.value(QStringLiteral("id")).toString();
    const int savedOffset = songKey.isEmpty() ? 0 : m_lyricOffsets.value(songKey).toInt(0);
    m_lyricOffset = std::clamp(savedOffset, -60000, 60000);
    emit lyricOffsetChanged(m_lyricOffset);
    if (songIsFavorite(m_current))
        m_current.insert(QStringLiteral("isLiked"), true);
    requestCoverPalette(m_current.value("cover").toString());
    // QML's image loader cannot attach the Referer header required by some
    // music CDNs. Fetch the selected cover once through the bridge and then
    // switch every view to the locally cached, lossless file URL.
    cacheCover(m_current.value("cover").toString());
    if (m_current.value("source").toString() == "local") {
        const QString localUrl = m_current.value("audioUrl").toString();
        const QString ext = QFileInfo(QUrl(localUrl).toLocalFile()).suffix().toUpper();
        if (ext == QStringLiteral("FLAC") || ext == QStringLiteral("WAV") || ext == QStringLiteral("ALAC"))
            m_currentAudioQuality = QStringLiteral("本地无损 (%1)").arg(ext);
        else
            m_currentAudioQuality = ext.isEmpty() ? QStringLiteral("本地音频") : QStringLiteral("本地音频 (%1)").arg(ext);
        emit currentAudioQualityChanged();
        m_player.setSource(QUrl(localUrl));
        requestLyrics(m_current);
        if (autoplay) m_player.play();
        emit currentSongChanged();
        return;
    }
    const QString nativeId = m_current.value("platformId").toString();
    if (nativeId.isEmpty()) {
        skipUnavailableTrack(QStringLiteral("该曲目暂时没有可用音源"));
        return;
    }
    m_currentAudioQuality = QStringLiteral("解析音质中...");
    emit currentAudioQualityChanged();
    requestPlayUrl(m_current, autoplay);
    requestLyrics(m_current);
    emit currentSongChanged();
}

void MusicBridge::cacheCover(const QString &coverUrl)
{
    if (!coverUrl.startsWith(QStringLiteral("http"))) return;

    const QString key = QString::fromLatin1(QCryptographicHash::hash(
        coverUrl.toUtf8(), QCryptographicHash::Sha256).toHex());
    const QString cacheRoot = QDir(QStandardPaths::writableLocation(
        QStandardPaths::CacheLocation)).filePath(QStringLiteral("BetaMusicPlayerQt/covers"));
    const QString cachedPath = QDir(cacheRoot).filePath(key + QStringLiteral(".jpg"));
    const QString cachedUrl = QUrl::fromLocalFile(cachedPath).toString();
    if (QFile::exists(cachedPath)) {
        replaceCoverWithCachedFile(coverUrl, cachedUrl);
        return;
    }
    if (m_pendingCoverDownloads.contains(coverUrl)) return;
    m_pendingCoverDownloads.insert(coverUrl);

    QNetworkRequest request{QUrl(coverUrl)};
    request.setRawHeader("User-Agent", "Mozilla/5.0");
    request.setRawHeader("Referer", coverReferer(coverUrl));
    auto *reply = m_network.get(request);
    limitImageDownload(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, coverUrl, cacheRoot, cachedPath, cachedUrl] {
        m_pendingCoverDownloads.remove(coverUrl);
        const QByteArray bytes = reply->readAll();
        reply->deleteLater();
        QImage probe;
        if (bytes.isEmpty() || !probe.loadFromData(bytes)) return;

        QDir().mkpath(cacheRoot);
        QSaveFile target(cachedPath);
        if (!target.open(QIODevice::WriteOnly) || target.write(bytes) != bytes.size() || !target.commit()) return;
        const bool isCurrentCover = m_current.value("cover").toString() == coverUrl;
        replaceCoverWithCachedFile(coverUrl, cachedUrl);
        if (isCurrentCover) {
            ++m_paletteRequestSerial;
            computeFluidPalette(probe);
        }
    });
}

void MusicBridge::cacheAvatar(const QString &avatarUrl, const QString &platform)
{
    if (!avatarUrl.startsWith(QStringLiteral("http")) || platform.isEmpty()) return;
    const QString key = QString::fromLatin1(QCryptographicHash::hash(
        avatarUrl.toUtf8(), QCryptographicHash::Sha256).toHex());
    const QString cacheRoot = QDir(QStandardPaths::writableLocation(
        QStandardPaths::CacheLocation)).filePath(QStringLiteral("BetaMusicPlayerQt/avatars"));
    const QString cachedPath = QDir(cacheRoot).filePath(key + QStringLiteral(".img"));
    const QString cachedUrl = QUrl::fromLocalFile(cachedPath).toString();
    if (QFile::exists(cachedPath)) {
        replaceAvatarWithCachedFile(platform, avatarUrl, cachedUrl);
        return;
    }
    const QString requestKey = platform + QLatin1Char('|') + avatarUrl;
    if (m_pendingAvatarDownloads.contains(requestKey)) return;
    m_pendingAvatarDownloads.insert(requestKey);
    QNetworkRequest request{QUrl(avatarUrl)};
    request.setRawHeader("User-Agent", "Mozilla/5.0");
    request.setRawHeader("Referer", platform == "qq"
        ? "https://y.qq.com/" : "https://music.163.com/");
    auto *reply = m_network.get(request);
    limitImageDownload(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, platform, avatarUrl, cacheRoot, cachedPath, cachedUrl, requestKey] {
        m_pendingAvatarDownloads.remove(requestKey);
        const QByteArray bytes = reply->readAll();
        reply->deleteLater();
        QImage probe;
        if (bytes.isEmpty() || !probe.loadFromData(bytes)) return;
        QDir().mkpath(cacheRoot);
        QSaveFile target(cachedPath);
        if (!target.open(QIODevice::WriteOnly) || target.write(bytes) != bytes.size() || !target.commit()) return;
        replaceAvatarWithCachedFile(platform, avatarUrl, cachedUrl);
    });
}

void MusicBridge::replaceCoverWithCachedFile(const QString &remoteUrl, const QString &localUrl)
{
    bool songsDirty = false;
    bool queueDirty = false;
    bool currentDirty = false;
    bool detailDirty = false;
    bool playlistsDirty = false;
    for (int i = 0; i < m_songs.size(); ++i) {
        QJsonObject song = m_songs.at(i).toObject();
        if (song.value("cover").toString() != remoteUrl) continue;
        song.insert("cover", localUrl);
        m_songs[i] = song;
        songsDirty = true;
    }
    for (int i = 0; i < m_queue.size(); ++i) {
        QJsonObject song = m_queue.at(i).toObject();
        if (song.value("cover").toString() != remoteUrl) continue;
        song.insert("cover", localUrl);
        m_queue[i] = song;
        queueDirty = true;
    }
    if (m_current.value("cover").toString() == remoteUrl) {
        m_current.insert("cover", localUrl);
        currentDirty = true;
    }
    if (m_playlistDetail.value("cover").toString() == remoteUrl) {
        m_playlistDetail.insert("cover", localUrl);
        detailDirty = true;
    }
    for (auto platform = m_userPlaylistsByPlatform.begin(); platform != m_userPlaylistsByPlatform.end(); ++platform) {
        QJsonArray lists = platform.value().toArray();
        bool listDirty = false;
        for (int i = 0; i < lists.size(); ++i) {
            QJsonObject playlist = lists.at(i).toObject();
            if (playlist.value("cover").toString() != remoteUrl) continue;
            playlist.insert("cover", localUrl);
            lists[i] = playlist;
            listDirty = true;
        }
        if (listDirty) {
            platform.value() = lists;
            if (platform.key() == m_platform) m_userPlaylists = lists;
            playlistsDirty = true;
        }
    }
    if (songsDirty) emit songsChanged();
    if (queueDirty) emit queueChanged();
    if (currentDirty) emit currentSongChanged();
    if (detailDirty) emit playlistDetailChanged();
    if (playlistsDirty) emit userPlaylistsChanged();
    if (songsDirty)
        appendTrace(QByteArray("cover:cached=") + localUrl.toUtf8());
}

void MusicBridge::replaceAvatarWithCachedFile(const QString &platform, const QString &remoteUrl, const QString &localUrl)
{
    QJsonObject account = m_accounts.value(platform).toObject();
    if (account.value("avatarUrl").toString() != remoteUrl) return;
    account.insert("avatarUrl", localUrl);
    m_accounts.insert(platform, account);
    emit accountChanged();
}

void MusicBridge::requestCoverPalette(const QString &coverUrl)
{
    const quint64 serial = ++m_paletteRequestSerial;
    if (coverUrl.isEmpty()) return;
    // 封面缓存成功后 m_current.cover 会替换为 file:// 本地路径，直接同步读文件。
    if (!coverUrl.startsWith(QStringLiteral("http"))) {
        const QString localPath = coverUrl.startsWith(QStringLiteral("file:"))
            ? QUrl(coverUrl).toLocalFile() : coverUrl;
        QImage localImg(localPath);
        if (!localImg.isNull()) {
            computeFluidPalette(localImg);
            return;
        }
    }
    // 如果 HTTP 封面已经在磁盘缓存里，直接 0 延时取色，不再等待网络下载。
    if (coverUrl.startsWith(QStringLiteral("http"))) {
        const QString key = QString::fromLatin1(QCryptographicHash::hash(
            coverUrl.toUtf8(), QCryptographicHash::Sha256).toHex());
        const QString cachedPath = QDir(QStandardPaths::writableLocation(
            QStandardPaths::CacheLocation)).filePath(
                QStringLiteral("BetaMusicPlayerQt/covers/") + key + QStringLiteral(".jpg"));
        if (QFile::exists(cachedPath)) {
            QImage cachedImg(cachedPath);
            if (!cachedImg.isNull()) {
                computeFluidPalette(cachedImg);
                return;
            }
        }
    }
    QNetworkRequest request{QUrl(coverUrl)};
    request.setRawHeader("User-Agent", "Mozilla/5.0");
    request.setRawHeader("Referer", coverReferer(coverUrl));
    auto *reply = m_network.get(request);
    limitImageDownload(reply);
    connect(reply, &QNetworkReply::finished, this, [this, reply, serial] {
        QImage image;
        image.loadFromData(reply->readAll());
        reply->deleteLater();
        if (serial != m_paletteRequestSerial) return;
        computeFluidPalette(image);
    });
}

void MusicBridge::computeFluidPalette(QImage image)
{
    if (image.isNull()) return;
    image = image.convertToFormat(QImage::Format_RGB32).scaled(
        64, 64, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);

    // 1. 量化直方图提取封面真实主色调（优先保留有饱和度的主题色，避免平均成灰蓝色）。
    struct ColorBin {
        quint64 rSum = 0;
        quint64 gSum = 0;
        quint64 bSum = 0;
        int count = 0;
        double score = 0.0;
        QColor avgColor;
    };
    constexpr int kSteps = 12;
    QVector<ColorBin> bins(kSteps * kSteps * kSteps);
    for (int y = 0; y < image.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            const QColor c(line[x]);
            const int r = c.red(), g = c.green(), b = c.blue();
            const int ri = std::min(kSteps - 1, r * kSteps / 256);
            const int gi = std::min(kSteps - 1, g * kSteps / 256);
            const int bi = std::min(kSteps - 1, b * kSteps / 256);
            auto &bin = bins[(ri * kSteps + gi) * kSteps + bi];
            bin.rSum += r;
            bin.gSum += g;
            bin.bSum += b;
            bin.count += 1;
        }
    }

    QVector<ColorBin> candidates;
    candidates.reserve(256);
    for (auto &bin : bins) {
        if (bin.count < 4) continue;
        const int r = int(bin.rSum / bin.count);
        const int g = int(bin.gSum / bin.count);
        const int b = int(bin.bSum / bin.count);
        bin.avgColor = QColor(r, g, b);
        float h = 0.0f, s = 0.0f, v = 0.0f;
        bin.avgColor.getHsvF(&h, &s, &v);
        // 压低纯黑/纯白噪点权重，突出专辑封面中真正辨识度高的色块
        double weight = 0.22 + std::pow(double(s), 1.35) * 2.2;
        if (v < 0.10f) weight *= 0.18;
        else if (v > 0.93f && s < 0.14f) weight *= 0.22;
        else weight *= (1.12 - std::abs(double(v) - 0.56) * 0.55);
        bin.score = std::pow(double(bin.count), 0.72) * weight;
        candidates.append(bin);
    }
    std::sort(candidates.begin(), candidates.end(), [](const ColorBin &a, const ColorBin &b) {
        return a.score > b.score;
    });

    auto rgbDistance = [](const QColor &a, const QColor &b) -> double {
        const double dr = a.red() - b.red();
        const double dg = a.green() - b.green();
        const double db = a.blue() - b.blue();
        return std::sqrt(dr * dr * 0.30 + dg * dg * 0.59 + db * db * 0.11);
    };

    auto tuneForFluid = [](const QColor &raw) -> QColor {
        float h = 0.0f, s = 0.0f, v = 0.0f;
        raw.getHsvF(&h, &s, &v);
        if (h < 0.0f) {
            // 纯灰白/黑白封面：保留柔和中性灰阶，不强行染蓝
            const float nv = std::clamp(v, 0.28f, 0.68f);
            return QColor::fromHsvF(0.0f, 0.04f, nv);
        }
        // 保留真实色相与色彩鲜明度，适度约束亮度让暗色流体层次分明
        const float ns = s < 0.12f ? s * 1.1f : std::clamp(s * 1.08f, 0.30f, 0.90f);
        const float nv = std::clamp(v, 0.38f, 0.84f);
        return QColor::fromHsvF(h, ns, nv);
    };

    QVector<QColor> picked;
    for (double minDist : {46.0, 26.0, 12.0}) {
        for (const auto &cand : candidates) {
            if (picked.size() >= 4) break;
            bool distinct = true;
            for (const QColor &existing : picked) {
                if (rgbDistance(existing, cand.avgColor) < minDist) {
                    distinct = false;
                    break;
                }
            }
            if (distinct) picked.append(cand.avgColor);
        }
        if (picked.size() >= 4) break;
    }

    // 单色/极简封面兜底：从已有主色衍生明暗和微调色相，保证 4 个流体团协调
    if (picked.isEmpty()) picked.append(QColor(0x44, 0x73, 0xb8));
    while (picked.size() < 4) {
        const QColor base = picked.at(picked.size() % picked.size());
        float h = 0.0f, s = 0.0f, v = 0.0f;
        base.getHsvF(&h, &s, &v);
        const int idx = picked.size();
        const float nh = h < 0.0f ? 0.0f : std::fmod(h + (idx == 1 ? 0.055f : idx == 2 ? 0.945f : 0.11f), 1.0f);
        const float nv = std::clamp(v * (idx == 1 ? 0.78f : idx == 2 ? 1.14f : 0.66f), 0.28f, 0.85f);
        picked.append(QColor::fromHsvF(nh, s, nv));
    }

    QJsonArray palette;
    for (int i = 0; i < 4; ++i)
        palette.append(tuneForFluid(picked.at(i)).name(QColor::HexRgb));

    if (palette.size() == 4) {
        m_fluidColors = palette;
        emit fluidColorsChanged();
    }
}

namespace {

QString formatQqQualityLabel(const QString &requestedQuality, const QString &mediaUrl)
{
    const QString lower = mediaUrl.toLower();
    if (lower.contains(QStringLiteral(".flac")) || lower.contains(QStringLiteral("/f000")))
        return QStringLiteral("FLAC 无损");
    if (lower.contains(QStringLiteral(".ape")) || lower.contains(QStringLiteral("/a000")))
        return QStringLiteral("APE 无损");
    if (lower.contains(QStringLiteral("/m800")))
        return QStringLiteral("极高 320 Kbps");
    if (lower.contains(QStringLiteral("/m500")))
        return QStringLiteral("标准 128 Kbps");
    if (lower.contains(QStringLiteral(".m4a")) || lower.contains(QStringLiteral("/c400")))
        return QStringLiteral("标准 M4A");
    if (requestedQuality == QStringLiteral("flac")) return QStringLiteral("FLAC 无损");
    if (requestedQuality == QStringLiteral("320")) return QStringLiteral("极高 320 Kbps");
    if (requestedQuality == QStringLiteral("128")) return QStringLiteral("标准 128 Kbps");
    return QStringLiteral("标准 M4A");
}

QString formatNeteaseQualityLabel(const QJsonObject &media, const QString &requestedLevel)
{
    const QString level = media.value(QStringLiteral("level")).toString(requestedLevel).toLower();
    const QString type = media.value(QStringLiteral("type")).toString().toUpper();
    const int brKbps = media.value(QStringLiteral("br")).toInt() / 1000;
    if (level == QStringLiteral("hires") || level == QStringLiteral("jymaster") || level == QStringLiteral("sky"))
        return brKbps > 0 ? QStringLiteral("Hi-Res 无损 · %1 Kbps").arg(brKbps) : QStringLiteral("Hi-Res 无损");
    if (level == QStringLiteral("lossless") || type == QStringLiteral("FLAC"))
        return brKbps > 0 ? QStringLiteral("FLAC 无损 · %1 Kbps").arg(brKbps) : QStringLiteral("FLAC 无损");
    if (level == QStringLiteral("exhigh") || brKbps >= 300)
        return QStringLiteral("极高 %1 Kbps").arg(brKbps > 0 ? brKbps : 320);
    if (level == QStringLiteral("higher") || brKbps >= 180)
        return QStringLiteral("较高 %1 Kbps").arg(brKbps > 0 ? brKbps : 192);
    return QStringLiteral("标准 %1 Kbps").arg(brKbps > 0 ? brKbps : 128);
}

} // namespace

void MusicBridge::requestPlayUrl(const QJsonObject &song, bool autoplay, qint64 resumePositionMs,
                                 int startQualityIndex)
{
    const quint64 serial = ++m_playRequestSerial;
    const QString cacheKey = playCacheKey(song);
    const qint64 cachedAt = m_playUrlCachedAt.value(cacheKey);
    if (startQualityIndex == 0 && !cacheKey.isEmpty() && !m_playUrlCache.value(cacheKey).isEmpty()
        && QDateTime::currentMSecsSinceEpoch() - cachedAt < 8 * 60 * 1000) {
        startResolvedPlayback(song, m_playUrlCache.value(cacheKey), autoplay, serial,
                              m_playQualityCache.value(cacheKey), resumePositionMs);
        return;
    }
    if (!ensureSidecarAlive()) {
        // 本地侧车仍在冷启动或异常恢复中：暂存播放请求，服务就绪后自动起播，绝不误判为无音源跳过整张歌单。
        m_hasPendingPlay = true;
        m_pendingPlaySong = song;
        m_pendingPlayAutoplay = autoplay;
        m_pendingPlayResumeMs = resumePositionMs;
        show_toast(QStringLiteral("正在启动本地音乐服务，就绪后自动播放…"));
        return;
    }
    m_hasPendingPlay = false;
    if (song.value("source").toString() == "qq") {
        requestQqPlayUrl(song, autoplay, serial, std::max(0, startQualityIndex), resumePositionMs);
        return;
    }
    const QString quality = m_settings.value("audioQuality").toString("high");
    QStringList levels;
    if (quality == QStringLiteral("lossless"))
        levels = {QStringLiteral("lossless"), QStringLiteral("exhigh"), QStringLiteral("higher"), QStringLiteral("standard")};
    else if (quality == QStringLiteral("standard"))
        levels = {QStringLiteral("standard")};
    else
        levels = {QStringLiteral("exhigh"), QStringLiteral("higher"), QStringLiteral("standard")};
    const int clampedStart = std::clamp(startQualityIndex, 0, std::max(0, int(levels.size()) - 1));
    requestPlayLevel(song, levels, clampedStart, autoplay, serial, resumePositionMs);
}

void MusicBridge::invalidatePlayUrlCache()
{
    ++m_playCacheGeneration;
    m_playUrlCache.clear();
    m_playQualityCache.clear();
    m_playUrlCachedAt.clear();
    m_pendingPlayPrefetch.clear();
}

QString MusicBridge::playCacheKey(const QJsonObject &song) const
{
    const QString source = song.value(QStringLiteral("source")).toString();
    const QString platformId = song.value(QStringLiteral("platformId")).toVariant().toString();
    if (source.isEmpty() || platformId.isEmpty()) return {};
    const QString quality = m_settings.value(QStringLiteral("audioQuality")).toString(QStringLiteral("high"));
    return source + QLatin1Char(':') + platformId + QLatin1Char(':') + quality;
}

void MusicBridge::startResolvedPlayback(const QJsonObject &song, const QString &mediaUrl,
                                        bool autoplay, quint64 serial,
                                        const QString &qualityLabel, qint64 resumePositionMs)
{
    if (serial != m_playRequestSerial || mediaUrl.isEmpty()) return;
    const QString key = playCacheKey(song);
    if (!key.isEmpty()) {
        m_playUrlCache.insert(key, mediaUrl);
        if (!qualityLabel.isEmpty()) m_playQualityCache.insert(key, qualityLabel);
        m_playUrlCachedAt.insert(key, QDateTime::currentMSecsSinceEpoch());
    }
    QString finalQualityLabel = qualityLabel;
    if (m_usingCrossPlatformSource && !finalQualityLabel.isEmpty()
        && !finalQualityLabel.contains(QStringLiteral("跨平台"))) {
        finalQualityLabel += QStringLiteral(" · 跨平台补全");
    }
    if (!finalQualityLabel.isEmpty() && m_currentAudioQuality != finalQualityLabel) {
        m_currentAudioQuality = finalQualityLabel;
        emit currentAudioQualityChanged();
    }
    appendTrace(QByteArray("player:resolved source=")
                + song.value(QStringLiteral("source")).toString().toUtf8()
                + " quality=" + qualityLabel.toUtf8()
                + " cached=" + (key.isEmpty() ? "0" : "1"));
    m_player.setSource(QUrl(mediaUrl));
    if (resumePositionMs > 0) m_player.setPosition(resumePositionMs);
    if (autoplay) m_player.play();
    QTimer::singleShot(200, this, &MusicBridge::prefetchNextPlayUrl);
}

void MusicBridge::skipUnavailableTrack(const QString &reason)
{
    if (m_handlingPlaybackFailure) return;
    m_handlingPlaybackFailure = true;
    ++m_playRequestSerial; // Ignore late replies belonging to the failed song.
    m_player.stop();

    ++m_consecutivePlaybackFailures;
    if (m_queue.size() <= 1 || m_consecutivePlaybackFailures >= m_queue.size()) {
        show_toast(QStringLiteral("%1；播放列表中没有其他可播放歌曲").arg(reason));
        return;
    }

    int nextIndex = m_currentIndex + 1;
    if (nextIndex >= m_queue.size()) {
        if (m_repeatMode == QStringLiteral("all")) nextIndex = 0;
        else {
            show_toast(QStringLiteral("%1；后面没有可播放歌曲").arg(reason));
            return;
        }
    }

    show_toast(QStringLiteral("%1，已自动跳到下一首").arg(reason));
    QTimer::singleShot(0, this, [this, nextIndex] {
        setCurrentIndex(nextIndex, true, false);
    });
}

void MusicBridge::prefetchNextPlayUrl()
{
    if (m_queue.isEmpty() || m_currentIndex < 0) return;
    int nextIndex = m_currentIndex + 1;
    if (nextIndex >= m_queue.size()) {
        if (m_repeatMode != QStringLiteral("all")) return;
        nextIndex = 0;
    }
    const QJsonObject song = m_queue.at(nextIndex).toObject();
    const QString source = song.value(QStringLiteral("source")).toString();
    const QString platformId = song.value(QStringLiteral("platformId")).toVariant().toString();
    const QString key = playCacheKey(song);
    if (key.isEmpty() || source == QStringLiteral("local")
        || m_pendingPlayPrefetch.contains(key)) return;
    const qint64 cachedAt = m_playUrlCachedAt.value(key);
    if (!m_playUrlCache.value(key).isEmpty()
        && QDateTime::currentMSecsSinceEpoch() - cachedAt < 8 * 60 * 1000) return;

    const QString settingQuality = m_settings.value(QStringLiteral("audioQuality")).toString(QStringLiteral("high"));
    QString requestedQuality;
    QUrl url;
    if (source == QStringLiteral("netease")) {
        requestedQuality = settingQuality == QStringLiteral("lossless") ? QStringLiteral("lossless")
                         : settingQuality == QStringLiteral("standard") ? QStringLiteral("standard")
                                                                        : QStringLiteral("exhigh");
        QUrlQuery query;
        query.addQueryItem(QStringLiteral("id"), platformId);
        query.addQueryItem(QStringLiteral("level"), requestedQuality);
        url = localApiUrl(QStringLiteral("/song/url/v1"), query);
    } else if (source == QStringLiteral("qq")) {
        if (settingQuality == QStringLiteral("standard") || m_qqCookie.isEmpty())
            requestedQuality = QStringLiteral("128");
        else if (settingQuality == QStringLiteral("lossless"))
            requestedQuality = QStringLiteral("flac");
        else
            requestedQuality = QStringLiteral("320");
        url = QUrl(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort)
                   + QStringLiteral("/getMusicPlay"));
        QUrlQuery query;
        query.addQueryItem(QStringLiteral("songmid"), platformId);
        query.addQueryItem(QStringLiteral("quality"), requestedQuality);
        const QString mediaMid = song.value(QStringLiteral("mediaMid")).toString();
        if (!mediaMid.isEmpty()) query.addQueryItem(QStringLiteral("mediaId"), mediaMid);
        url.setQuery(query);
    } else {
        return;
    }

    m_pendingPlayPrefetch.insert(key);
    QNetworkRequest request(url);
    request.setRawHeader("User-Agent", "Mozilla/5.0");
    request.setTransferTimeout(8000);
    const quint64 cacheGeneration = m_playCacheGeneration;
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, song, source, platformId, key, cacheGeneration, requestedQuality] {
        const QByteArray payload = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        reply->deleteLater();
        if (cacheGeneration != m_playCacheGeneration) return;
        m_pendingPlayPrefetch.remove(key);
        if (!ok || payload.isEmpty()) return;
        const QJsonObject root = QJsonDocument::fromJson(payload).object();
        QString mediaUrl;
        QString qualityLabel;
        if (source == QStringLiteral("netease")) {
            const QJsonArray data = root.value(QStringLiteral("data")).toArray();
            if (!data.isEmpty()) {
                const QJsonObject media = data.first().toObject();
                const bool vipActive = m_accounts.value(source).toObject()
                                           .value(QStringLiteral("vipActive")).toBool();
                if (vipActive && isShortTrialResponse(media, song)) {
                    appendTrace(QByteArray("player:prefetch-trial-rejected key=") + key.toUtf8());
                    return;
                }
                mediaUrl = media.value(QStringLiteral("url")).toString();
                if (!mediaUrl.isEmpty())
                    qualityLabel = formatNeteaseQualityLabel(media, requestedQuality);
            }
        } else if (source == QStringLiteral("qq")) {
            QJsonObject data = root.value(QStringLiteral("data")).toObject();
            if (data.isEmpty()) data = root.value(QStringLiteral("response")).toObject()
                                           .value(QStringLiteral("data")).toObject();
            mediaUrl = data.value(QStringLiteral("playUrl")).toObject()
                           .value(platformId).toObject().value(QStringLiteral("url")).toString();
            if (mediaUrl.isEmpty()) mediaUrl = data.value(QStringLiteral("url")).toString();
            if (!mediaUrl.isEmpty())
                qualityLabel = formatQqQualityLabel(requestedQuality, mediaUrl);
        }
        if (mediaUrl.isEmpty()) return;
        m_playUrlCache.insert(key, mediaUrl);
        if (!qualityLabel.isEmpty()) m_playQualityCache.insert(key, qualityLabel);
        m_playUrlCachedAt.insert(key, QDateTime::currentMSecsSinceEpoch());
        appendTrace(QByteArray("player:prefetched key=") + key.toUtf8() + " quality=" + qualityLabel.toUtf8());
    });
}

void MusicBridge::requestQqPlayUrl(const QJsonObject &song, bool autoplay, quint64 serial,
                                   int qualityIndex, qint64 resumePositionMs)
{
    const QString setting = m_settings.value(QStringLiteral("audioQuality")).toString(QStringLiteral("high"));
    QStringList qualities;
    if (setting == QStringLiteral("standard") || m_qqCookie.isEmpty())
        qualities = {QStringLiteral("128"), QStringLiteral("m4a")};
    else if (setting == QStringLiteral("lossless"))
        qualities = {QStringLiteral("flac"), QStringLiteral("320"), QStringLiteral("128"), QStringLiteral("m4a")};
    else
        qualities = {QStringLiteral("320"), QStringLiteral("128"), QStringLiteral("m4a")};
    if (qualityIndex >= qualities.size()) {
        const QString reason = song.value("vip").toBool()
            ? QStringLiteral("QQ 音乐提示：该曲需要当前账号的播放权益")
            : QStringLiteral("QQ 音乐未返回可播放音源");
        if (!m_crossPlatformAttempted
            && m_settings.value(QStringLiteral("crossPlatformFallback")).toBool(true)) {
            attemptCrossPlatformFallback(song, autoplay, serial, resumePositionMs, reason);
            return;
        }
        skipUnavailableTrack(reason);
        return;
    }
    const QString requestedQuality = qualities.at(qualityIndex);
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/getMusicPlay"));
    QUrlQuery params;
    params.addQueryItem("songmid", song.value("platformId").toString());
    params.addQueryItem("quality", requestedQuality);
    const QString mediaMid = song.value(QStringLiteral("mediaMid")).toString();
    if (!mediaMid.isEmpty()) params.addQueryItem(QStringLiteral("mediaId"), mediaMid);
    url.setQuery(params);
    QNetworkRequest request(url);
    request.setTransferTimeout(12000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, autoplay, song, serial, qualityIndex, requestedQuality, resumePositionMs] {
        const auto netErr = reply->error();
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        reply->deleteLater();
        if (serial != m_playRequestSerial) return;
        if (netErr == QNetworkReply::ConnectionRefusedError) {
            m_sidecarReady = false;
            m_hasPendingPlay = true;
            m_pendingPlaySong = song;
            m_pendingPlayAutoplay = autoplay;
            m_pendingPlayResumeMs = resumePositionMs;
            ensureSidecarAlive();
            show_toast(QStringLiteral("本地音乐服务正在重连，稍候自动开始播放…"));
            return;
        }
        QJsonObject data = root.value("data").toObject();
        if (data.isEmpty()) data = root.value("response").toObject().value("data").toObject();
        const QString mid = song.value(QStringLiteral("platformId")).toString();
        QString mediaUrl = data.value("playUrl").toObject().value(mid).toObject().value("url").toString();
        if (mediaUrl.isEmpty()) mediaUrl = data.value("url").toString();
        if (mediaUrl.isEmpty()) {
            requestQqPlayUrl(song, autoplay, serial, qualityIndex + 1, resumePositionMs);
            return;
        }
        startResolvedPlayback(song, mediaUrl, autoplay, serial,
                              formatQqQualityLabel(requestedQuality, mediaUrl), resumePositionMs);
    });
}

void MusicBridge::requestPlayLevel(const QJsonObject &song, const QStringList &levels,
                                   int levelIndex, bool autoplay, quint64 serial,
                                   qint64 resumePositionMs)
{
    if (serial != m_playRequestSerial) return;
    if (levelIndex >= levels.size()) {
        requestNeteaseFallbackSongUrl(song, autoplay, serial, resumePositionMs);
        return;
    }

    QUrlQuery query;
    query.addQueryItem("id", song.value("platformId").toString());
    query.addQueryItem("level", levels.at(levelIndex));
    QNetworkRequest request{localApiUrl(QStringLiteral("/song/url/v1"), query)};
    request.setRawHeader("User-Agent", "Mozilla/5.0");
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, song, levels, levelIndex, autoplay, serial, resumePositionMs] {
        const QByteArray payload = reply->readAll();
        const auto netErr = reply->error();
        const bool networkOk = netErr == QNetworkReply::NoError;
        reply->deleteLater();
        if (serial != m_playRequestSerial) return;
        if (netErr == QNetworkReply::ConnectionRefusedError) {
            m_sidecarReady = false;
            m_hasPendingPlay = true;
            m_pendingPlaySong = song;
            m_pendingPlayAutoplay = autoplay;
            m_pendingPlayResumeMs = resumePositionMs;
            ensureSidecarAlive();
            show_toast(QStringLiteral("本地音乐服务正在重连，稍候自动开始播放…"));
            return;
        }
        QString mediaUrl;
        QJsonObject media;
        if (networkOk) {
            const QJsonDocument document = QJsonDocument::fromJson(payload);
            const QJsonArray data = document.object().value("data").toArray();
            if (!data.isEmpty()) {
                media = data.first().toObject();
                mediaUrl = media.value(QStringLiteral("url")).toString();
            }
        }
        if (!mediaUrl.isEmpty()) {
            const QString source = song.value(QStringLiteral("source")).toString();
            const bool vipActive = m_accounts.value(source).toObject()
                                       .value(QStringLiteral("vipActive")).toBool();
            const bool isTrial = isShortTrialResponse(media, song);
            if (!isTrial) {
                startResolvedPlayback(song, mediaUrl, autoplay, serial,
                                      formatNeteaseQualityLabel(media, levels.at(levelIndex)),
                                      resumePositionMs);
                return;
            }
            if (!vipActive && !m_crossPlatformAttempted
                && m_settings.value(QStringLiteral("crossPlatformFallback")).toBool(true)) {
                // 非网易云会员遇到 30 秒试听时，优先尝试跨平台匹配 QQ 音乐完整音源
                attemptCrossPlatformFallback(song, autoplay, serial, resumePositionMs,
                                             QStringLiteral("该曲在网易云仅支持 30 秒试听"));
                return;
            }
            if (!vipActive) {
                startResolvedPlayback(song, mediaUrl, autoplay, serial,
                                      formatNeteaseQualityLabel(media, levels.at(levelIndex)),
                                      resumePositionMs);
                return;
            }
            appendTrace(QByteArray("player:trial-rejected level=")
                        + levels.at(levelIndex).toUtf8());
        }
        requestPlayLevel(song, levels, levelIndex + 1, autoplay, serial, resumePositionMs);
    });
}

void MusicBridge::requestNeteaseFallbackSongUrl(const QJsonObject &song, bool autoplay,
                                                quint64 serial, qint64 resumePositionMs)
{
    if (serial != m_playRequestSerial) return;
    const QString id = song.value(QStringLiteral("platformId")).toString();
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("id"), id);
    const QString quality = m_settings.value(QStringLiteral("audioQuality")).toString(QStringLiteral("high"));
    query.addQueryItem(QStringLiteral("br"),
                       quality == QStringLiteral("lossless") ? QStringLiteral("999000")
                       : quality == QStringLiteral("standard") ? QStringLiteral("128000")
                                                               : QStringLiteral("320000"));
    QNetworkRequest request{localApiUrl(QStringLiteral("/song/url"), query)};
    request.setRawHeader("User-Agent", "Mozilla/5.0");
    request.setTransferTimeout(12000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, song, id, autoplay, serial, resumePositionMs] {
        const QByteArray payload = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        reply->deleteLater();
        if (serial != m_playRequestSerial) return;
        if (ok && !payload.isEmpty()) {
            const QJsonArray data = QJsonDocument::fromJson(payload).object().value(QStringLiteral("data")).toArray();
            if (!data.isEmpty()) {
                const QJsonObject media = data.first().toObject();
                const QString mediaUrl = media.value(QStringLiteral("url")).toString();
                if (!mediaUrl.isEmpty()) {
                    startResolvedPlayback(song, mediaUrl, autoplay, serial,
                                          formatNeteaseQualityLabel(media, QStringLiteral("standard")),
                                          resumePositionMs);
                    return;
                }
            }
        }
        if (!song.value(QStringLiteral("vip")).toBool()) {
            startResolvedPlayback(song,
                QStringLiteral("https://music.163.com/song/media/outer/url?id=") + id + QStringLiteral(".mp3"),
                autoplay, serial, QStringLiteral("标准 128 Kbps"), resumePositionMs);
        } else if (!m_crossPlatformAttempted
                   && m_settings.value(QStringLiteral("crossPlatformFallback")).toBool(true)) {
            attemptCrossPlatformFallback(song, autoplay, serial, resumePositionMs,
                QStringLiteral("无法获取 VIP 音源，请确认网易云会员登录状态"));
        } else {
            skipUnavailableTrack(QStringLiteral("无法获取 VIP 音源，请确认网易云会员登录状态"));
        }
    });
}

QJsonArray MusicBridge::parseLrc(const QString &text)
{
    return LyricParser::parseLrc(text);
}

QJsonArray MusicBridge::parseYrc(const QString &text)
{
    return LyricParser::parseYrc(text);
}

QJsonArray MusicBridge::parseQrc(const QString &document)
{
    return LyricParser::parseQrc(document);
}

QString MusicBridge::filterQqLyricLines(const QString &text)
{
    return LyricParser::filterQqLyricLines(text);
}

void MusicBridge::requestLyrics(const QJsonObject &song)
{
    const quint64 serial = ++m_lyricRequestSerial;
    m_lyrics = {};
    emit lyricsChanged();

    if (song.value("source").toString() == "local") {
        const QUrl audioUrl(song.value("audioUrl").toString());
        QFileInfo audioFile(audioUrl.toLocalFile());
        QFile lrc(QDir(audioFile.absolutePath()).filePath(audioFile.completeBaseName() + QStringLiteral(".lrc")));
        m_lyrics = lrc.open(QIODevice::ReadOnly) ? parseLrc(QString::fromUtf8(lrc.readAll())) : QJsonArray{};
        if (serial == m_lyricRequestSerial) emit lyricsChanged();
        return;
    }
    if (song.value("source").toString() == "qq") {
        QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/getLyric"));
        QUrlQuery params;
        params.addQueryItem("songmid", song.value("platformId").toString());
        url.setQuery(params);
        auto *reply = m_network.get(QNetworkRequest(url));
        connect(reply, &QNetworkReply::finished, this, [this, reply, serial] {
            const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
            reply->deleteLater();
            if (serial != m_lyricRequestSerial) return;
            QJsonObject lyricData = root.value("response").toObject();
            if (lyricData.isEmpty()) lyricData = root.value("data").toObject();
            if (lyricData.value("lyric").isUndefined()) {
                const QJsonObject nestedData = root.value("response").toObject().value("data").toObject();
                if (!nestedData.isEmpty()) lyricData = nestedData;
            }

            QJsonArray parsed;
            const QJsonValue lyricValue = lyricData.value("lyric");
            if (lyricValue.isString()) {
                const QString lyricPayload = lyricValue.toString();
                parsed = parseQrc(lyricPayload);
                if (parsed.isEmpty())
                    parsed = parseLrc(filterQqLyricLines(lyricPayload));
            } else if (lyricValue.isObject()) {
                // Compatibility with older sidecar builds that may return a
                // pre-parsed { lines: [{ time, txt }] } lyric payload.
                const QJsonArray lines = lyricValue.toObject().value("lines").toArray();
                for (const QJsonValue &lineValue : lines) {
                    const QJsonObject line = lineValue.toObject();
                    const QString text = line.value("txt").toString(line.value("text").toString());
                    if (text.isEmpty()) continue;
                    parsed.append(QJsonObject{
                        {"time", line.value("time").toDouble() / 1000.0},
                        {"text", text}, {"translation", ""}, {"words", QJsonArray()}
                    });
                }
            }

            const QJsonArray translations = parseLrc(lyricData.value("trans").toString());
            for (int i = 0; i < parsed.size(); ++i) {
                QJsonObject line = parsed.at(i).toObject();
                const double at = line.value("time").toDouble();
                for (const QJsonValue &candidateValue : translations) {
                    const QJsonObject candidate = candidateValue.toObject();
                    if (std::abs(candidate.value("time").toDouble() - at) < 0.8) {
                        line.insert("translation", candidate.value("text").toString());
                        break;
                    }
                }
                parsed.replace(i, line);
            }
            m_lyrics = parsed;
            emit lyricsChanged();
        });
        return;
    }
    QUrlQuery query;
    query.addQueryItem("id", song.value("platformId").toString());
    QNetworkRequest request{localApiUrl(QStringLiteral("/lyric/new"), query)};
    request.setRawHeader("User-Agent", "Mozilla/5.0");
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, serial] {
        const auto document = QJsonDocument::fromJson(reply->readAll());
        reply->deleteLater();
        if (serial != m_lyricRequestSerial) return;
        if (!document.isObject()) return;
        const QJsonObject root = document.object();
        const QString yrc = root.value("yrc").toObject().value("lyric").toString();
        const QString lrc = root.value("lrc").toObject().value("lyric").toString();
        const QJsonArray yrcLines = parseYrc(yrc);
        const QJsonArray lrcLines = parseLrc(lrc);
        QJsonArray parsed = LyricParser::preferCompleteLyrics(yrcLines, lrcLines);

        const QJsonArray translations = parseLrc(root.value("tlyric").toObject().value("lyric").toString());
        for (int i = 0; i < parsed.size(); ++i) {
            QJsonObject line = parsed.at(i).toObject();
            const double lineTime = line.value("time").toDouble();
            double closest = 1.5;
            QString translation;
            for (const auto &candidateValue : translations) {
                const QJsonObject candidate = candidateValue.toObject();
                const double delta = std::abs(candidate.value("time").toDouble() - lineTime);
                if (delta < closest) { closest = delta; translation = candidate.value("text").toString(); }
            }
            if (!translation.isEmpty()) line.insert("translation", translation);
            parsed.replace(i, line);
        }
        m_lyrics = parsed;
        emit lyricsChanged();
    });
}

void MusicBridge::toggle_play() { if (isPlaying()) m_player.pause(); else if (!m_current.isEmpty()) m_player.play(); else if (!m_queue.isEmpty()) setCurrentIndex(0); }
void MusicBridge::seek(int milliseconds) { m_player.setPosition(std::max(0, milliseconds)); }
void MusicBridge::next()
{
    if (m_queue.isEmpty()) return;
    int index = 0;
    if (m_currentIndex < 0) {
        index = 0;
    } else if (m_shuffle) {
        if (m_queue.size() <= 1) {
            index = 0;
        } else {
            index = QRandomGenerator::global()->bounded(m_queue.size() - 1);
            if (index >= m_currentIndex) ++index;
        }
    } else if (m_currentIndex + 1 >= m_queue.size()) {
        index = (m_repeatMode == QStringLiteral("all") ? 0 : m_currentIndex);
    } else {
        index = m_currentIndex + 1;
    }
    setCurrentIndex(index);
}
void MusicBridge::prev() { if (m_queue.isEmpty()) return; int index = m_currentIndex <= 0 ? m_queue.size() - 1 : m_currentIndex - 1; setCurrentIndex(index); }
void MusicBridge::remove_queue_index(int index)
{
    if (index < 0 || index >= m_queue.size()) return;
    m_queue.removeAt(index);
    // 删除后按当前歌曲 id 重新定位索引，避免索引错位
    // 以 songId 过滤后重新 findIndex，这里复刻同一语义，避免删除当前播放
    // 项之前的条目时 m_currentIndex 漂移导致下一首/上一首错位。
    const QString currentId = m_current.value("id").toString();
    int newIndex = -1;
    for (int i = 0; i < m_queue.size(); ++i) {
        if (m_queue.at(i).toObject().value("id").toString() == currentId) {
            newIndex = i;
            break;
        }
    }
    m_currentIndex = newIndex < 0 ? (m_queue.isEmpty() ? -1 : 0) : newIndex;
    emit queueChanged();
}
void MusicBridge::clear_queue() { m_queue = {}; m_current = {}; m_currentIndex = -1; m_player.stop(); emit queueChanged(); emit currentSongChanged(); }
void MusicBridge::toggle_repeat()
{
    if (m_repeatMode == QStringLiteral("off")) m_repeatMode = QStringLiteral("all");
    else if (m_repeatMode == QStringLiteral("all")) m_repeatMode = QStringLiteral("one");
    else m_repeatMode = QStringLiteral("off");
    if (m_repeatMode != QStringLiteral("off") && m_shuffle) {
        m_shuffle = false;
        emit shuffleChanged(m_shuffle);
    }
    saveLegacyStorage();
    emit repeatModeChanged(m_repeatMode);
}
void MusicBridge::toggle_shuffle()
{
    m_shuffle = !m_shuffle;
    if (m_shuffle && m_repeatMode != QStringLiteral("off")) {
        m_repeatMode = QStringLiteral("off");
        emit repeatModeChanged(m_repeatMode);
    }
    saveLegacyStorage();
    emit shuffleChanged(m_shuffle);
}
void MusicBridge::cycle_play_mode()
{
    // 统一四态互斥循环：顺序播放 -> 列表循环 -> 单曲循环 -> 随机播放 -> 顺序播放
    QString label;
    if (m_shuffle) {
        m_shuffle = false;
        m_repeatMode = QStringLiteral("off");
        label = QStringLiteral("顺序播放");
    } else if (m_repeatMode == QStringLiteral("off")) {
        m_repeatMode = QStringLiteral("all");
        label = QStringLiteral("列表循环");
    } else if (m_repeatMode == QStringLiteral("all")) {
        m_repeatMode = QStringLiteral("one");
        label = QStringLiteral("单曲循环");
    } else {
        m_repeatMode = QStringLiteral("off");
        m_shuffle = true;
        label = QStringLiteral("随机播放");
    }
    saveLegacyStorage();
    emit repeatModeChanged(m_repeatMode);
    emit shuffleChanged(m_shuffle);
    show_toast(QStringLiteral("播放模式：%1").arg(label));
}
void MusicBridge::set_volume(int value)
{
    m_volume = std::clamp(value, 0, 100);
    if (m_volume > 0) m_volumeBeforeMute = m_volume;
    if (m_muted && m_volume > 0) {
        m_muted = false;
        m_player.setMuted(false);
        emit mutedChanged(false);
    }
    m_player.setVolume(float(m_volume) / 100.0f);
    saveLegacyStorage();
    emit volumeChanged(m_volume);
}
void MusicBridge::toggle_mute()
{
    if (!m_muted && m_volume > 0) m_volumeBeforeMute = m_volume;
    m_muted = !m_muted;
    m_player.setMuted(m_muted);
    saveLegacyStorage();
    emit mutedChanged(m_muted);
}
void MusicBridge::set_setting(const QString &key, bool value) { m_settings.insert(key, value); saveSettings(); emit settingsChanged(); }
void MusicBridge::set_setting_value(const QString &key, const QVariant &value)
{
    m_settings.insert(key, QJsonValue::fromVariant(value));
    saveSettings();
    emit settingsChanged();
}
void MusicBridge::set_audio_quality(const QString &quality)
{
    const QString normalized = (quality == QStringLiteral("standard")
                                || quality == QStringLiteral("high")
                                || quality == QStringLiteral("lossless"))
        ? quality : QStringLiteral("high");
    if (m_settings.value(QStringLiteral("audioQuality")).toString() == normalized) return;
    m_settings.insert(QStringLiteral("audioQuality"), normalized);
    invalidatePlayUrlCache();
    saveSettings();
    emit settingsChanged();

    const QString label = normalized == QStringLiteral("lossless") ? QStringLiteral("无损音质 (FLAC)")
                        : normalized == QStringLiteral("standard") ? QStringLiteral("标准音质 (128 Kbps)")
                                                                   : QStringLiteral("极高音质 (320 Kbps)");
    if (m_currentIndex >= 0 && m_currentIndex < m_queue.size()
        && m_current.value(QStringLiteral("source")).toString() != QStringLiteral("local")
        && !m_current.value(QStringLiteral("platformId")).toString().isEmpty()) {
        const bool wasPlaying = isPlaying();
        const qint64 resumePosMs = m_player.position();
        m_currentAudioQuality = QStringLiteral("正在切换音质...");
        emit currentAudioQualityChanged();
        requestPlayUrl(m_current, wasPlaying, resumePosMs);
        show_toast(QStringLiteral("已切换为 %1，正在无缝重载当前曲目").arg(label));
    } else {
        show_toast(QStringLiteral("已切换为 %1").arg(label));
    }
}

QString MusicBridge::audioEffectMode() const
{
    return m_player.effectMode();
}

int MusicBridge::channelBalance() const
{
    return int(std::lround(m_player.channelBalance() * 100.0f));
}

void MusicBridge::set_audio_effect_mode(const QString &mode)
{
    const QString prev = m_player.effectMode();
    m_player.setEffectMode(mode);
    const QString normalized = m_player.effectMode();
    if (normalized == prev && m_settings.value(QStringLiteral("audioEffectMode")).toString() == normalized)
        return;
    m_settings.insert(QStringLiteral("audioEffectMode"), normalized);
    saveSettings();
    emit settingsChanged();
    emit audioEffectChanged();
}

void MusicBridge::cycle_audio_effect_mode()
{
    static const QStringList kModes = {
        QStringLiteral("stereo"),
        QStringLiteral("wide"),
        QStringLiteral("surround"),
        QStringLiteral("surround8d")
    };
    const int idx = kModes.indexOf(m_player.effectMode());
    const QString nextMode = kModes.at((idx + 1) % kModes.size());
    set_audio_effect_mode(nextMode);
    QString label = QStringLiteral("原声双声道");
    if (nextMode == QStringLiteral("wide")) label = QStringLiteral("宽广双声道");
    else if (nextMode == QStringLiteral("surround")) label = QStringLiteral("3D 环绕音");
    else if (nextMode == QStringLiteral("surround8d")) label = QStringLiteral("8D 动态环绕");
    show_toast(QStringLiteral("音效模式已切换为：") + label);
}

void MusicBridge::set_channel_balance(int balance)
{
    const int clamped = std::clamp(balance, -100, 100);
    if (channelBalance() == clamped && m_settings.value(QStringLiteral("channelBalance")).toInt(0) == clamped)
        return;
    m_player.setChannelBalance(float(clamped) / 100.0f);
    m_settings.insert(QStringLiteral("channelBalance"), clamped);
    saveSettings();
    emit settingsChanged();
    emit audioEffectChanged();
}
void MusicBridge::set_lyric_offset(int milliseconds)
{
    const int clamped = std::clamp(milliseconds, -60000, 60000);
    if (m_lyricOffset == clamped) return;
    m_lyricOffset = clamped;
    const QString songKey = m_current.value(QStringLiteral("id")).toString();
    if (!songKey.isEmpty()) {
        if (clamped == 0) m_lyricOffsets.remove(songKey);
        else m_lyricOffsets.insert(songKey, clamped);
        saveLegacyStorage();
    }
    emit lyricOffsetChanged(m_lyricOffset);
    // 立即重算 activeIndex，让全屏/桌面歌词行随偏移即时跳动。
    emit positionChanged(positionMs());
}

void MusicBridge::nudge_lyric_offset(int deltaMs)
{
    set_lyric_offset(m_lyricOffset + deltaMs);
}

void MusicBridge::sync_lyric_line_to_now(int lineIndex)
{
    if (lineIndex < 0 || lineIndex >= m_lyrics.size()) return;
    const double lineTimeSec = m_lyrics.at(lineIndex).toObject().value(QStringLiteral("time")).toDouble(-1.0);
    if (lineTimeSec < 0.0) return;
    constexpr int kDefaultLyricCompensationMs = 250;
    const int targetOffset = int(std::lround(lineTimeSec * 1000.0)) - (positionMs() + kDefaultLyricCompensationMs);
    set_lyric_offset(targetOffset);
    const QString sign = m_lyricOffset > 0 ? QStringLiteral("+") : QString();
    const QString text = std::abs(m_lyricOffset) >= 1000
        ? QStringLiteral("%1%2s").arg(sign).arg(double(m_lyricOffset) / 1000.0, 0, 'f', 1)
        : QStringLiteral("%1%2ms").arg(sign).arg(m_lyricOffset);
    show_toast(QStringLiteral("已将该句对齐当前进度（偏移 %1，已为本曲记住）").arg(text));
}
void MusicBridge::saveSettings() { saveLegacyStorage(); }
void MusicBridge::setBusy(bool busy)
{
    if (m_busy == busy) return;
    m_busy = busy;
    emit busyChanged();
}

void MusicBridge::setLastError(const QString &message)
{
    if (m_lastError == message) return;
    m_lastError = message;
    emit lastErrorChanged();
}

int MusicBridge::compareVersions(const QString &left, const QString &right)
{
    const auto parts = [](QString value) {
        value.remove(QRegularExpression(QStringLiteral("^[vV]")));
        QList<int> result;
        for (const QString &part : value.split(QLatin1Char('.')))
            result << QRegularExpression(QStringLiteral("^(\\d+)")).match(part).captured(1).toInt();
        return result;
    };
    const QList<int> a = parts(left);
    const QList<int> b = parts(right);
    const int count = std::max(a.size(), b.size());
    for (int i = 0; i < count; ++i) {
        const int av = i < a.size() ? a.at(i) : 0;
        const int bv = i < b.size() ? b.at(i) : 0;
        if (av != bv) return av > bv ? 1 : -1;
    }
    return 0;
}

void MusicBridge::check_for_updates()
{
    checkForUpdates(false);
}

void MusicBridge::checkForUpdates(bool silent)
{
    setBusy(true);
    setLastError({});
    QNetworkRequest request{QUrl(QStringLiteral("https://api.github.com/repos/RubenCampoa/Beta-music-player/releases/latest"))};
    request.setRawHeader("User-Agent", "BetaMusicPlayerQt/" BETA_APP_VERSION);
    request.setRawHeader("Accept", "application/vnd.github+json");
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, silent] {
        setBusy(false);
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray payload = reply->readAll();
        const auto error = reply->error();
        reply->deleteLater();
        // 自动检查（启动时）静默失败，只有手动点击“检查更新”才提示错误，
        // 避免 GitHub API 限流时每次启动都弹出打扰性提示。
        const auto fail = [this, silent](const QString &message) {
            setLastError(message);
            if (!silent)
                show_toast(message);
        };
        if (status == 403 || status == 429) {
            fail(QStringLiteral("GitHub API 请求受限，请稍后重试"));
            return;
        }
        if (error != QNetworkReply::NoError) {
            fail(QStringLiteral("无法连接更新服务器"));
            return;
        }
        const QJsonObject release = QJsonDocument::fromJson(payload).object();
        const QString tag = release.value(QStringLiteral("tag_name")).toString();
        if (tag.isEmpty()) {
            fail(QStringLiteral("更新服务器没有可用版本信息"));
            return;
        }
        if (compareVersions(tag, QStringLiteral(BETA_APP_VERSION)) > 0) {
            show_toast(QStringLiteral("发现新版本 %1，正在打开发布页面").arg(tag));
            QDesktopServices::openUrl(QUrl(QStringLiteral(
                "https://github.com/RubenCampoa/Beta-music-player/releases/latest")));
        } else if (!silent) {
            show_toast(QStringLiteral("当前已经是最新版本 (v%1)").arg(QStringLiteral(BETA_APP_VERSION)));
        }
    });
}

void MusicBridge::clear_cache()
{
    const QString cacheRoot = QDir(QStandardPaths::writableLocation(QStandardPaths::CacheLocation))
                                  .filePath(QStringLiteral("BetaMusicPlayerQt"));
    QDir target(cacheRoot);
    const bool removed = !target.exists() || target.removeRecursively();
    if (removed) {
        m_pendingCoverDownloads.clear();
        m_pendingAvatarDownloads.clear();
        m_playlistCache.clear();
        show_toast(QStringLiteral("缓存已清理，账号、收藏和本地资料库均已保留"));
    } else {
        setLastError(QStringLiteral("部分缓存正在使用，请重启应用后重试"));
        show_toast(m_lastError);
    }
}

void MusicBridge::apply_performance_preset()
{
    m_settings.insert(QStringLiteral("fluidBackground"), true);
    m_settings.insert(QStringLiteral("smoothAnimations"), true);
    m_settings.insert(QStringLiteral("lyricAnimation"), false);
    m_settings.insert(QStringLiteral("lyricGlow"), false);
    m_settings.insert(QStringLiteral("lyricBlur"), false);
    m_settings.insert(QStringLiteral("artworkAnimation"), false);
    m_settings.insert(QStringLiteral("enableKaraoke"), false);
    saveSettings();
    emit settingsChanged();
    show_toast(QStringLiteral("已应用性能优化预设"));
}
void MusicBridge::toggle_queue_drawer() { m_queueDrawerOpen = !m_queueDrawerOpen; emit queueDrawerChanged(m_queueDrawerOpen); }
void MusicBridge::toggle_login_modal()
{
    m_loginModalOpen = !m_loginModalOpen;
    emit loginModalChanged(m_loginModalOpen);
    if (m_loginModalOpen) begin_login(m_platform == "local" ? QStringLiteral("netease") : m_platform);
    else m_loginTimer.stop();
}

void MusicBridge::begin_login(const QString &platform)
{
    m_loginTimer.stop();
    m_loginPlatform = platform;
    m_loginQrImage.clear();
    if (platform == "qq") {
        m_loginStatus = QStringLiteral("正在生成 QQ 音乐扫码登录二维码");
        emit loginStateChanged();
        requestQqLoginQr();
        return;
    }
    if (platform != "netease") {
        m_loginStatus = QStringLiteral("登录接口仍在迁移");
        emit loginStateChanged();
        return;
    }
    m_loginStatus = QStringLiteral("正在生成二维码…");
    emit loginStateChanged();
    requestLoginQrKey();
}

void MusicBridge::requestLoginQrKey()
{
    QNetworkRequest request{localApiUrl(QStringLiteral("/login/qr/key"))};
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        reply->deleteLater();
        m_loginQrKey = doc.object().value("data").toObject().value("unikey").toString();
        if (m_loginQrKey.isEmpty()) {
            m_loginStatus = QStringLiteral("二维码生成失败，请检查本地 API 服务");
            emit loginStateChanged();
            return;
        }
        requestLoginQrImage(m_loginQrKey);
    });
}

void MusicBridge::requestLoginQrImage(const QString &key)
{
    QUrlQuery query; query.addQueryItem("key", key); query.addQueryItem("qrimg", "true");
    QNetworkRequest request{localApiUrl(QStringLiteral("/login/qr/create"), query)};
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll());
        reply->deleteLater();
        m_loginQrImage = doc.object().value("data").toObject().value("qrimg").toString();
        if (m_loginQrImage.isEmpty()) {
            m_loginStatus = QStringLiteral("二维码图片生成失败，请点击刷新");
        } else {
            m_loginStatus = QStringLiteral("请使用网易云音乐 App 扫码登录");
            m_loginTimer.start();
        }
        emit loginStateChanged();
    });
}

void MusicBridge::pollLoginQr()
{
    if (m_loginQrKey.isEmpty()) return;
    if (m_loginPlatform == "qq") {
        const QJsonObject state = QJsonDocument::fromJson(m_loginQrKey.toUtf8()).object();
        const QString qrsig = state.value("qrsig").toString();
        const QString token = state.value("ptqrtoken").toString();
        if (qrsig.isEmpty()) return;
        QNetworkRequest request{QUrl(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/user/checkQQLoginQr"))};
        request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
        const QByteArray body = QJsonDocument(QJsonObject{{"qrsig", qrsig}, {"ptqrtoken", token}}).toJson(QJsonDocument::Compact);
        auto *reply = m_network.post(request, body);
        connect(reply, &QNetworkReply::finished, this, [this, reply] {
            const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
            reply->deleteLater();
            if (!root.value("isOk").toBool()) {
                const QString message = root.value("message").toString();
                if (!message.isEmpty()) { m_loginStatus = message; emit loginStateChanged(); }
                return;
            }
            const QString cookie = root.value("session").toObject().value("cookie").toString(root.value("cookie").toString());
            if (cookie.isEmpty()) { m_loginStatus = QStringLiteral("QQ 登录成功但未收到会话 Cookie"); emit loginStateChanged(); return; }
            m_loginTimer.stop();
            m_qqCookie = cookie;
            refreshSidecarCookies();
            invalidatePlayUrlCache();
            requestQqAccount();
        });
        return;
    }
    if (m_loginPlatform != "netease") return;
    QUrlQuery query; query.addQueryItem("key", m_loginQrKey);
    QNetworkRequest request{localApiUrl(QStringLiteral("/login/qr/check"), query)};
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        reply->deleteLater();
        const int code = root.value("code").toInt();
        if (code == 803) {
            m_loginTimer.stop();
            completeNeteaseLogin(root.value("cookie").toString());
        } else if (code == 800) {
            m_loginTimer.stop();
            m_loginStatus = QStringLiteral("二维码已失效，请点击刷新");
            emit loginStateChanged();
        } else if (code == 802) {
            m_loginStatus = QStringLiteral("扫码成功，请在手机上确认"); emit loginStateChanged();
        }
    });
}

void MusicBridge::requestQqLoginQr()
{
    auto *reply = m_network.get(QNetworkRequest(QUrl(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/user/getQQLoginQr"))));
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        reply->deleteLater();
        const QJsonObject data = root.value("response").toObject().isEmpty()
            ? root : root.value("response").toObject();
        const QString image = data.value("img").toString();
        const QString qrsig = data.value("qrsig").toString();
        const QString token = data.value("ptqrtoken").toString();
        if (image.isEmpty() || qrsig.isEmpty()) {
            m_loginStatus = QStringLiteral("QQ 登录二维码生成失败，请确认本地 QQ API 服务已启动");
            emit loginStateChanged();
            return;
        }
        m_loginQrImage = image;
        m_loginQrKey = QString::fromUtf8(QJsonDocument(QJsonObject{{"qrsig", qrsig}, {"ptqrtoken", token}}).toJson(QJsonDocument::Compact));
        m_loginStatus = QStringLiteral("请使用 QQ 音乐或 QQ 扫描二维码确认登录");
        m_loginTimer.start();
        emit loginStateChanged();
    });
}

void MusicBridge::refreshAllAccountsOnLaunch()
{
    m_lastAccountRefreshMs = QDateTime::currentMSecsSinceEpoch();
    // 每次打开客户端自动静默刷新网易云与 QQ 音乐账号资料（昵称、头像、会员状态、歌单与云端喜欢列表）。
    if (!m_cookie.isEmpty()) {
        requestNeteaseAccount(true);
    }
    if (!m_qqCookie.isEmpty()) {
        requestQqAccount(true);
    }
}

void MusicBridge::requestQqAccount(bool silent)
{
    const QRegularExpression uinPattern(QStringLiteral("(?:^|;\\s*)(?:uin|p_uin)=o?(\\d+)"));
    const auto match = uinPattern.match(m_qqCookie);
    const QString uin = match.captured(1);
    if (uin.isEmpty()) {
        if (!silent) {
            m_loginStatus = QStringLiteral("QQ 登录会话中没有有效 UIN");
            emit loginStateChanged();
        }
        return;
    }
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/user/getUserDetail"));
    QUrlQuery query;
    query.addQueryItem("uin", uin);
    url.setQuery(query);
    QNetworkRequest request(url);
    request.setTransferTimeout(12000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, uin, silent] {
        const bool ok = reply->error() == QNetworkReply::NoError;
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        reply->deleteLater();
        QJsonObject prevAccount = m_accounts.value(QStringLiteral("qq")).toObject();
        QJsonObject data = root.value("response").toObject().value("data").toObject();
        if (data.isEmpty()) data = root.value("data").toObject();
        const QJsonObject profile = data.value("creator").toObject().isEmpty()
            ? data.value("userinfo").toObject() : data.value("creator").toObject();
        QString avatar = profile.value("avatarUrl").toString(profile.value("headimg").toString());
        if (avatar.isEmpty()) avatar = QStringLiteral("https://q.qlogo.cn/headimg_dl?dst_uin=") + uin + QStringLiteral("&spec=640");
        const QString prevNick = prevAccount.value(QStringLiteral("nickname")).toString();
        const QString nickname = profile.value("nick").toString(
            profile.value("nickname").toString(prevNick.isEmpty() ? (QStringLiteral("QQ用户") + uin.right(4)) : prevNick));
        if (ok || prevAccount.isEmpty()) {
            QJsonObject account = prevAccount;
            account.insert(QStringLiteral("userId"), uin);
            account.insert(QStringLiteral("nickname"), nickname);
            account.insert(QStringLiteral("avatarUrl"), highResolutionCover(avatar, "qq"));
            account.insert(QStringLiteral("platform"), QStringLiteral("qq"));
            m_accounts.insert(QStringLiteral("qq"), account);
            saveLegacyStorage();
            cacheAvatar(account.value(QStringLiteral("avatarUrl")).toString(), QStringLiteral("qq"));
            emit accountChanged();
        }
        requestQqVipInfo();
        requestQqUserPlaylists(uin, silent);
        requestQqLikedSongsSync(uin);
    });
}

void MusicBridge::requestQqLikedSongsSync(const QString &uin)
{
    if (m_qqCookie.isEmpty() || uin.isEmpty()) return;
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort)
             + QStringLiteral("/user/getUserLikedSongs"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("uin"), uin);
    query.addQueryItem(QStringLiteral("offset"), QStringLiteral("0"));
    query.addQueryItem(QStringLiteral("limit"), QStringLiteral("300"));
    url.setQuery(query);
    QNetworkRequest request(url);
    request.setTransferTimeout(15000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const bool ok = reply->error() == QNetworkReply::NoError;
        const QByteArray payload = reply->readAll();
        reply->deleteLater();
        if (!ok || payload.isEmpty()) return;
        const QJsonObject root = QJsonDocument::fromJson(payload).object();
        QJsonArray songlist = root.value(QStringLiteral("response")).toObject()
            .value(QStringLiteral("data")).toObject().value(QStringLiteral("songlist")).toArray();
        if (songlist.isEmpty()) {
            const QJsonArray cdlist = root.value(QStringLiteral("response")).toObject()
                .value(QStringLiteral("cdlist")).toArray();
            if (!cdlist.isEmpty())
                songlist = cdlist.first().toObject().value(QStringLiteral("songlist")).toArray();
        }
        if (songlist.isEmpty()) return;
        QJsonArray parsed;
        for (const QJsonValue &v : songlist) {
            const QJsonObject item = v.toObject();
            const QString mid = item.value(QStringLiteral("songmid")).toString(item.value(QStringLiteral("mid")).toString());
            if (mid.isEmpty()) continue;
            QStringList artists;
            for (const QJsonValue &s : item.value(QStringLiteral("singer")).toArray())
                artists << s.toObject().value(QStringLiteral("name")).toString();
            const QString albumMid = item.value(QStringLiteral("albummid")).toString(
                item.value(QStringLiteral("album")).toObject().value(QStringLiteral("mid")).toString());
            QString cover;
            if (!albumMid.isEmpty() && albumMid != QStringLiteral("00000000000000"))
                cover = QStringLiteral("https://y.gtimg.cn/music/photo_new/T002R800x800M000") + albumMid + QStringLiteral(".jpg");
            parsed.append(QJsonObject{
                {"id", QStringLiteral("qq-") + mid},
                {"platformId", mid},
                {"songId", jsonInt64(item.value("songid")) > 0 ? jsonInt64(item.value("songid")) : jsonInt64(item.value("id"))},
                {"name", item.value("songname").toString(item.value("name").toString())},
                {"artist", artists.join(QStringLiteral(", "))},
                {"cover", highResolutionCover(cover, "qq")},
                {"duration", item.value("interval").toInt()},
                {"source", QStringLiteral("qq")},
                {"isLiked", true}
            });
        }
        if (!parsed.isEmpty()) mergeSongsIntoFavorites(parsed);
    });
}

void MusicBridge::requestQqVipInfo()
{
    if (m_qqCookie.isEmpty()) return;
    const QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort)
                   + QStringLiteral("/user/getVipInfo"));
    QNetworkRequest request(url);
    request.setTransferTimeout(12000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const QByteArray payload = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        reply->deleteLater();
        if (!ok || m_qqCookie.isEmpty()) return;

        const QJsonObject root = QJsonDocument::fromJson(payload).object();
        QJsonObject data = root.value(QStringLiteral("response")).toObject()
                               .value(QStringLiteral("req_1")).toObject()
                               .value(QStringLiteral("data")).toObject();
        if (data.isEmpty())
            data = root.value(QStringLiteral("response")).toObject()
                       .value(QStringLiteral("data")).toObject();
        if (data.isEmpty()) return;

        const QJsonObject identity = data.value(QStringLiteral("identity")).toObject();
        const bool hugeVip = jsonPositive(identity.value(QStringLiteral("HugeVip")));
        const bool luxuryVip = jsonPositive(data.value(QStringLiteral("svip")));
        const bool greenVip = jsonPositive(identity.value(QStringLiteral("vip")));
        const bool groupVip = jsonPositive(identity.value(QStringLiteral("GroupVipFlag")));
        const bool active = hugeVip || luxuryVip || greenVip || groupVip;
        QString label = QStringLiteral("普通用户");
        if (hugeVip) label = QStringLiteral("超级会员");
        else if (luxuryVip) label = QStringLiteral("豪华绿钻");
        else if (greenVip) label = QStringLiteral("绿钻会员");
        else if (groupVip) label = QStringLiteral("团体会员");

        const int level = active ? jsonInteger(identity.value(QStringLiteral("level"))) : 0;
        if (active && level > 0) label += QStringLiteral(" Lv.%1").arg(level);
        const QDate expiry = latestQqExpiry(identity, data);
        const QString expiryText = active && expiry.isValid()
            ? expiry.toString(QStringLiteral("yyyy-MM-dd")) : QString();

        QJsonObject account = m_accounts.value(QStringLiteral("qq")).toObject();
        if (account.isEmpty()) return;
        account.insert(QStringLiteral("vipActive"), active);
        account.insert(QStringLiteral("vipLabel"), label);
        account.insert(QStringLiteral("vipLevel"), level);
        account.insert(QStringLiteral("vipExpireDate"), expiryText);
        m_accounts.insert(QStringLiteral("qq"), account);
        saveLegacyStorage();
        emit accountChanged();
    });
}

void MusicBridge::requestQqUserPlaylists(const QString &uin, bool silent)
{
    requestQqCreatedPlaylists(uin, silent);
}

void MusicBridge::requestQqCreatedPlaylists(const QString &uin, bool silent)
{
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/user/getUserPlaylists"));
    QUrlQuery query;
    query.addQueryItem("uin", uin);
    query.addQueryItem("offset", "0");
    query.addQueryItem("limit", "9999");
    url.setQuery(query);
    auto *reply = m_network.get(QNetworkRequest(url));
    connect(reply, &QNetworkReply::finished, this, [this, reply, uin, silent] {
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        reply->deleteLater();
        QJsonObject data = root.value("response").toObject().value("data").toObject();
        if (data.isEmpty()) data = root.value("data").toObject();
        QJsonArray raw = data.value("playlists").toArray();
        if (raw.isEmpty()) raw = data.value("list").toArray();
        if (raw.isEmpty()) raw = data.value("vecSongList").toArray();
        if (raw.isEmpty()) raw = data.value("diss_list").toArray();
        if (raw.isEmpty()) raw = findFirstPlaylistArrayInJson(root);
        QJsonArray created;
        for (const QJsonValue &value : raw) {
            const QJsonObject playlist = qqPlaylistFromJson(value.toObject());
            if (!playlist.isEmpty()) created.append(playlist);
        }
        requestQqLikedPlaylist(uin, created, silent);
    });
}

void MusicBridge::requestQqLikedPlaylist(const QString &uin, const QJsonArray &createdPlaylists, bool silent)
{
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort)
             + QStringLiteral("/user/getUserLikedSongs"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("uin"), uin);
    query.addQueryItem(QStringLiteral("offset"), QStringLiteral("0"));
    query.addQueryItem(QStringLiteral("limit"), QStringLiteral("9999"));
    url.setQuery(query);
    auto *reply = m_network.get(QNetworkRequest(url));
    connect(reply, &QNetworkReply::finished, this, [this, reply, uin, createdPlaylists, silent] {
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        reply->deleteLater();
        QJsonArray merged = createdPlaylists;
        QJsonObject data = root.value(QStringLiteral("response")).toObject()
                               .value(QStringLiteral("data")).toObject();
        if (data.isEmpty()) data = root.value(QStringLiteral("data")).toObject();
        const QJsonArray songs = data.value(QStringLiteral("songs")).toArray();
        const QJsonObject firstLiked = songs.isEmpty() ? QJsonObject() : songs.first().toObject();
        QJsonObject likedInfo = data.value(QStringLiteral("info")).toObject();
        if (likedInfo.isEmpty()) {
            likedInfo = firstLiked;
        } else if (!firstLiked.isEmpty() && !likedInfo.contains(QStringLiteral("picurl"))
                   && !likedInfo.contains(QStringLiteral("logo"))
                   && !likedInfo.contains(QStringLiteral("cover"))) {
            const QString picUrl = firstLiked.value(QStringLiteral("picurl")).toString();
            if (!picUrl.isEmpty()) likedInfo.insert(QStringLiteral("picurl"), picUrl);
        }
        if (!likedInfo.isEmpty()) {
            if (!likedInfo.contains(QStringLiteral("dissid")))
                likedInfo.insert(QStringLiteral("dissid"), likedInfo.value(QStringLiteral("id")));
            if (!likedInfo.contains(QStringLiteral("dissname")))
                likedInfo.insert(QStringLiteral("dissname"), likedInfo.value(QStringLiteral("title")));
            if (!likedInfo.contains(QStringLiteral("songnum")))
                likedInfo.insert(QStringLiteral("songnum"), likedInfo.value(QStringLiteral("songCount")));
            const QJsonObject playlist = qqPlaylistFromJson(likedInfo);
            bool duplicate = false;
            for (const QJsonValue &value : std::as_const(merged)) {
                if (value.toObject().value(QStringLiteral("id")) == playlist.value(QStringLiteral("id"))) {
                    duplicate = true;
                    break;
                }
            }
            if (!playlist.isEmpty() && !duplicate) merged.prepend(playlist);
        }
        requestQqCollectedPlaylists(uin, merged, silent);
    });
}

void MusicBridge::requestQqCollectedPlaylists(const QString &uin, const QJsonArray &createdPlaylists, bool silent)
{
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/user/getUserCollectedSongLists"));
    QUrlQuery query;
    query.addQueryItem("uin", uin);
    query.addQueryItem("page", "1");
    query.addQueryItem("limit", "50");
    url.setQuery(query);
    auto *reply = m_network.get(QNetworkRequest(url));
    connect(reply, &QNetworkReply::finished, this, [this, reply, createdPlaylists, silent] {
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        reply->deleteLater();

        QJsonArray raw;
        QJsonObject response = root.value("response").toObject();
        if (response.isEmpty()) response = root;
        const QJsonObject data = response.value("data").toObject();
        raw = data.value("cdlist").toArray();
        if (raw.isEmpty()) raw = data.value("vecSongList").toArray();
        if (raw.isEmpty()) raw = data.value("vecDiss").toArray();
        if (raw.isEmpty()) raw = data.value("songlist").toArray();
        if (raw.isEmpty()) raw = data.value("list").toArray();
        if (raw.isEmpty()) raw = data.value("playlists").toArray();
        if (raw.isEmpty()) raw = response.value("cdlist").toArray();
        if (raw.isEmpty()) raw = response.value("vecSongList").toArray();
        if (raw.isEmpty()) raw = response.value("vecDiss").toArray();
        if (raw.isEmpty()) raw = response.value("songlist").toArray();
        if (raw.isEmpty()) raw = response.value("list").toArray();
        if (raw.isEmpty()) raw = findFirstPlaylistArrayInJson(root);

        QJsonArray collected;
        for (const QJsonValue &value : raw) {
            const QJsonObject playlist = qqPlaylistFromJson(value.toObject());
            if (!playlist.isEmpty()) collected.append(playlist);
        }

        QJsonArray merged = createdPlaylists;
        QSet<QString> seen;
        for (const QJsonValue &value : merged) {
            seen.insert(value.toObject().value("id").toString());
        }
        for (const QJsonValue &value : collected) {
            const QString id = value.toObject().value("id").toString();
            if (id.isEmpty() || seen.contains(id)) continue;
            seen.insert(id);
            merged.append(value);
        }

        // 两个只读上游偶发 502 时保留上次已同步的数据，避免一次刷新把
        // 用户侧边栏清空；任一接口成功返回歌单时再替换缓存。
        if (merged.isEmpty())
            merged = m_userPlaylistsByPlatform.value(QStringLiteral("qq")).toArray();
        m_userPlaylistsByPlatform.insert("qq", merged);
        saveLegacyStorage();
        if (m_platform == QStringLiteral("qq")) {
            m_userPlaylists = merged;
            emit userPlaylistsChanged();
        }
        if (!silent) {
            m_loginStatus = QStringLiteral("QQ 音乐登录成功");
            emit loginStateChanged();
            if (m_loginModalOpen) { m_loginModalOpen = false; emit loginModalChanged(false); }
            show_toast(QStringLiteral("QQ 音乐账号已同步"));
        }
    });
}

void MusicBridge::set_qq_cookie(const QString &cookie)
{
    const QString trimmed = cookie.trimmed();
    if (trimmed.isEmpty()) { show_toast(QStringLiteral("Cookie 不能为空")); return; }
    m_qqCookie = trimmed;
    refreshSidecarCookies();
    invalidatePlayUrlCache();
    saveLegacyStorage();
    m_loginStatus = QStringLiteral("QQ 音乐 Cookie 已绑定，正在获取账号信息…");
    emit loginStateChanged();
    requestQqAccount();
}

void MusicBridge::completeNeteaseLogin(const QString &cookie)
{
    if (cookie.isEmpty()) return;
    m_cookie = cookie;
    refreshSidecarCookies();
    invalidatePlayUrlCache();
    requestNeteaseAccount();
}

void MusicBridge::requestNeteaseAccount(bool silent)
{
    QNetworkRequest request{localApiUrl(QStringLiteral("/user/account"))};
    request.setTransferTimeout(12000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, silent] {
        const bool ok = reply->error() == QNetworkReply::NoError;
        const QJsonObject profile = QJsonDocument::fromJson(reply->readAll()).object().value("profile").toObject();
        reply->deleteLater();
        const QString userId = QString::number(profile.value("userId").toInteger());
        if (!ok || userId == "0") {
            if (!silent) {
                m_loginStatus = QStringLiteral("登录凭据未通过校验，请重新登录");
                emit loginStateChanged();
            }
            return;
        }
        QJsonObject account = m_accounts.value(QStringLiteral("netease")).toObject();
        account.insert(QStringLiteral("userId"), userId);
        account.insert(QStringLiteral("nickname"), profile.value("nickname"));
        account.insert(QStringLiteral("avatarUrl"), highResolutionCover(profile.value("avatarUrl").toString(), "netease"));
        account.insert(QStringLiteral("platform"), QStringLiteral("netease"));
        m_accounts.insert(QStringLiteral("netease"), account);
        saveLegacyStorage();
        cacheAvatar(account.value(QStringLiteral("avatarUrl")).toString(), QStringLiteral("netease"));
        emit accountChanged();
        requestNeteaseVipInfo(userId);
        requestUserPlaylists(userId, silent);
        requestNeteaseLikeList(userId);
    });
}

void MusicBridge::requestNeteaseLikeList(const QString &userId)
{
    if (m_cookie.isEmpty() || userId.isEmpty()) return;
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("uid"), userId);
    QNetworkRequest request{localApiUrl(QStringLiteral("/likelist"), query)};
    request.setTransferTimeout(12000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const bool ok = reply->error() == QNetworkReply::NoError;
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        reply->deleteLater();
        if (!ok) return;
        const QJsonArray ids = root.value(QStringLiteral("ids")).toArray();
        if (ids.isEmpty()) return;
        bool changed = false;
        for (const QJsonValue &idVal : ids) {
            const qint64 num = idVal.toInteger();
            if (num <= 0) continue;
            const QString idStr = QString::number(num);
            const QString key = QStringLiteral("netease-") + idStr;
            if (!m_favorites.contains(key)) {
                m_favorites.insert(key, QJsonObject{
                    {"id", key}, {"platformId", idStr}, {"source", QStringLiteral("netease")}, {"isLiked", true}
                });
                changed = true;
            }
        }
        if (changed) {
            applyFavoriteStates(m_songs);
            applyFavoriteStates(m_queue);
            if (songIsFavorite(m_current)) m_current.insert(QStringLiteral("isLiked"), true);
            saveLegacyStorage();
            emit favoritesChanged();
            emit songsChanged();
            emit queueChanged();
            emit currentSongChanged();
        }
    });
}

void MusicBridge::requestNeteaseVipInfo(const QString &userId)
{
    if (m_cookie.isEmpty() || userId.isEmpty()) return;
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("uid"), userId);
    QNetworkRequest request{localApiUrl(QStringLiteral("/vip/info/v2"), query)};
    request.setTransferTimeout(12000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply] {
        const QByteArray payload = reply->readAll();
        const bool ok = reply->error() == QNetworkReply::NoError;
        reply->deleteLater();
        if (!ok || m_cookie.isEmpty()) return;

        const QJsonObject root = QJsonDocument::fromJson(payload).object();
        const QJsonObject data = root.value(QStringLiteral("data")).toObject();
        if (data.isEmpty()) return;
        const QJsonObject redplus = data.value(QStringLiteral("redplus")).toObject();
        const QJsonObject associator = data.value(QStringLiteral("associator")).toObject();
        const QJsonObject musicPackage = data.value(QStringLiteral("musicPackage")).toObject();
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        const qint64 redplusExpiry = jsonInt64(redplus.value(QStringLiteral("expireTime")));
        const qint64 associatorExpiry = jsonInt64(associator.value(QStringLiteral("expireTime")));
        const qint64 packageExpiry = jsonInt64(musicPackage.value(QStringLiteral("expireTime")));
        const bool redplusActive = jsonInteger(redplus.value(QStringLiteral("vipLevel"))) > 0
            && redplusExpiry > now;
        const bool associatorActive = jsonInteger(associator.value(QStringLiteral("vipLevel"))) > 0
            && associatorExpiry > now;
        const bool packageActive = jsonInteger(musicPackage.value(QStringLiteral("vipLevel"))) > 0
            && packageExpiry > now;
        const bool active = redplusActive || associatorActive || packageActive;
        const int level = active ? jsonInteger(data.value(QStringLiteral("redVipLevel")),
            std::max({jsonInteger(redplus.value(QStringLiteral("vipLevel"))),
                      jsonInteger(associator.value(QStringLiteral("vipLevel"))),
                      jsonInteger(musicPackage.value(QStringLiteral("vipLevel"))) })) : 0;
        QString label = QStringLiteral("普通用户");
        if (redplusActive) label = QStringLiteral("黑胶 SVIP");
        else if (associatorActive) label = QStringLiteral("黑胶 VIP");
        else if (packageActive) label = QStringLiteral("音乐包会员");
        if (active && level > 0) label += QStringLiteral(" Lv.%1").arg(level);
        const qint64 expiry = std::max({redplusActive ? redplusExpiry : 0,
                                        associatorActive ? associatorExpiry : 0,
                                        packageActive ? packageExpiry : 0});

        QJsonObject account = m_accounts.value(QStringLiteral("netease")).toObject();
        if (account.isEmpty()) return;
        account.insert(QStringLiteral("vipActive"), active);
        account.insert(QStringLiteral("vipLabel"), label);
        account.insert(QStringLiteral("vipLevel"), level);
        account.insert(QStringLiteral("vipExpireDate"), expiryDateText(expiry));
        m_accounts.insert(QStringLiteral("netease"), account);
        saveLegacyStorage();
        emit accountChanged();
    });
}

void MusicBridge::requestUserPlaylists(const QString &userId, bool silent)
{
    QUrlQuery query; query.addQueryItem("uid", userId); query.addQueryItem("limit", "50");
    QNetworkRequest request{localApiUrl(QStringLiteral("/user/playlist"), query)};
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, userId, silent] {
        const QJsonArray raw = QJsonDocument::fromJson(reply->readAll()).object().value("playlist").toArray();
        reply->deleteLater();
        QJsonArray playlists;
        for (const QJsonValue &value : raw) {
            const QJsonObject item = value.toObject();
            playlists.append(QJsonObject{{"id", QString::number(item.value("id").toInteger())},
                {"name", item.value("name")}, {"cover", highResolutionCover(item.value("coverImgUrl").toString(), "netease")},
                {"trackCount", item.value("trackCount")}, {"source", "netease"}});
        }
        m_userPlaylistsByPlatform.insert("netease", playlists);
        saveLegacyStorage();
        if (m_platform == QStringLiteral("netease")) {
            m_userPlaylists = playlists;
            emit userPlaylistsChanged();
        }
        if (!silent) {
            m_loginStatus = QStringLiteral("登录成功"); emit loginStateChanged();
            if (m_loginModalOpen) { m_loginModalOpen = false; emit loginModalChanged(false); }
            show_toast(QStringLiteral("网易云音乐登录成功"));
        }

        // 同步用户喜欢的歌曲 ID 列表
        QUrlQuery likeQuery; likeQuery.addQueryItem("uid", userId);
        auto *likeReply = m_network.get(QNetworkRequest(localApiUrl(QStringLiteral("/likelist"), likeQuery)));
        connect(likeReply, &QNetworkReply::finished, this, [this, likeReply] {
            const QJsonObject doc = QJsonDocument::fromJson(likeReply->readAll()).object();
            likeReply->deleteLater();
            const QJsonArray ids = doc.value("ids").toArray();
            for (const auto &idVal : ids) {
                const QString numId = QString::number(idVal.toInteger());
                const QString fullId = QStringLiteral("netease-") + numId;
                if (!m_favorites.contains(fullId)) {
                    m_favorites.insert(fullId, QJsonObject{
                        {"id", fullId},
                        {"platformId", numId},
                        {"source", "netease"},
                        {"isLiked", true}
                    });
                }
            }
            applyFavoriteStates(m_songs);
            applyFavoriteStates(m_queue);
            if (songIsFavorite(m_current)) {
                m_current.insert(QStringLiteral("isLiked"), true);
                emit currentSongChanged();
            }
            saveLegacyStorage();
            emit favoritesChanged();
            emit songsChanged();
            emit queueChanged();
        });
    });
}

void MusicBridge::refresh_login_qr() { begin_login(m_loginPlatform); }
void MusicBridge::login_via_web(const QString &platform)
{
    if (platform != QStringLiteral("netease") && platform != QStringLiteral("qq")) return;
    const QString name = platform == QStringLiteral("qq") ? QStringLiteral("QQ 音乐")
                                                           : QStringLiteral("网易云音乐");
    show_toast(QStringLiteral("已打开 %1 官方网页登录窗口").arg(name));
    emit webLoginRequested(platform);
}

void MusicBridge::complete_web_login(const QString &platform, const QString &cookie)
{
    if (cookie.trimmed().isEmpty()) {
        setLastError(QStringLiteral("网页登录未捕获到有效登录凭据"));
        show_toast(m_lastError);
        return;
    }
    if (platform == QStringLiteral("netease")) {
        completeNeteaseLogin(cookie);
    } else if (platform == QStringLiteral("qq")) {
        set_qq_cookie(cookie);
    }
    show_toast(QStringLiteral("网页登录凭据已保存，正在同步账号资料"));
}
void MusicBridge::open_user_playlist(int index)
{
    if (index < 0 || index >= m_userPlaylists.size()) return;
    requestPlaylistDetail(m_userPlaylists.at(index).toObject());
}

void MusicBridge::refresh_user_playlists()
{
    if (m_platform == QStringLiteral("qq")) {
        const QString uin = m_accounts.value(QStringLiteral("qq")).toObject().value(QStringLiteral("userId")).toString();
        if (uin.isEmpty() || m_qqCookie.isEmpty()) { toggle_login_modal(); return; }
        requestQqUserPlaylists(uin, false);
        return;
    }
    const QString userId = m_accounts.value(QStringLiteral("netease")).toObject().value(QStringLiteral("userId")).toString();
    if (userId.isEmpty() || m_cookie.isEmpty()) { toggle_login_modal(); return; }
    requestUserPlaylists(userId, false);
}

void MusicBridge::open_home_playlist(int index)
{
    if (index < 0 || index >= m_homePlaylists.size()) return;
    requestPlaylistDetail(m_homePlaylists.at(index).toObject());
}

void MusicBridge::open_daily_playlist()
{
    const QJsonArray cachedHome = m_homeSongsByPlatform.value(m_platform).toArray();
    const QJsonArray dailySongs = cachedHome.isEmpty() ? m_songs : cachedHome;
    if (dailySongs.isEmpty()) return;
    if (m_songs != dailySongs) setSongs(dailySongs);
    m_playlistDetail = {
        {QStringLiteral("name"), m_platform == QStringLiteral("netease") ? QStringLiteral("每日推荐")
                                                                          : QStringLiteral("平台每日推荐")},
        {QStringLiteral("description"), QStringLiteral("从你的听歌轨迹中精选的每日推荐歌曲")},
        {QStringLiteral("cover"), dailySongs.first().toObject().value(QStringLiteral("cover")).toString()},
        {QStringLiteral("source"), m_platform},
        {QStringLiteral("count"), dailySongs.size()}
    };
    m_queue = dailySongs;
    emit playlistDetailChanged();
    emit queueChanged();
    set_view_mode(QStringLiteral("playlist_detail"));
}

QString MusicBridge::playlistCacheKey(const QJsonObject &playlist) const
{
    const QString source = playlist.value(QStringLiteral("source")).toString(m_platform);
    return source + QLatin1Char(':') + playlist.value(QStringLiteral("id")).toVariant().toString();
}

qint64 MusicBridge::restorePlaylistCache(const QJsonObject &playlist)
{
    if (playlist.value(QStringLiteral("_home")).toBool()) return -1;
    const QString key = playlistCacheKey(playlist);
    if (key.endsWith(QLatin1Char(':'))) return -1;

    QJsonObject cached = m_playlistCache.value(key);
    if (cached.isEmpty()) {
        const QString digest = QString::fromLatin1(
            QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha256).toHex());
        const QString cachePath = QDir(QStandardPaths::writableLocation(QStandardPaths::CacheLocation))
                                      .filePath(QStringLiteral("BetaMusicPlayerQt/playlists/")
                                                + digest + QStringLiteral(".json"));
        QFile file(cachePath);
        if (file.open(QIODevice::ReadOnly))
            cached = QJsonDocument::fromJson(file.readAll()).object();
        if (cached.value(QStringLiteral("key")).toString() != key)
            cached = {};
        if (!cached.isEmpty()) m_playlistCache.insert(key, cached);
    }

    QJsonObject detail = cached.value(QStringLiteral("detail")).toObject();
    const QJsonArray songs = cached.value(QStringLiteral("songs")).toArray();
    if (detail.isEmpty() || songs.isEmpty()) return -1;

    const QString cachedCover = detail.value(QStringLiteral("cover")).toString();
    if (cachedCover.isEmpty()
        || cachedCover.contains(QStringLiteral("cover_love_"), Qt::CaseInsensitive)
        || cachedCover.contains(QStringLiteral("default_cover"), Qt::CaseInsensitive)) {
        const QString summaryCover = playlist.value(QStringLiteral("cover")).toString();
        const QString firstSongCover = songs.first().toObject().value(QStringLiteral("cover")).toString();
        const QString betterCover = (!summaryCover.isEmpty()
                                     && !summaryCover.contains(QStringLiteral("cover_love_"), Qt::CaseInsensitive))
            ? summaryCover : firstSongCover;
        if (!betterCover.isEmpty()) detail.insert(QStringLiteral("cover"), betterCover);
    }

    m_playlistDetail = detail;
    setSongs(songs);
    emit playlistDetailChanged();
    set_view_mode(QStringLiteral("playlist_detail"));
    return cached.value(QStringLiteral("savedAt")).toVariant().toLongLong();
}

void MusicBridge::storePlaylistCache(const QJsonObject &playlist, const QJsonObject &detail,
                                     const QJsonArray &songs)
{
    if (playlist.value(QStringLiteral("_home")).toBool() || detail.isEmpty() || songs.isEmpty()) return;
    const QString key = playlistCacheKey(playlist);
    if (key.endsWith(QLatin1Char(':'))) return;
    const QJsonObject cached{
        {QStringLiteral("key"), key},
        {QStringLiteral("savedAt"), QDateTime::currentMSecsSinceEpoch()},
        {QStringLiteral("detail"), detail},
        {QStringLiteral("songs"), songs}
    };
    m_playlistCache.insert(key, cached);

    const QString digest = QString::fromLatin1(
        QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha256).toHex());
    const QString directory = QDir(QStandardPaths::writableLocation(QStandardPaths::CacheLocation))
                                  .filePath(QStringLiteral("BetaMusicPlayerQt/playlists"));
    QDir().mkpath(directory);
    QSaveFile file(QDir(directory).filePath(digest + QStringLiteral(".json")));
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(cached).toJson(QJsonDocument::Compact));
        file.commit();
    }
}

void MusicBridge::requestPlaylistDetail(const QJsonObject &playlistSummary)
{
    const bool homeRequest = playlistSummary.value(QStringLiteral("_home")).toBool();
    const QString requestKey = playlistCacheKey(playlistSummary);
    const quint64 requestSerial = homeRequest ? 0 : ++m_playlistRequestSerial;
    if (!homeRequest) {
        m_activePlaylistKey = requestKey;
        const qint64 savedAt = restorePlaylistCache(playlistSummary);
        const bool hasCache = savedAt >= 0;
        if (!hasCache) {
            m_playlistDetail = {
                {QStringLiteral("name"), playlistSummary.value(QStringLiteral("name")).toString()},
                {QStringLiteral("description"), playlistSummary.value(QStringLiteral("description")).toString()},
                {QStringLiteral("cover"), playlistSummary.value(QStringLiteral("cover")).toString()},
                {QStringLiteral("source"), playlistSummary.value(QStringLiteral("source")).toString(m_platform)},
                {QStringLiteral("count"), 0}
            };
            m_songs = {};
            m_queue = {};
            emit songsChanged();
            emit queueChanged();
            emit playlistDetailChanged();
            set_view_mode(QStringLiteral("playlist_detail"));
            setBusy(true);
        }
        // A recently fetched playlist is complete enough to reuse directly.
        // Older cache remains visible while a silent background refresh runs.
        if (hasCache && QDateTime::currentMSecsSinceEpoch() - savedAt < 15 * 60 * 1000)
            return;
    }
    const QString source = playlistSummary.value(QStringLiteral("source")).toString(m_platform);
    if (source == QStringLiteral("qq")) { requestQqPlaylistDetail(playlistSummary); return; }
    if (!homeRequest && m_songs.isEmpty()) setBusy(true);
    setLastError({});
    QUrlQuery query;
    query.addQueryItem("id", playlistSummary.value("id").toString());
    query.addQueryItem("s", "8");
    QNetworkRequest request{localApiUrl(QStringLiteral("/playlist/detail"), query)};
    request.setTransferTimeout(15000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, playlistSummary, requestKey, requestSerial, homeRequest] {
        const QJsonObject detailRoot = QJsonDocument::fromJson(reply->readAll()).object();
        const auto detailError = reply->error();
        reply->deleteLater();
        if (m_platform != QStringLiteral("netease")) return;
        if (!homeRequest && (requestSerial != m_playlistRequestSerial || requestKey != m_activePlaylistKey)) return;
        const QJsonObject playlist = detailRoot.value(QStringLiteral("playlist")).toObject();
        if (detailError != QNetworkReply::NoError || playlist.isEmpty()) {
            setBusy(false);
            setLastError(QStringLiteral("网易云歌单详情加载失败"));
            show_toast(m_lastError);
            return;
        }

        QUrlQuery tracksQuery;
        tracksQuery.addQueryItem(QStringLiteral("id"), playlistSummary.value(QStringLiteral("id")).toString());
        // The sidecar resolves trackIds through /api/v3/song/detail.  A large
        // limit is intentional here: the playlist page must not silently show
        // only the first batch returned by /playlist/detail.
        tracksQuery.addQueryItem(QStringLiteral("limit"), QStringLiteral("10000"));
        tracksQuery.addQueryItem(QStringLiteral("offset"), QStringLiteral("0"));
        QNetworkRequest tracksRequest{localApiUrl(QStringLiteral("/playlist/track/all"), tracksQuery)};
        tracksRequest.setTransferTimeout(20000);
        auto *tracksReply = m_network.get(tracksRequest);
        connect(tracksReply, &QNetworkReply::finished, this,
                [this, tracksReply, playlistSummary, playlist, detailRoot, requestKey, requestSerial, homeRequest] {
            const QJsonObject tracksRoot = QJsonDocument::fromJson(tracksReply->readAll()).object();
            const auto tracksError = tracksReply->error();
            tracksReply->deleteLater();
            if (m_platform != QStringLiteral("netease")) return;
            if (!homeRequest && (requestSerial != m_playlistRequestSerial || requestKey != m_activePlaylistKey)) return;

            QJsonArray tracks = tracksRoot.value(QStringLiteral("songs")).toArray();
            QJsonArray privileges = tracksRoot.value(QStringLiteral("privileges")).toArray();
            if (tracksError != QNetworkReply::NoError || tracks.isEmpty()) {
                tracks = playlist.value(QStringLiteral("tracks")).toArray();
                privileges = detailRoot.value(QStringLiteral("privileges")).toArray();
            }

            QHash<QString, int> feeById;
            for (const QJsonValue &value : privileges) {
                const QJsonObject item = value.toObject();
                feeById.insert(QString::number(item.value(QStringLiteral("id")).toInteger()),
                               item.value(QStringLiteral("fee")).toInt());
            }

            const QString playlistName = playlist.value(QStringLiteral("name")).toString(playlistSummary.value(QStringLiteral("name")).toString());
            const bool isFavoriteList = playlist.value(QStringLiteral("specialType")).toInt() == 5
                || playlistName.contains(QStringLiteral("我喜欢的音乐"))
                || playlistName.contains(QStringLiteral("Favorite"))
                || playlistSummary.value(QStringLiteral("name")).toString().contains(QStringLiteral("我喜欢的音乐"));

            QJsonArray parsed;
            for (const QJsonValue &value : tracks) {
                const QJsonObject item = value.toObject();
                const qint64 numericId = item.value(QStringLiteral("id")).toInteger();
                if (!numericId) continue;
                const QString id = QString::number(numericId);
                const QJsonObject album = item.value(QStringLiteral("al")).toObject();
                QStringList artistNames;
                for (const QJsonValue &artist : item.value(QStringLiteral("ar")).toArray())
                    artistNames << artist.toObject().value(QStringLiteral("name")).toString();
                const int fee = feeById.value(id, item.value(QStringLiteral("fee")).toInt());
                QJsonObject song = songObject(numericId, item.value(QStringLiteral("name")).toString(),
                    artistNames.join(QStringLiteral(", ")), album.value(QStringLiteral("name")).toString(),
                    highResolutionCover(album.value(QStringLiteral("picUrl")).toString(), QStringLiteral("netease")),
                    int(item.value(QStringLiteral("dt")).toDouble() / 1000));
                song.insert(QStringLiteral("vip"), fee == 1 || fee == 4);
                if (isFavoriteList || songIsFavorite(song)) {
                    song.insert(QStringLiteral("isLiked"), true);
                    m_favorites.insert(song.value(QStringLiteral("id")).toString(), song);
                }
                parsed.append(song);
            }
            if (isFavoriteList) {
                saveLegacyStorage();
                emit favoritesChanged();
            }
            if (parsed.isEmpty()) {
                setBusy(false);
                setLastError(QStringLiteral("歌单中没有可显示的歌曲"));
                show_toast(m_lastError);
                return;
            }
            m_playlistDetail = {
                {QStringLiteral("name"), playlistName},
                {QStringLiteral("description"), playlist.value(QStringLiteral("description")).toString()},
                {QStringLiteral("cover"), highResolutionCover(playlist.value(QStringLiteral("coverImgUrl")).toString(playlistSummary.value(QStringLiteral("cover")).toString()), QStringLiteral("netease"))},
                {QStringLiteral("source"), QStringLiteral("netease")},
                {QStringLiteral("count"), parsed.size()}
            };
            setSongs(parsed);
            emit playlistDetailChanged();
            set_view_mode(QStringLiteral("playlist_detail"));
            storePlaylistCache(playlistSummary, m_playlistDetail, parsed);
        });
    });
}

void MusicBridge::requestQqPlaylistDetail(const QJsonObject &playlistSummary)
{
    const bool homeRequest = playlistSummary.value(QStringLiteral("_home")).toBool();
    const QString requestKey = playlistCacheKey(playlistSummary);
    const quint64 requestSerial = homeRequest ? 0 : m_playlistRequestSerial;
    QString id = playlistSummary.value(QStringLiteral("id")).toString();
    id.remove(QRegularExpression(QStringLiteral("^qq_pl_")));
    QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/getSongListDetail"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("disstid"), id);
    url.setQuery(query);
    if (!homeRequest) setBusy(true);
    QNetworkRequest request(url);
    request.setTransferTimeout(20000);
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, playlistSummary, homeRequest, requestKey, requestSerial] {
        const QJsonObject root = QJsonDocument::fromJson(reply->readAll()).object();
        const auto error = reply->error();
        reply->deleteLater();
        if (m_platform != QStringLiteral("qq")) return;
        if (!homeRequest && (requestSerial != m_playlistRequestSerial || requestKey != m_activePlaylistKey)) return;
        const QJsonArray detailList = root.value(QStringLiteral("response")).toObject()
            .value(QStringLiteral("cdlist")).toArray();
        const QJsonObject detail = detailList.isEmpty() ? QJsonObject() : detailList.at(0).toObject();
        const QJsonArray tracks = detail.value(QStringLiteral("songlist")).toArray();
        if (error != QNetworkReply::NoError) {
            setBusy(false); setLastError(QStringLiteral("QQ 歌单加载失败")); show_toast(m_lastError); return;
        }
        if (tracks.isEmpty()) {
            // QQ 上游已把部分推荐歌单标记为私密：getSongListDetail 返回
            // subcode 4000（"check privacy error!"）且 songlist 为空。此时按
            // 歌单名回退搜索，避免整页空白或“加载失败”弹窗。
            QString fallbackQuery = playlistSummary.value(QStringLiteral("name")).toString();
            const int separator = fallbackQuery.indexOf(QRegularExpression(QStringLiteral("\\s*[|丨]")));
            if (separator > 0)
                fallbackQuery = fallbackQuery.left(separator).trimmed();
            if (fallbackQuery.isEmpty())
                fallbackQuery = QStringLiteral("热门歌曲");

            if (!homeRequest) {
                m_playlistDetail = {{QStringLiteral("name"), playlistSummary.value(QStringLiteral("name")).toString()},
                    {QStringLiteral("description"), QStringLiteral("该歌单暂不可用，已为你展示相关歌曲")},
                    {QStringLiteral("cover"), playlistSummary.value(QStringLiteral("cover")).toString()},
                    {QStringLiteral("source"), QStringLiteral("qq")},
                    {QStringLiteral("count"), 0}};
                emit playlistDetailChanged();
                set_view_mode(QStringLiteral("playlist_detail"));
            }

            QUrl fallbackUrl(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort)
                             + QStringLiteral("/getSearchByKey"));
            QUrlQuery fallbackParams;
            fallbackParams.addQueryItem(QStringLiteral("key"), fallbackQuery);
            fallbackParams.addQueryItem(QStringLiteral("limit"), QStringLiteral("30"));
            fallbackParams.addQueryItem(QStringLiteral("page"), QStringLiteral("1"));
            fallbackUrl.setQuery(fallbackParams);
            QNetworkRequest fallbackRequest(fallbackUrl);
            fallbackRequest.setTransferTimeout(15000);
            auto *fallbackReply = m_network.get(fallbackRequest);
            connect(fallbackReply, &QNetworkReply::finished, this,
                    [this, fallbackReply, playlistSummary, homeRequest, requestKey, requestSerial] {
                const QByteArray payload = fallbackReply->readAll();
                const bool ok = fallbackReply->error() == QNetworkReply::NoError;
                fallbackReply->deleteLater();
                if (m_platform != QStringLiteral("qq")) return;
                if (!homeRequest && (requestSerial != m_playlistRequestSerial || requestKey != m_activePlaylistKey)) return;
                if (!ok || payload.isEmpty()) {
                    setBusy(false);
                    setLastError(QStringLiteral("QQ 歌单加载失败"));
                    show_toast(m_lastError);
                    return;
                }
                handleQqSongs(payload);
                if (homeRequest) cacheCurrentHomeSongs();
                const QString playlistName = playlistSummary.value(QStringLiteral("name")).toString();
                if (!homeRequest && (playlistName.contains(QStringLiteral("我喜欢"))
                                     || playlistName.contains(QStringLiteral("Favorite"), Qt::CaseInsensitive)))
                    mergeSongsIntoFavorites(m_songs);
                if (!homeRequest && !m_songs.isEmpty()) {
                    m_playlistDetail.insert(QStringLiteral("count"), m_songs.size());
                    emit playlistDetailChanged();
                }
            });
            return;
        }
        handleQqSongs(QJsonDocument(QJsonObject{{QStringLiteral("data"), QJsonObject{{QStringLiteral("list"), tracks}}}})
                          .toJson(QJsonDocument::Compact));
        if (homeRequest) cacheCurrentHomeSongs();
        if (!playlistSummary.value(QStringLiteral("_home")).toBool()) {
            const QString playlistName = detail.value("dissname").toString(playlistSummary.value("name").toString());
            if (playlistName.contains(QStringLiteral("我喜欢"))
                || playlistName.contains(QStringLiteral("Favorite"), Qt::CaseInsensitive))
                mergeSongsIntoFavorites(m_songs);
            QString resolvedCover = highResolutionCover(detail.value("logo").toString(), "qq");
            const bool isPlaceholderCover = resolvedCover.isEmpty()
                || resolvedCover.contains(QStringLiteral("cover_love_"), Qt::CaseInsensitive)
                || resolvedCover.contains(QStringLiteral("default_cover"), Qt::CaseInsensitive);
            if (isPlaceholderCover) {
                const QString summaryCover = highResolutionCover(playlistSummary.value("cover").toString(), "qq");
                if (!summaryCover.isEmpty() && !summaryCover.contains(QStringLiteral("cover_love_"), Qt::CaseInsensitive))
                    resolvedCover = summaryCover;
                else if (!m_songs.isEmpty())
                    resolvedCover = m_songs.first().toObject().value(QStringLiteral("cover")).toString();
            }
            m_playlistDetail = {{"name", playlistName},
                {"description", detail.value("desc").toString()},
                {"cover", resolvedCover},
                {"source", "qq"}, {"count", tracks.size()}};
            emit playlistDetailChanged();
            set_view_mode(QStringLiteral("playlist_detail"));
            storePlaylistCache(playlistSummary, m_playlistDetail, m_songs);
        }
    });
}

void MusicBridge::logout(const QString &platform)
{
    if (platform != "netease" && platform != "qq") return;
    if (platform == "netease") m_cookie.clear();
    if (platform == "qq") m_qqCookie.clear();
    refreshSidecarCookies();
    invalidatePlayUrlCache();
    m_accounts.remove(platform);
    m_userPlaylistsByPlatform.remove(platform);
    if (m_platform == platform) m_userPlaylists = {};
    saveLegacyStorage();
    emit accountChanged(); emit userPlaylistsChanged();
    show_toast(QStringLiteral("已退出当前平台账号"));
}
void MusicBridge::toggle_like(const QString &songId)
{
    if (songId.isEmpty()) return;
    const bool liked = m_favorites.contains(songId);
    QJsonObject target;
    auto updateArray = [&target, &songId, liked](QJsonArray &items) {
        for (int index = 0; index < items.size(); ++index) {
            QJsonObject song = items.at(index).toObject();
            if (song.value(QStringLiteral("id")).toVariant().toString() != songId) continue;
            if (target.isEmpty()) target = song;
            song.insert(QStringLiteral("isLiked"), !liked);
            items[index] = song;
        }
    };
    updateArray(m_songs);
    updateArray(m_queue);
    updateArray(m_localSongs);
    if (m_current.value(QStringLiteral("id")).toVariant().toString() == songId) {
        if (target.isEmpty()) target = m_current;
        m_current.insert(QStringLiteral("isLiked"), !liked);
    }
    if (target.isEmpty()) target = m_current;
    target.insert(QStringLiteral("isLiked"), !liked);
    if (liked) m_favorites.remove(songId);
    else m_favorites.insert(songId, target);
    m_playlistCache.clear();
    saveLegacyStorage();
    emit favoritesChanged(); emit songsChanged(); emit queueChanged();
    emit localSongsChanged(); emit currentSongChanged();

    const bool nowLiked = !liked;
    const QString source = target.value(QStringLiteral("source")).toString();
    const QString platformId = target.value(QStringLiteral("platformId")).toVariant().toString();
    if (source == QStringLiteral("netease")) {
        if (m_cookie.isEmpty()) {
            show_toast(nowLiked ? QStringLiteral("已保存到本地收藏（登录网易云后可同步云端）")
                                : QStringLiteral("已取消本地收藏"));
            return;
        }
        bool ok = false;
        const qint64 numericId = platformId.toLongLong(&ok);
        if (ok && numericId > 0) {
            QUrlQuery query;
            query.addQueryItem(QStringLiteral("id"), platformId);
            query.addQueryItem(QStringLiteral("like"), nowLiked ? QStringLiteral("true") : QStringLiteral("false"));
            QNetworkRequest req{localApiUrl(QStringLiteral("/like"), query)};
            req.setTransferTimeout(12000);
            auto *reply = m_network.get(req);
            connect(reply, &QNetworkReply::finished, this, [this, reply, nowLiked] {
                const bool netOk = reply->error() == QNetworkReply::NoError;
                const QJsonObject res = QJsonDocument::fromJson(reply->readAll()).object();
                reply->deleteLater();
                const int code = res.value(QStringLiteral("code")).toInt(-1);
                if (netOk && code == 200) {
                    show_toast(nowLiked ? QStringLiteral("已收藏到网易云「我喜欢的音乐」")
                                        : QStringLiteral("已从网易云「我喜欢的音乐」取消收藏"));
                    const QString uid = m_accounts.value(QStringLiteral("netease")).toObject()
                        .value(QStringLiteral("userId")).toString();
                    if (!uid.isEmpty()) requestUserPlaylists(uid, true);
                } else {
                    show_toast(nowLiked ? QStringLiteral("已更新本地收藏（网易云云端同步失败，请检查登录状态）")
                                        : QStringLiteral("已取消本地收藏（网易云云端同步失败）"));
                }
            });
        }
    } else if (source == QStringLiteral("qq")) {
        if (m_qqCookie.isEmpty()) {
            show_toast(nowLiked ? QStringLiteral("已保存到本地收藏（登录 QQ 音乐后可同步云端）")
                                : QStringLiteral("已取消本地收藏"));
            return;
        }
        if (!ensureSidecarAlive()) {
            show_toast(nowLiked ? QStringLiteral("已保存到本地收藏；本地音乐服务启动中，稍后可重试云端同步")
                                : QStringLiteral("已取消本地收藏；本地音乐服务启动中"));
            return;
        }
        QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort)
                 + QStringLiteral("/__beta_qq_like"));
        QUrlQuery query;
        query.addQueryItem(QStringLiteral("songmid"), platformId);
        const qint64 qqSongId = jsonInt64(target.value(QStringLiteral("songId")));
        if (qqSongId > 0) query.addQueryItem(QStringLiteral("songid"), QString::number(qqSongId));
        query.addQueryItem(QStringLiteral("like"), nowLiked ? QStringLiteral("true") : QStringLiteral("false"));
        url.setQuery(query);
        QNetworkRequest req(url);
        req.setTransferTimeout(12000);
        auto *reply = m_network.get(req);
        connect(reply, &QNetworkReply::finished, this, [this, reply, nowLiked] {
            const bool netOk = reply->error() == QNetworkReply::NoError;
            const QJsonObject res = QJsonDocument::fromJson(reply->readAll()).object();
            reply->deleteLater();
            if (netOk && res.value(QStringLiteral("ok")).toBool()) {
                show_toast(nowLiked ? QStringLiteral("已收藏到 QQ 音乐「我喜欢」")
                                    : QStringLiteral("已从 QQ 音乐「我喜欢」取消收藏"));
                const QString uin = m_accounts.value(QStringLiteral("qq")).toObject()
                    .value(QStringLiteral("userId")).toString();
                if (!uin.isEmpty()) requestQqUserPlaylists(uin, true);
            } else {
                const QString msg = res.value(QStringLiteral("message")).toString();
                show_toast(msg.isEmpty()
                    ? QStringLiteral("已更新本地收藏（QQ 音乐云端同步失败，请重新登录后重试）")
                    : QStringLiteral("已更新本地收藏（%1）").arg(msg));
            }
        });
    } else {
        show_toast(nowLiked ? QStringLiteral("已收藏到本地喜欢列表")
                            : QStringLiteral("已取消收藏"));
    }
}
void MusicBridge::import_local_files()
{
    importLocalFiles(QFileDialog::getOpenFileNames(nullptr, QStringLiteral("导入本地音乐"), {},
        QStringLiteral("Audio (*.mp3 *.flac *.wav *.m4a *.aac *.ogg *.opus)")));
}

void MusicBridge::import_local_folder()
{
    const QString folder = QFileDialog::getExistingDirectory(nullptr, QStringLiteral("选择音乐文件夹"));
    if (folder.isEmpty()) return;
    QStringList paths;
    QDirIterator iterator(folder, {QStringLiteral("*.mp3"), QStringLiteral("*.flac"), QStringLiteral("*.wav"),
                                   QStringLiteral("*.m4a"), QStringLiteral("*.aac"), QStringLiteral("*.ogg"),
                                   QStringLiteral("*.opus")}, QDir::Files, QDirIterator::Subdirectories);
    while (iterator.hasNext()) paths << iterator.next();
    importLocalFiles(paths);
}

void MusicBridge::import_local_paths(const QVariantList &urls)
{
    {
        QStringList expanded;
        for (const QVariant &value : urls) {
            const QUrl url(value.toString());
            const QString path = url.isLocalFile() ? url.toLocalFile() : value.toString();
            if (QFileInfo(path).isDir()) {
                QDirIterator iterator(path, {QStringLiteral("*.mp3"), QStringLiteral("*.flac"), QStringLiteral("*.wav"),
                                             QStringLiteral("*.m4a"), QStringLiteral("*.aac"), QStringLiteral("*.ogg"),
                                             QStringLiteral("*.opus")}, QDir::Files, QDirIterator::Subdirectories);
                while (iterator.hasNext()) expanded << iterator.next();
            } else {
                expanded << path;
            }
        }
        importLocalFiles(expanded);
        return;
    }
    QStringList paths;
    for (const QVariant &value : urls) {
        const QUrl url(value.toString());
        paths << (url.isLocalFile() ? url.toLocalFile() : value.toString());
    }
    importLocalFiles(paths);
}

void MusicBridge::remove_local_song(const QString &songId)
{
    for (int i = 0; i < m_localSongs.size(); ++i) {
        if (m_localSongs.at(i).toObject().value(QStringLiteral("id")).toString() != songId) continue;
        m_localSongs.removeAt(i);
        persistLocalLibrary();
        show_toast(QStringLiteral("已从本地资料库移除，不会删除原音频文件"));
        return;
    }
}

void MusicBridge::importLocalFiles(const QStringList &paths)
{
    QSet<QString> knownPaths;
    for (const QJsonValue &value : std::as_const(m_localSongs)) {
        const QString path = QUrl(value.toObject().value(QStringLiteral("audioUrl")).toString()).toLocalFile();
        knownPaths.insert(QFileInfo(path).canonicalFilePath().toLower());
    }
    QJsonArray addedSongs;
    for (const QString &path : paths) {
        const QFileInfo file(path);
        const QString canonical = file.canonicalFilePath();
        if (!file.exists() || !file.isFile() || canonical.isEmpty()
            || knownPaths.contains(canonical.toLower())) continue;
        knownPaths.insert(canonical.toLower());
        const QString stableId = QString::fromLatin1(QCryptographicHash::hash(
            canonical.toUtf8(), QCryptographicHash::Sha256).toHex());
        const QJsonObject song{{"id", QStringLiteral("local-") + stableId},
            {"platformId", ""}, {"name", file.completeBaseName()}, {"artist", QStringLiteral("本地音乐")},
            {"album", file.dir().dirName()}, {"cover", ""}, {"duration", 0}, {"source", "local"},
            {"audioUrl", QUrl::fromLocalFile(canonical).toString()}, {"vip", false}, {"isLiked", false}};
        m_localSongs.append(song);
        addedSongs.append(song);
    }
    if (addedSongs.isEmpty()) {
        show_toast(QStringLiteral("没有发现新的受支持音频文件"));
        return;
    }
    persistLocalLibrary();
    set_view_mode(QStringLiteral("local"));
    show_toast(QStringLiteral("已导入 %1 首本地音乐").arg(addedSongs.size()));

    m_metaQueue.clear();
    for (const QJsonValue &song : std::as_const(addedSongs))
        m_metaQueue << QUrl(song.toObject().value("audioUrl").toString()).toLocalFile();
    m_metaSongIndex = -1;
    probeNextLocalMetadata();
}

void MusicBridge::probeNextLocalMetadata()
{
    while (!m_metaQueue.isEmpty()) {
        const QString path = m_metaQueue.takeFirst();
        if (path.isEmpty() || !QFile::exists(path)) continue;
        m_metaSongIndex = -1;
        const QString fileUrl = QUrl::fromLocalFile(path).toString();
        for (int i = 0; i < m_localSongs.size(); ++i) {
            if (m_localSongs.at(i).toObject().value(QStringLiteral("audioUrl")).toString() == fileUrl) {
                m_metaSongIndex = i;
                break;
            }
        }
        if (m_metaSongIndex < 0) continue;
        m_metaReader.setSource(QUrl::fromLocalFile(path));
        return;
    }
}

void MusicBridge::applyLocalMetadata()
{
    if (m_metaSongIndex < 0 || m_metaSongIndex >= m_localSongs.size()) return;
    QJsonObject song = m_localSongs.at(m_metaSongIndex).toObject();
    const QMediaMetaData md = m_metaReader.metaData();

    const QString title = md.stringValue(QMediaMetaData::Title).trimmed();
    const QString artist = md.stringValue(QMediaMetaData::ContributingArtist).trimmed();
    const QString album = md.stringValue(QMediaMetaData::AlbumTitle).trimmed();
    const qint64 durationMs = m_metaReader.duration();
    if (!title.isEmpty()) song.insert(QStringLiteral("name"), title);
    if (!artist.isEmpty()) song.insert(QStringLiteral("artist"), artist);
    if (!album.isEmpty()) song.insert(QStringLiteral("album"), album);
    if (durationMs > 0) song.insert(QStringLiteral("duration"), int(durationMs / 1000));

    const QVariant thumb = md.value(QMediaMetaData::ThumbnailImage);
    const QImage image = thumb.canConvert<QImage>() ? thumb.value<QImage>() : QImage();
    if (!image.isNull()) {
        const QString cacheRoot = QDir(QStandardPaths::writableLocation(
            QStandardPaths::CacheLocation)).filePath(QStringLiteral("BetaMusicPlayerQt/covers"));
        QDir().mkpath(cacheRoot);
        const QString sourceUrl = song.value(QStringLiteral("audioUrl")).toString();
        const QString key = QString::fromLatin1(QCryptographicHash::hash(
            QUrl(sourceUrl).toLocalFile().toUtf8(), QCryptographicHash::Sha256).toHex());
        const QString cachedPath = QDir(cacheRoot).filePath(key + QStringLiteral(".jpg"));
        if (image.save(cachedPath, "JPG"))
            song.insert(QStringLiteral("cover"), QUrl::fromLocalFile(cachedPath).toString());
    }

    const int index = m_metaSongIndex;
    m_localSongs[index] = song;
    const QString songId = song.value(QStringLiteral("id")).toString();
    for (int i = 0; i < m_songs.size(); ++i) {
        if (m_songs.at(i).toObject().value(QStringLiteral("id")).toString() == songId)
            m_songs[i] = song;
    }
    for (int i = 0; i < m_queue.size(); ++i) {
        if (m_queue.at(i).toObject().value(QStringLiteral("id")).toString() == songId)
            m_queue[i] = song;
    }
    if (m_current.value(QStringLiteral("id")).toString() == songId) {
        m_current = song;
        emit currentSongChanged();
    }
    persistLocalLibrary();
    emit songsChanged();
    emit queueChanged();

    m_metaSongIndex = -1;
    probeNextLocalMetadata();
}
void MusicBridge::toggle_full_lyrics() { m_fullLyrics = !m_fullLyrics; emit fullLyricsChanged(m_fullLyrics); }
void MusicBridge::window_set_fullscreen(bool enabled)
{
    if (!m_window || enabled == m_fullscreen) return;
    if (enabled) {
        m_beforeFullscreenGeometry = m_window->geometry();
        m_beforeFullscreenMaximized = (m_window->windowState() & Qt::WindowMaximized) != 0;
        m_window->showFullScreen();
    } else if (m_beforeFullscreenMaximized) {
        m_window->showMaximized();
    } else {
        m_window->showNormal();
        if (m_beforeFullscreenGeometry.isValid()) m_window->setGeometry(m_beforeFullscreenGeometry);
    }
    m_fullscreen = enabled;
    emit windowFullscreenChanged(enabled);
}
void MusicBridge::window_toggle_fullscreen() { window_set_fullscreen(!m_fullscreen); }
void MusicBridge::toggle_desktop_lyric()
{
    if (!m_desktopLyricWindow) {
        show_toast(QStringLiteral("桌面歌词窗口未就绪"));
        return;
    }
    m_desktopLyricActive = !m_desktopLyricActive;
    if (m_desktopLyricActive) { m_desktopLyricWindow->setWindowState(Qt::WindowNoState); m_desktopLyricWindow->show(); }
    else m_desktopLyricWindow->hide();
    emit desktopLyricActiveChanged(m_desktopLyricActive);
}
void MusicBridge::set_desktop_lyric_locked(bool locked)
{
    if (!m_desktopLyricWindow) return;
    m_settings.insert(QStringLiteral("desktopLyricLocked"), locked);
    saveSettings();
    emit settingsChanged();
#ifdef Q_OS_WIN
    // 锁定后鼠标穿透，可操作背景窗口（原版 setDesktopLyricIgnoreMouse）。
    const HWND hwnd = reinterpret_cast<HWND>(m_desktopLyricWindow->winId());
    LONG_PTR exStyle = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    if (locked) exStyle |= WS_EX_TRANSPARENT | WS_EX_LAYERED;
    else exStyle &= ~LONG_PTR(WS_EX_TRANSPARENT);
    SetWindowLongPtrW(hwnd, GWL_EXSTYLE, exStyle);
#else
    Q_UNUSED(locked);
#endif
}
void MusicBridge::window_start_drag() { if (m_window) m_window->startSystemMove(); }
void MusicBridge::window_minimize() { if (m_window) m_window->showMinimized(); }
void MusicBridge::window_maximize() { if (!m_window) return; (m_window->windowState() & Qt::WindowMaximized) ? m_window->showNormal() : m_window->showMaximized(); }
void MusicBridge::window_close() { if (m_window) m_window->close(); }
void MusicBridge::refreshPosition(qint64 position)
{
    emit positionChanged(int(position));

    if (!isPlaying() || m_current.isEmpty()) {
        m_lastListeningTickMs = 0;
        return;
    }

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    if (m_lastListeningTickMs > 0) {
        const qint64 deltaMs = nowMs - m_lastListeningTickMs;
        if (deltaMs > 0 && deltaMs <= 2000) {
            accumulateListeningTime(deltaMs);
        }
    }
    m_lastListeningTickMs = nowMs;

    // 播放满 1.5 秒计入最近播放历史与听歌统计（每曲每次播放只记一次）
    if (position >= 1500 && m_historyRecordedSerial != m_playRequestSerial) {
        m_historyRecordedSerial = m_playRequestSerial;
        recordTrackPlay(m_current);
    }

    // 淡入淡出自动无缝切歌：在尾部淡出即将归零时平滑切入下一首
    const int cfMs = m_player.crossfadeMs();
    const qint64 durMs = m_player.duration();
    if (cfMs > 0 && durMs > 12000 && position >= durMs - 220
        && m_crossfadeTriggeredSerial != m_playRequestSerial) {
        m_crossfadeTriggeredSerial = m_playRequestSerial;
        if (m_repeatMode == QStringLiteral("one") && m_currentIndex >= 0) {
            m_player.setPosition(0);
            m_player.play();
        } else if (m_queue.size() > 1 || m_repeatMode == QStringLiteral("all")) {
            next();
        }
    }
}

// ============================================================================
// 10 段图形均衡器（EQ）与淡入淡出（Crossfade）
// ============================================================================

bool MusicBridge::eqEnabled() const
{
    return m_settings.value(QStringLiteral("eqEnabled")).toBool(false);
}

QString MusicBridge::eqPreset() const
{
    return m_settings.value(QStringLiteral("eqPreset")).toString(QStringLiteral("flat"));
}

QVariantList MusicBridge::eqBands() const
{
    const QJsonArray arr = m_settings.value(QStringLiteral("eqBands")).toArray();
    QVariantList out;
    out.reserve(SpatialAudioPlayer::kEqBandCount);
    for (int i = 0; i < SpatialAudioPlayer::kEqBandCount; ++i) {
        const double v = i < arr.size() ? arr.at(i).toDouble(0.0) : 0.0;
        out.append(std::clamp(v, -12.0, 12.0));
    }
    return out;
}

int MusicBridge::crossfadeMs() const
{
    return std::clamp(m_settings.value(QStringLiteral("crossfadeMs")).toInt(0), 0, 8000);
}

void MusicBridge::syncEqToPlayer()
{
    m_player.setEqEnabled(eqEnabled());
    std::array<float, SpatialAudioPlayer::kEqBandCount> bands{};
    const QJsonArray arr = m_settings.value(QStringLiteral("eqBands")).toArray();
    for (int i = 0; i < SpatialAudioPlayer::kEqBandCount; ++i) {
        bands[i] = float(std::clamp(i < arr.size() ? arr.at(i).toDouble(0.0) : 0.0, -12.0, 12.0));
    }
    m_player.setEqBands(bands);
}

void MusicBridge::set_eq_enabled(bool enabled)
{
    if (eqEnabled() == enabled) return;
    m_settings.insert(QStringLiteral("eqEnabled"), enabled);
    syncEqToPlayer();
    saveSettings();
    emit settingsChanged();
    emit audioEffectChanged();
}

void MusicBridge::set_eq_band(int index, double gainDb)
{
    if (index < 0 || index >= SpatialAudioPlayer::kEqBandCount) return;
    const double clamped = std::round(std::clamp(gainDb, -12.0, 12.0) * 2.0) / 2.0; // 0.5 dB 步进
    QJsonArray arr = m_settings.value(QStringLiteral("eqBands")).toArray();
    while (arr.size() < SpatialAudioPlayer::kEqBandCount) arr.append(0.0);
    if (std::abs(arr.at(index).toDouble(0.0) - clamped) < 0.01) return;
    arr[index] = clamped;
    m_settings.insert(QStringLiteral("eqBands"), arr);
    m_settings.insert(QStringLiteral("eqPreset"), QStringLiteral("custom"));
    if (!eqEnabled()) m_settings.insert(QStringLiteral("eqEnabled"), true);
    syncEqToPlayer();
    saveSettings();
    emit settingsChanged();
    emit audioEffectChanged();
}

void MusicBridge::apply_eq_preset(const QString &presetId)
{
    static const QHash<QString, std::array<double, 10>> kPresets = {
        {QStringLiteral("flat"),      {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0}},
        {QStringLiteral("pop"),       {-1.0, 1.5, 3.5, 4.0, 2.0, -0.5, -1.0, 1.0, 2.0, 2.5}},
        {QStringLiteral("vocal"),     {-2.0, -1.5, -1.0, 1.5, 3.5, 4.5, 3.5, 2.0, 0.5, -1.0}},
        {QStringLiteral("bass"),      {6.0, 5.0, 4.0, 2.0, 0.0, -0.5, 0.0, 0.5, 1.0, 1.5}},
        {QStringLiteral("rock"),      {4.5, 3.5, 1.5, -1.0, -1.5, 1.0, 3.0, 4.0, 4.5, 3.5}},
        {QStringLiteral("jazz"),      {3.0, 2.0, 1.0, 2.0, -1.0, -1.0, 0.5, 2.0, 3.0, 3.5}},
        {QStringLiteral("classical"), {4.0, 3.0, 2.0, 1.0, -0.5, -0.5, 0.5, 2.5, 3.5, 4.5}},
        {QStringLiteral("acg"),       {2.5, 3.0, 1.5, 0.0, 1.0, 2.5, 3.0, 3.5, 4.0, 3.0}},
    };
    const QString key = kPresets.contains(presetId) ? presetId : QStringLiteral("flat");
    const auto &vals = kPresets.value(key);
    QJsonArray arr;
    for (double v : vals) arr.append(v);
    m_settings.insert(QStringLiteral("eqBands"), arr);
    m_settings.insert(QStringLiteral("eqPreset"), key);
    if (key != QStringLiteral("flat")) m_settings.insert(QStringLiteral("eqEnabled"), true);
    syncEqToPlayer();
    saveSettings();
    emit settingsChanged();
    emit audioEffectChanged();
}

void MusicBridge::reset_eq()
{
    apply_eq_preset(QStringLiteral("flat"));
}

void MusicBridge::set_crossfade_ms(int milliseconds)
{
    const int clamped = std::clamp(milliseconds, 0, 8000);
    if (crossfadeMs() == clamped) return;
    m_settings.insert(QStringLiteral("crossfadeMs"), clamped);
    m_player.setCrossfadeMs(clamped);
    saveSettings();
    emit settingsChanged();
    emit audioEffectChanged();
}

// ============================================================================
// 深色主题 / 跟随系统明暗
// ============================================================================

QString MusicBridge::themeMode() const
{
    const QString mode = m_settings.value(QStringLiteral("themeMode")).toString(QStringLiteral("light"));
    if (mode == QStringLiteral("dark") || mode == QStringLiteral("system")) return mode;
    return QStringLiteral("light");
}

void MusicBridge::refreshSystemTheme()
{
    bool sysDark = false;
#ifdef Q_OS_WIN
    QSettings reg(QStringLiteral("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"),
                  QSettings::NativeFormat);
    const QVariant val = reg.value(QStringLiteral("AppsUseLightTheme"), 1);
    sysDark = (val.toInt() == 0);
#endif
    const QString mode = themeMode();
    const bool resolvedDark = (mode == QStringLiteral("dark"))
                           || (mode == QStringLiteral("system") && sysDark);
    const bool changed = (resolvedDark != m_darkMode) || (sysDark != m_systemDark);
    m_systemDark = sysDark;
    m_darkMode = resolvedDark;
    if (changed) emit themeChanged();
}

void MusicBridge::set_theme_mode(const QString &mode)
{
    const QString normalized = (mode == QStringLiteral("dark") || mode == QStringLiteral("system"))
        ? mode : QStringLiteral("light");
    if (themeMode() == normalized) return;
    m_settings.insert(QStringLiteral("themeMode"), normalized);
    saveSettings();
    emit settingsChanged();
    refreshSystemTheme();
    emit themeChanged();
}

void MusicBridge::toggle_theme()
{
    set_theme_mode(m_darkMode ? QStringLiteral("light") : QStringLiteral("dark"));
}

QVariantMap MusicBridge::themeColors() const
{
    if (m_darkMode) {
        return {
            {"bg", QStringLiteral("#161618")},
            {"sidebar", QStringLiteral("#1b1b1e")},
            {"titleBar", QStringLiteral("#1b1b1e")},
            {"playerBar", QStringLiteral("#e81c1c1f")},
            {"surface", QStringLiteral("#1e1e21")},
            {"card", QStringLiteral("#222225")},
            {"cardSolid", QStringLiteral("#222225")},
            {"cardHover", QStringLiteral("#2a2a2e")},
            {"inset", QStringLiteral("#26262a")},
            {"insetSubtle", QStringLiteral("#12ffffff")},
            {"headerBg", QStringLiteral("#1e1e21")},
            {"inputBg", QStringLiteral("#232327")},
            {"inputFocusBg", QStringLiteral("#2a2a2e")},
            {"border", QStringLiteral("#12ffffff")},
            {"borderStrong", QStringLiteral("#22ffffff")},
            {"divider", QStringLiteral("#0dffffff")},
            {"playerDivider", QStringLiteral("#14ffffff")},
            {"textPrimary", QStringLiteral("#f2f2f4")},
            {"textTitle", QStringLiteral("#f0f0f2")},
            {"textBody", QStringLiteral("#d8d8de")},
            {"textSecondary", QStringLiteral("#9898a0")},
            {"textMuted", QStringLiteral("#6a6a72")},
            {"rowHover", QStringLiteral("#10ffffff")},
            {"navActive", QStringLiteral("#2a2a2e")},
            {"navHover", QStringLiteral("#222226")},
            {"trackBg", QStringLiteral("#24ffffff")},
            {"trackFill", QStringLiteral("#e8e8ec")},
            {"playBtnBg", QStringLiteral("#f2f2f4")},
            {"playBtnHover", QStringLiteral("#ffffff")},
            {"playBtnIcon", QStringLiteral("#161618")},
            {"badgeBg", QStringLiteral("#26262a")},
            {"drawerBg", QStringLiteral("#ee1c1c1f")},
            {"modalBg", QStringLiteral("#202024")},
            {"chipBg", QStringLiteral("#28282c")},
            {"chipHover", QStringLiteral("#323237")},
            {"heroBg", QStringLiteral("#222225")},
            {"heroBorder", QStringLiteral("#14ffffff")}
        };
    }
    return {
        {"bg", QStringLiteral("#f5f6f8")},
        {"sidebar", QStringLiteral("#f9fafc")},
        {"titleBar", QStringLiteral("#f9fafc")},
        {"playerBar", QStringLiteral("#e6ffffff")},
        {"surface", QStringLiteral("#ffffff")},
        {"card", QStringLiteral("#b8ffffff")},
        {"cardSolid", QStringLiteral("#ffffff")},
        {"cardHover", QStringLiteral("#e8ffffff")},
        {"inset", QStringLiteral("#f1f3f6")},
        {"insetSubtle", QStringLiteral("#0d1f2937")},
        {"headerBg", QStringLiteral("#eff1f4")},
        {"inputBg", QStringLiteral("#e8ffffff")},
        {"inputFocusBg", QStringLiteral("#ffffff")},
        {"border", QStringLiteral("#141f2937")},
        {"borderStrong", QStringLiteral("#201f2937")},
        {"divider", QStringLiteral("#121f2937")},
        {"playerDivider", QStringLiteral("#e1e4e8")},
        {"textPrimary", QStringLiteral("#18202d")},
        {"textTitle", QStringLiteral("#253044")},
        {"textBody", QStringLiteral("#374151")},
        {"textSecondary", QStringLiteral("#697689")},
        {"textMuted", QStringLiteral("#929aa7")},
        {"rowHover", QStringLiteral("#66ffffff")},
        {"navActive", QStringLiteral("#f0ffffff")},
        {"navHover", QStringLiteral("#a8ffffff")},
        {"trackBg", QStringLiteral("#241f2937")},
        {"trackFill", QStringLiteral("#526075")},
        {"playBtnBg", QStringLiteral("#ffffff")},
        {"playBtnHover", QStringLiteral("#f4f5f7")},
        {"playBtnIcon", QStringLiteral("#18202d")},
        {"badgeBg", QStringLiteral("#ffffff")},
        {"drawerBg", QStringLiteral("#f5ffffff")},
        {"modalBg", QStringLiteral("#ffffff")},
        {"chipBg", QStringLiteral("#0a1f2937")},
        {"chipHover", QStringLiteral("#141f2937")},
        {"heroBg", QStringLiteral("#c5ffffff")},
        {"heroBorder", QStringLiteral("#f5ffffff")}
    };
}

// ============================================================================
// 跨平台灰歌自动补全（网易云 <-> QQ 音乐）
// ============================================================================

namespace {
QString normalizeMatchText(QString s)
{
    s = s.toLower().trimmed();
    // 去掉常见括号副标题与标点干扰
    s.remove(QRegularExpression(QStringLiteral("[\\(（\\[【][^\\)）\\]】]*[\\)）\\]】]")));
    s.remove(QRegularExpression(QStringLiteral("[^\\p{L}\\p{N}]")));
    return s;
}

bool hasVariantTag(const QString &name)
{
    const QString lower = name.toLower();
    return lower.contains(QStringLiteral("live"))
        || lower.contains(QStringLiteral("dj"))
        || lower.contains(QStringLiteral("remix"))
        || lower.contains(QStringLiteral("伴奏"))
        || lower.contains(QStringLiteral("翻唱"))
        || lower.contains(QStringLiteral("纯音乐"))
        || lower.contains(QStringLiteral("演奏"))
        || lower.contains(QStringLiteral("demo"));
}
} // namespace

void MusicBridge::attemptCrossPlatformFallback(const QJsonObject &song, bool autoplay, quint64 serial,
                                               qint64 resumePositionMs, const QString &fallbackReason)
{
    if (serial != m_playRequestSerial) return;
    m_crossPlatformAttempted = true;
    const QString origSource = song.value(QStringLiteral("source")).toString();
    const QString name = song.value(QStringLiteral("name")).toString().trimmed();
    const QString artist = song.value(QStringLiteral("artist")).toString().trimmed();
    if (name.isEmpty() || (origSource != QStringLiteral("netease") && origSource != QStringLiteral("qq"))) {
        skipUnavailableTrack(fallbackReason);
        return;
    }

    const QString primaryArtist = artist.section(QRegularExpression(QStringLiteral("[,/、&]")), 0, 0).trimmed();
    const QString keyword = primaryArtist.isEmpty() ? name : (name + QLatin1Char(' ') + primaryArtist);
    appendTrace(QByteArray("cross-platform:search from=") + origSource.toUtf8() + " kw=" + keyword.toUtf8());

    if (origSource == QStringLiteral("netease")) {
        // 网易云不可播 -> 搜索 QQ 音乐匹配同曲
        QUrl url(QStringLiteral("http://127.0.0.1:") + QString::number(m_qqPort) + QStringLiteral("/getSearchByKey"));
        QUrlQuery params;
        params.addQueryItem(QStringLiteral("key"), keyword);
        params.addQueryItem(QStringLiteral("limit"), QStringLiteral("10"));
        params.addQueryItem(QStringLiteral("page"), QStringLiteral("1"));
        url.setQuery(params);
        QNetworkRequest request(url);
        request.setTransferTimeout(9000);
        auto *reply = m_network.get(request);
        connect(reply, &QNetworkReply::finished, this,
                [this, reply, song, autoplay, serial, resumePositionMs, fallbackReason] {
            const QByteArray payload = reply->readAll();
            const bool ok = reply->error() == QNetworkReply::NoError;
            reply->deleteLater();
            if (serial != m_playRequestSerial) return;
            if (!ok || payload.isEmpty()) {
                skipUnavailableTrack(fallbackReason);
                return;
            }
            const QJsonObject root = QJsonDocument::fromJson(payload).object();
            const QJsonObject resp = root.value(QStringLiteral("response")).toObject();
            const QJsonObject data = resp.value(QStringLiteral("data")).toObject().isEmpty()
                ? root.value(QStringLiteral("data")).toObject() : resp.value(QStringLiteral("data")).toObject();
            QJsonArray raw = data.value(QStringLiteral("song")).toObject().value(QStringLiteral("list")).toArray();
            if (raw.isEmpty()) raw = data.value(QStringLiteral("list")).toArray();

            QJsonArray candidates;
            for (const QJsonValue &val : raw) {
                const QJsonObject item = val.toObject();
                const QString mid = item.value(QStringLiteral("songmid")).toString(item.value(QStringLiteral("mid")).toString());
                if (mid.isEmpty()) continue;
                QStringList singers;
                for (const QJsonValue &s : item.value(QStringLiteral("singer")).toArray())
                    singers << s.toObject().value(QStringLiteral("name")).toString();
                const QString mediaMid = item.value(QStringLiteral("strMediaMid")).toString(
                    item.value(QStringLiteral("file")).toObject().value(QStringLiteral("media_mid")).toString());
                candidates.append(QJsonObject{
                    {"source", QStringLiteral("qq")},
                    {"platformId", mid},
                    {"mediaMid", mediaMid},
                    {"name", item.value(QStringLiteral("songname")).toString(item.value(QStringLiteral("name")).toString())},
                    {"artist", singers.join(QStringLiteral(", "))},
                    {"duration", item.value(QStringLiteral("interval")).toInt(item.value(QStringLiteral("duration")).toInt())}
                });
            }
            resolveCrossPlatformCandidates(song, candidates, autoplay, serial, resumePositionMs, fallbackReason);
        });
    } else {
        // QQ 音乐不可播 -> 搜索网易云匹配同曲
        QNetworkRequest request{QUrl(QString::fromLatin1(kNeteaseBase) + QStringLiteral("/api/cloudsearch/pc"))};
        request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));
        request.setRawHeader("User-Agent", "Mozilla/5.0");
        request.setRawHeader("Referer", "https://music.163.com/");
        request.setTransferTimeout(9000);
        QUrlQuery form;
        form.addQueryItem(QStringLiteral("s"), keyword);
        form.addQueryItem(QStringLiteral("type"), QStringLiteral("1"));
        form.addQueryItem(QStringLiteral("limit"), QStringLiteral("10"));
        form.addQueryItem(QStringLiteral("offset"), QStringLiteral("0"));
        auto *reply = m_network.post(request, form.query(QUrl::FullyEncoded).toUtf8());
        connect(reply, &QNetworkReply::finished, this,
                [this, reply, song, autoplay, serial, resumePositionMs, fallbackReason] {
            const QByteArray payload = reply->readAll();
            const bool ok = reply->error() == QNetworkReply::NoError;
            reply->deleteLater();
            if (serial != m_playRequestSerial) return;
            if (!ok || payload.isEmpty()) {
                skipUnavailableTrack(fallbackReason);
                return;
            }
            const QJsonArray raw = QJsonDocument::fromJson(payload).object()
                .value(QStringLiteral("result")).toObject().value(QStringLiteral("songs")).toArray();
            QJsonArray candidates;
            for (const QJsonValue &val : raw) {
                const QJsonObject item = val.toObject();
                const qint64 id = item.value(QStringLiteral("id")).toInteger();
                if (id <= 0) continue;
                QStringList artists;
                for (const QJsonValue &ar : item.value(QStringLiteral("ar")).toArray())
                    artists << ar.toObject().value(QStringLiteral("name")).toString();
                candidates.append(QJsonObject{
                    {"source", QStringLiteral("netease")},
                    {"platformId", QString::number(id)},
                    {"name", item.value(QStringLiteral("name")).toString()},
                    {"artist", artists.join(QStringLiteral(", "))},
                    {"duration", int(item.value(QStringLiteral("dt")).toDouble() / 1000.0)}
                });
            }
            resolveCrossPlatformCandidates(song, candidates, autoplay, serial, resumePositionMs, fallbackReason);
        });
    }
}

void MusicBridge::resolveCrossPlatformCandidates(const QJsonObject &origSong, const QJsonArray &candidates,
                                                 bool autoplay, quint64 serial, qint64 resumePositionMs,
                                                 const QString &fallbackReason)
{
    if (serial != m_playRequestSerial) return;
    const QString origNameRaw = origSong.value(QStringLiteral("name")).toString();
    const QString origNameNorm = normalizeMatchText(origNameRaw);
    const QString origArtistNorm = normalizeMatchText(origSong.value(QStringLiteral("artist")).toString());
    const int origDuration = origSong.value(QStringLiteral("duration")).toInt();
    const bool origIsVariant = hasVariantTag(origNameRaw);

    int bestScore = -1000;
    QJsonObject bestMatch;
    for (const QJsonValue &val : candidates) {
        const QJsonObject cand = val.toObject();
        const QString cNameRaw = cand.value(QStringLiteral("name")).toString();
        const QString cNameNorm = normalizeMatchText(cNameRaw);
        const QString cArtistNorm = normalizeMatchText(cand.value(QStringLiteral("artist")).toString());
        if (cNameNorm.isEmpty()) continue;

        int score = 0;
        if (cNameNorm == origNameNorm) score += 60;
        else if (cNameNorm.contains(origNameNorm) || origNameNorm.contains(cNameNorm)) score += 35;
        else continue; // 歌名不相关直接跳过

        if (!origArtistNorm.isEmpty() && !cArtistNorm.isEmpty()) {
            if (cArtistNorm == origArtistNorm) score += 35;
            else if (cArtistNorm.contains(origArtistNorm) || origArtistNorm.contains(cArtistNorm)) score += 25;
            else score -= 15;
        }

        const int candDur = cand.value(QStringLiteral("duration")).toInt();
        if (origDuration > 0 && candDur > 0) {
            const int diff = std::abs(origDuration - candDur);
            if (diff <= 6) score += 20;
            else if (diff <= 15) score += 10;
            else if (diff > 40) score -= 35;
        }

        if (!origIsVariant && hasVariantTag(cNameRaw)) score -= 45;

        if (score > bestScore) {
            bestScore = score;
            bestMatch = cand;
        }
    }

    if (bestScore < 45 || bestMatch.isEmpty()) {
        appendTrace("cross-platform:no-match");
        skipUnavailableTrack(fallbackReason);
        return;
    }

    m_usingCrossPlatformSource = true;
    const QString targetSource = bestMatch.value(QStringLiteral("source")).toString();
    appendTrace(QByteArray("cross-platform:matched target=") + targetSource.toUtf8()
                + " pid=" + bestMatch.value(QStringLiteral("platformId")).toString().toUtf8()
                + " score=" + QByteArray::number(bestScore));
    show_toast(targetSource == QStringLiteral("qq")
        ? QStringLiteral("网易云音源受限，已自动匹配 QQ 音乐完整版")
        : QStringLiteral("QQ 音乐音源受限，已自动匹配网易云音乐"));

    if (targetSource == QStringLiteral("qq")) {
        requestQqPlayUrl(bestMatch, autoplay, serial, 0, resumePositionMs);
    } else {
        const QString quality = m_settings.value(QStringLiteral("audioQuality")).toString(QStringLiteral("high"));
        QStringList levels = (quality == QStringLiteral("lossless"))
            ? QStringList{QStringLiteral("lossless"), QStringLiteral("exhigh"), QStringLiteral("higher"), QStringLiteral("standard")}
            : (quality == QStringLiteral("standard")
               ? QStringList{QStringLiteral("standard")}
               : QStringList{QStringLiteral("exhigh"), QStringLiteral("higher"), QStringLiteral("standard")});
        requestPlayLevel(bestMatch, levels, 0, autoplay, serial, resumePositionMs);
    }
}

// ============================================================================
// 最近播放历史与听歌统计
// ============================================================================

void MusicBridge::recordTrackPlay(const QJsonObject &song)
{
    const QString songId = song.value(QStringLiteral("id")).toString();
    const QString name = song.value(QStringLiteral("name")).toString();
    if (songId.isEmpty() || name.isEmpty()) return;

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    QJsonObject entry = song;
    entry.insert(QStringLiteral("playedAt"), nowMs);

    // 去重后置顶（最多保留 200 条）
    QJsonArray updated;
    updated.append(entry);
    for (const QJsonValue &v : std::as_const(m_playHistory)) {
        if (updated.size() >= 200) break;
        const QJsonObject existing = v.toObject();
        if (existing.value(QStringLiteral("id")).toString() == songId) continue;
        updated.append(existing);
    }
    m_playHistory = updated;
    m_playHistoryModel.setItems(m_playHistory);

    // 更新听歌统计
    m_listeningStats.insert(QStringLiteral("totalPlays"),
                            m_listeningStats.value(QStringLiteral("totalPlays")).toInt(0) + 1);

    QJsonObject songsMap = m_listeningStats.value(QStringLiteral("songs")).toObject();
    QJsonObject songStat = songsMap.value(songId).toObject();
    songStat.insert(QStringLiteral("id"), songId);
    songStat.insert(QStringLiteral("platformId"), song.value(QStringLiteral("platformId")));
    songStat.insert(QStringLiteral("mediaMid"), song.value(QStringLiteral("mediaMid")));
    songStat.insert(QStringLiteral("audioUrl"), song.value(QStringLiteral("audioUrl")));
    songStat.insert(QStringLiteral("source"), song.value(QStringLiteral("source")));
    songStat.insert(QStringLiteral("name"), name);
    songStat.insert(QStringLiteral("artist"), song.value(QStringLiteral("artist")));
    songStat.insert(QStringLiteral("album"), song.value(QStringLiteral("album")));
    songStat.insert(QStringLiteral("cover"), song.value(QStringLiteral("cover")));
    songStat.insert(QStringLiteral("duration"), song.value(QStringLiteral("duration")));
    songStat.insert(QStringLiteral("vip"), song.value(QStringLiteral("vip")));
    songStat.insert(QStringLiteral("count"), songStat.value(QStringLiteral("count")).toInt(0) + 1);
    songStat.insert(QStringLiteral("lastPlayedAt"), nowMs);
    songsMap.insert(songId, songStat);
    m_listeningStats.insert(QStringLiteral("songs"), songsMap);

    const QString artistRaw = song.value(QStringLiteral("artist")).toString().trimmed();
    if (!artistRaw.isEmpty()) {
        const QString primaryArtist = artistRaw.section(QRegularExpression(QStringLiteral("[,/、]")), 0, 0).trimmed();
        if (!primaryArtist.isEmpty()) {
            QJsonObject artistsMap = m_listeningStats.value(QStringLiteral("artists")).toObject();
            QJsonObject aStat = artistsMap.value(primaryArtist).toObject();
            aStat.insert(QStringLiteral("name"), primaryArtist);
            aStat.insert(QStringLiteral("count"), aStat.value(QStringLiteral("count")).toInt(0) + 1);
            artistsMap.insert(primaryArtist, aStat);
            m_listeningStats.insert(QStringLiteral("artists"), artistsMap);
        }
    }

    const QString dayKey = QDate::currentDate().toString(QStringLiteral("yyyy-MM-dd"));
    QJsonObject dailyMap = m_listeningStats.value(QStringLiteral("daily")).toObject();
    QJsonObject dayObj = dailyMap.value(dayKey).toObject();
    dayObj.insert(QStringLiteral("plays"), dayObj.value(QStringLiteral("plays")).toInt(0) + 1);
    dailyMap.insert(dayKey, dayObj);
    // 清理 30 天前的日统计
    const QDate cutoff = QDate::currentDate().addDays(-30);
    for (const QString &k : dailyMap.keys()) {
        const QDate d = QDate::fromString(k, QStringLiteral("yyyy-MM-dd"));
        if (d.isValid() && d < cutoff) dailyMap.remove(k);
    }
    m_listeningStats.insert(QStringLiteral("daily"), dailyMap);

    saveLegacyStorage();
    emit historyChanged();
}

void MusicBridge::accumulateListeningTime(qint64 deltaMs)
{
    static qint64 s_pendingMs = 0;
    s_pendingMs += deltaMs;
    if (s_pendingMs < 5000) return; // 每 5 秒落账一次，避免高频 JSON 写入
    const qint64 addSec = s_pendingMs / 1000;
    s_pendingMs %= 1000;

    const qint64 totalSec = jsonInt64(m_listeningStats.value(QStringLiteral("totalSeconds"))) + addSec;
    m_listeningStats.insert(QStringLiteral("totalSeconds"), double(totalSec));

    const QString dayKey = QDate::currentDate().toString(QStringLiteral("yyyy-MM-dd"));
    QJsonObject dailyMap = m_listeningStats.value(QStringLiteral("daily")).toObject();
    QJsonObject dayObj = dailyMap.value(dayKey).toObject();
    const qint64 daySec = jsonInt64(dayObj.value(QStringLiteral("seconds"))) + addSec;
    dayObj.insert(QStringLiteral("seconds"), double(daySec));
    dailyMap.insert(dayKey, dayObj);
    m_listeningStats.insert(QStringLiteral("daily"), dailyMap);

    saveLegacyStorage();
    emit historyChanged();
}

QVariantMap MusicBridge::listeningStats() const
{
    const int totalPlays = m_listeningStats.value(QStringLiteral("totalPlays")).toInt(0);
    const qint64 totalSeconds = jsonInt64(m_listeningStats.value(QStringLiteral("totalSeconds")));
    const QJsonObject songsMap = m_listeningStats.value(QStringLiteral("songs")).toObject();
    const QJsonObject artistsMap = m_listeningStats.value(QStringLiteral("artists")).toObject();
    const QJsonObject dailyMap = m_listeningStats.value(QStringLiteral("daily")).toObject();

    // Top 10 单曲
    QList<QJsonObject> songList;
    songList.reserve(songsMap.size());
    for (auto it = songsMap.constBegin(); it != songsMap.constEnd(); ++it)
        songList.append(it.value().toObject());
    std::sort(songList.begin(), songList.end(), [](const QJsonObject &a, const QJsonObject &b) {
        const int ca = a.value(QStringLiteral("count")).toInt();
        const int cb = b.value(QStringLiteral("count")).toInt();
        if (ca != cb) return ca > cb;
        return jsonInt64(a.value(QStringLiteral("lastPlayedAt"))) > jsonInt64(b.value(QStringLiteral("lastPlayedAt")));
    });
    QVariantList topSongs;
    for (int i = 0; i < std::min(10, int(songList.size())); ++i)
        topSongs.append(songList.at(i).toVariantMap());

    // Top 6 歌手
    QList<QJsonObject> artistList;
    artistList.reserve(artistsMap.size());
    for (auto it = artistsMap.constBegin(); it != artistsMap.constEnd(); ++it)
        artistList.append(it.value().toObject());
    std::sort(artistList.begin(), artistList.end(), [](const QJsonObject &a, const QJsonObject &b) {
        return a.value(QStringLiteral("count")).toInt() > b.value(QStringLiteral("count")).toInt();
    });
    QVariantList topArtists;
    for (int i = 0; i < std::min(6, int(artistList.size())); ++i)
        topArtists.append(artistList.at(i).toVariantMap());

    // 最近 7 天活动曲线
    const QDate today = QDate::currentDate();
    QVariantList last7Days;
    int maxDayMin = 1;
    int todayMinutes = 0;
    for (int offset = 6; offset >= 0; --offset) {
        const QDate d = today.addDays(-offset);
        const QString key = d.toString(QStringLiteral("yyyy-MM-dd"));
        const QJsonObject dayObj = dailyMap.value(key).toObject();
        const int mins = int(std::lround(double(jsonInt64(dayObj.value(QStringLiteral("seconds")))) / 60.0));
        const int plays = dayObj.value(QStringLiteral("plays")).toInt(0);
        maxDayMin = std::max(maxDayMin, mins);
        if (offset == 0) todayMinutes = mins;
        last7Days.append(QVariantMap{
            {"label", offset == 0 ? QStringLiteral("今天") : d.toString(QStringLiteral("M/d"))},
            {"minutes", mins},
            {"plays", plays}
        });
    }

    return {
        {"totalPlays", totalPlays},
        {"totalMinutes", int(std::lround(double(totalSeconds) / 60.0))},
        {"uniqueSongs", songsMap.size()},
        {"todayMinutes", todayMinutes},
        {"maxDayMinutes", maxDayMin},
        {"topSongs", topSongs},
        {"topArtists", topArtists},
        {"last7Days", last7Days}
    };
}

void MusicBridge::play_history_index(int index)
{
    if (index < 0 || index >= m_playHistory.size()) return;
    m_queue = m_playHistory;
    applyFavoriteStates(m_queue);
    emit queueChanged();
    setCurrentIndex(index);
}

void MusicBridge::play_top_song(int index)
{
    const QVariantList top = listeningStats().value(QStringLiteral("topSongs")).toList();
    if (index < 0 || index >= top.size()) return;
    QJsonArray arr;
    for (const QVariant &v : top)
        arr.append(QJsonObject::fromVariantMap(v.toMap()));
    applyFavoriteStates(arr);
    m_queue = arr;
    emit queueChanged();
    setCurrentIndex(index);
}

void MusicBridge::clear_play_history()
{
    m_playHistory = {};
    m_playHistoryModel.setItems(m_playHistory);
    saveLegacyStorage();
    emit historyChanged();
    show_toast(QStringLiteral("已清空最近播放记录"));
}

void MusicBridge::clear_listening_stats()
{
    m_listeningStats = {};
    saveLegacyStorage();
    emit historyChanged();
    show_toast(QStringLiteral("已重置听歌统计数据"));
}

// ============================================================================
// 歌词卡片分享（1080px 高清 QPainter 渲染 -> 剪贴板 / PNG 文件）
// ============================================================================

QImage MusicBridge::loadCoverImageSync(const QString &coverUrl) const
{
    if (coverUrl.isEmpty()) return {};
    if (!coverUrl.startsWith(QStringLiteral("http"))) {
        const QString localPath = coverUrl.startsWith(QStringLiteral("file:"))
            ? QUrl(coverUrl).toLocalFile() : coverUrl;
        QImage img(localPath);
        if (!img.isNull()) return img;
    } else {
        const QString key = QString::fromLatin1(QCryptographicHash::hash(
            coverUrl.toUtf8(), QCryptographicHash::Sha256).toHex());
        const QString cachedPath = QDir(QStandardPaths::writableLocation(
            QStandardPaths::CacheLocation)).filePath(
                QStringLiteral("BetaMusicPlayerQt/covers/") + key + QStringLiteral(".jpg"));
        if (QFile::exists(cachedPath)) {
            QImage img(cachedPath);
            if (!img.isNull()) return img;
        }
    }
    return {};
}

bool MusicBridge::export_lyric_card(const QVariantList &lines, const QString &style, bool saveToFile)
{
    struct CardLine { QString text; QString translation; };
    QList<CardLine> parsedLines;
    for (const QVariant &v : lines) {
        if (v.canConvert<QVariantMap>()) {
            const QVariantMap m = v.toMap();
            const QString txt = m.value(QStringLiteral("text")).toString().trimmed();
            if (!txt.isEmpty()) {
                parsedLines.append({txt, m.value(QStringLiteral("translation")).toString().trimmed()});
            }
        } else {
            const QString txt = v.toString().trimmed();
            if (!txt.isEmpty()) parsedLines.append({txt, {}});
        }
    }
    if (parsedLines.isEmpty()) {
        show_toast(QStringLiteral("请先选择至少一句歌词"));
        return false;
    }

    const QString songName = m_current.value(QStringLiteral("name")).toString(QStringLiteral("未知歌曲"));
    const QString artistName = m_current.value(QStringLiteral("artist")).toString();
    const QImage coverImg = loadCoverImageSync(m_current.value(QStringLiteral("cover")).toString());

    const bool isPoster = (style == QStringLiteral("poster") || style == QStringLiteral("paper"));
    const bool isMinimal = (style == QStringLiteral("minimal"));
    const bool isAtmosphere = (!isPoster && !isMinimal);

    const QColor c0 = m_fluidColors.size() > 0 ? QColor(m_fluidColors.at(0).toString()) : QColor(0x3b, 0x59, 0x84);
    const QColor c1 = m_fluidColors.size() > 1 ? QColor(m_fluidColors.at(1).toString()) : QColor(0x28, 0x33, 0x48);

    constexpr int W = 1080;
    const int padX = isPoster ? 72 : 88;
    const int contentW = W - padX * 2;

    QFont lyricFont(QStringLiteral("Microsoft YaHei UI"), isAtmosphere ? 31 : (isPoster ? 27 : 29), QFont::Bold);
    QFont transFont(QStringLiteral("Microsoft YaHei UI"), 17, QFont::Normal);
    QFont titleFont(QStringLiteral("Microsoft YaHei UI"), isPoster ? 15 : 19, isPoster ? QFont::DemiBold : QFont::Bold);
    QFont metaFont(QStringLiteral("Microsoft YaHei UI"), 14, QFont::Normal);
    QFont markFont(QStringLiteral("Segoe UI"), 12, QFont::Medium);

    QFontMetrics fmLyric(lyricFont);
    QFontMetrics fmTrans(transFont);

    int lyricsBlockH = 0;
    for (const auto &cl : parsedLines) {
        const QRect r = fmLyric.boundingRect(QRect(0, 0, contentW, 2000), Qt::TextWordWrap, cl.text);
        lyricsBlockH += r.height();
        if (!cl.translation.isEmpty()) {
            const QRect rt = fmTrans.boundingRect(QRect(0, 0, contentW, 2000), Qt::TextWordWrap, cl.translation);
            lyricsBlockH += 10 + rt.height();
        }
        lyricsBlockH += isPoster ? 28 : 34;
    }

    int H = 1280;
    if (isPoster) {
        const int coverW = contentW; // 936x936 full-bleed framed artwork
        H = std::clamp(72 + coverW + 64 + lyricsBlockH + 44 + 68 + 64, 1320, 2600);
    } else {
        H = std::clamp(112 + lyricsBlockH + 112 + 92 + 96, 1080, 2200);
    }

    QImage card(W, H, QImage::Format_ARGB32_Premultiplied);
    card.fill(Qt::transparent);

    QPainter p(&card);
    p.setRenderHints(QPainter::Antialiasing | QPainter::TextAntialiasing | QPainter::SmoothPixmapTransform);

    // 通用柔焦封面绘制工具（供「通透毛玻璃」与「极简暗调」共用，与 QML 预览 1:1 同步）
    const auto drawBlurredCoverBg = [&](qreal alpha) {
        if (coverImg.isNull()) return;
        QImage blurBg = coverImg.scaled(56, 56, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        const int bx = std::max(0, (blurBg.width() - 56) / 2);
        const int by = std::max(0, (blurBg.height() - 56) / 2);
        blurBg = blurBg.copy(bx, by, std::min(56, blurBg.width()), std::min(56, blurBg.height()));
        blurBg = blurBg.scaled(14, 14, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        blurBg = blurBg.scaled(W, H, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        const int ox = std::max(0, (blurBg.width() - W) / 2);
        const int oy = std::max(0, (blurBg.height() - H) / 2);
        p.save();
        p.setOpacity(alpha);
        p.drawImage(QRect(0, 0, W, H), blurBg, QRect(ox, oy, W, H));
        p.restore();
    };

    // 1. 背景层（与 QML 实时预览 1:1 一致，无套框、无黑角）
    if (isPoster) {
        p.fillRect(0, 0, W, H, QColor(0xfb, 0xfa, 0xf7));
    } else if (isMinimal) {
        p.fillRect(0, 0, W, H, QColor(0x16, 0x16, 0x1c));
        drawBlurredCoverBg(0.24);
        QLinearGradient minVeil(0, 0, 0, H);
        minVeil.setColorAt(0.0, QColor(18, 18, 24, 90));
        minVeil.setColorAt(1.0, QColor(12, 12, 16, 150));
        p.fillRect(0, 0, W, H, minVeil);
    } else {
        // 通透毛玻璃：多级柔焦封面底图 + 晶莹半透明白雾玻璃层 + 柔和底部收敛
        float h0 = 0.0f, s0 = 0.0f, v0 = 0.0f;
        c0.getHsvF(&h0, &s0, &v0);
        const QColor baseTone = (h0 < 0.0f)
            ? QColor(0x28, 0x2e, 0x3a)
            : QColor::fromHsvF(h0, std::min(s0 * 0.65f, 0.48f), 0.34f);
        p.fillRect(0, 0, W, H, baseTone);
        drawBlurredCoverBg(0.76);

        QLinearGradient frostedVeil(0, 0, 0, H);
        frostedVeil.setColorAt(0.0, QColor(255, 255, 255, 42));
        frostedVeil.setColorAt(0.55, QColor(16, 20, 28, 36));
        frostedVeil.setColorAt(1.0, QColor(12, 14, 20, 108));
        p.fillRect(0, 0, W, H, frostedVeil);
    }

    const auto drawRoundedCover = [&](const QRectF &rect, qreal radius, bool softShadow) {
        if (softShadow) {
            p.save();
            for (int s = 3; s >= 1; --s) {
                QPainterPath sh;
                sh.addRoundedRect(rect.adjusted(-s * 2, s * 6, s * 2, s * 10), radius + 2, radius + 2);
                p.fillPath(sh, QColor(0, 0, 0, isPoster ? 7 * s : 18 * s));
            }
            p.restore();
        }
        p.save();
        QPainterPath clipPath;
        clipPath.addRoundedRect(rect, radius, radius);
        p.setClipPath(clipPath);
        if (!coverImg.isNull()) {
            const int sz = int(std::ceil(rect.width()));
            const QImage scaled = coverImg.scaled(sz, sz, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
            const int sx = (scaled.width() - sz) / 2;
            const int sy = (scaled.height() - sz) / 2;
            p.drawImage(rect, scaled, QRectF(sx, sy, sz, sz));
        } else {
            p.fillRect(rect, c0);
        }
        p.restore();
        p.setPen(QPen(isPoster ? QColor(0, 0, 0, 18) : QColor(255, 255, 255, 28), 1.2));
        p.drawPath(clipPath);
    };

    const QColor fgPrimary = isPoster ? QColor(0x14, 0x18, 0x1f) : QColor(255, 255, 255, 244);
    const QColor fgSecondary = isPoster ? QColor(0x64, 0x70, 0x82) : QColor(255, 255, 255, 158);
    const QColor fgMuted = isPoster ? QColor(0x9a, 0xa2, 0xb1) : QColor(255, 255, 255, 92);

    int curY = 0;
    if (isPoster) {
        // 封面画报：大封面置顶，留白呼吸 + 正文 + 极简单行署名
        const QRectF coverRect(padX, 72, contentW, contentW);
        drawRoundedCover(coverRect, 18, true);
        curY = 72 + contentW + 64;
    } else {
        // 纯享暗调 / 哑光深墨：顶部纯留白直接放歌词，曲目信息稳收底部
        curY = 112;
    }

    for (const auto &cl : parsedLines) {
        p.setFont(lyricFont);
        p.setPen(fgPrimary);
        const QRect r = fmLyric.boundingRect(QRect(padX, curY, contentW, 2000), Qt::TextWordWrap, cl.text);
        p.drawText(QRect(padX, curY, contentW, r.height() + 8), Qt::AlignLeft | Qt::AlignTop | Qt::TextWordWrap, cl.text);
        curY += r.height();

        if (!cl.translation.isEmpty()) {
            curY += 10;
            p.setFont(transFont);
            p.setPen(fgSecondary);
            const QRect rt = fmTrans.boundingRect(QRect(padX, curY, contentW, 2000), Qt::TextWordWrap, cl.translation);
            p.drawText(QRect(padX, curY, contentW, rt.height() + 6), Qt::AlignLeft | Qt::AlignTop | Qt::TextWordWrap, cl.translation);
            curY += rt.height();
        }
        curY += isPoster ? 28 : 34;
    }

    if (isPoster) {
        // 极简单行底栏：歌名 — 歌手 | Beta Music
        const int footY = H - 104;
        const QString attribution = artistName.isEmpty()
            ? songName : (songName + QStringLiteral("  —  ") + artistName);
        p.setFont(titleFont);
        p.setPen(fgSecondary);
        const QString elidedAttr = QFontMetrics(titleFont).elidedText(attribution, Qt::ElideRight, contentW - 180);
        p.drawText(QRect(padX, footY, contentW - 180, 42), Qt::AlignLeft | Qt::AlignVCenter, elidedAttr);

        p.setFont(markFont);
        p.setPen(fgMuted);
        p.drawText(QRect(W - padX - 160, footY, 160, 42), Qt::AlignRight | Qt::AlignVCenter, QStringLiteral("Beta Music"));
    } else {
        // 底部左侧小封面 + 曲目信息，右侧极简水印（与 QML 预览 1:1 对齐）
        const int coverSz = isMinimal ? 78 : 88;
        const int footY = H - 88 - coverSz;
        int coverX = padX;
        if (isMinimal) {
            QPainterPath accentBar;
            accentBar.addRoundedRect(QRectF(padX, footY + (coverSz - 60) / 2.0, 8, 60), 4.0, 4.0);
            p.fillPath(accentBar, QColor(0xfa, 0x2d, 0x48));
            coverX = padX + 26;
        }
        drawRoundedCover(QRectF(coverX, footY, coverSz, coverSz), isMinimal ? 12 : 14, false);

        const int metaX = coverX + coverSz + 26;
        const int metaW = W - metaX - padX - 150;
        p.setFont(titleFont);
        p.setPen(fgPrimary);
        const QString elidedTitle = QFontMetrics(titleFont).elidedText(songName, Qt::ElideRight, metaW);
        p.drawText(QRect(metaX, footY + (coverSz / 2) - 34, metaW, 36), Qt::AlignLeft | Qt::AlignVCenter, elidedTitle);

        p.setFont(metaFont);
        p.setPen(fgSecondary);
        const QString elidedArtist = QFontMetrics(metaFont).elidedText(artistName, Qt::ElideRight, metaW);
        p.drawText(QRect(metaX, footY + (coverSz / 2) + 4, metaW, 30), Qt::AlignLeft | Qt::AlignVCenter, elidedArtist);

        p.setFont(markFont);
        p.setPen(fgMuted);
        p.drawText(QRect(W - padX - 140, footY, 140, coverSz), Qt::AlignRight | Qt::AlignVCenter, QStringLiteral("Beta Music"));
    }

    p.end();

    if (saveToFile) {
        QString safeName = songName;
        safeName.remove(QRegularExpression(QStringLiteral("[\\\\/:*?\"<>|]")));
        if (safeName.isEmpty()) safeName = QStringLiteral("lyric-card");
        const QString defaultDir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
        const QString defaultPath = QDir(defaultDir.isEmpty() ? QDir::homePath() : defaultDir)
                                        .filePath(safeName + QStringLiteral("-歌词卡片.png"));
        const QString savePath = QFileDialog::getSaveFileName(
            nullptr, QStringLiteral("保存歌词卡片"), defaultPath, QStringLiteral("PNG 图片 (*.png)"));
        if (savePath.isEmpty()) return false;
        if (!card.save(savePath, "PNG")) {
            show_toast(QStringLiteral("保存歌词卡片失败"));
            return false;
        }
        show_toast(QStringLiteral("歌词卡片已保存"));
        return true;
    }

    if (QClipboard *cb = QGuiApplication::clipboard()) {
        cb->setImage(card);
        show_toast(QStringLiteral("歌词卡片已复制到剪贴板，可直接粘贴分享"));
        return true;
    }
    show_toast(QStringLiteral("无法访问系统剪贴板"));
    return false;
}
