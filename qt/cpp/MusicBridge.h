#pragma once

#include <QObject>
#include <QJsonArray>
#include <QJsonObject>
#include <QImage>
#include <QMediaPlayer>
#include <QAudioOutput>
#include <QHash>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QProcess>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <QVariantList>
#include <QVariantMap>
#include <QRect>
#include <functional>

#include "JsonListModel.h"
#include "SpatialAudioPlayer.h"

class QWindow;
class QNetworkReply;

class SidecarNetworkAccessManager final : public QNetworkAccessManager
{
public:
    explicit SidecarNetworkAccessManager(QObject *parent = nullptr)
        : QNetworkAccessManager(parent) {}

    void setSidecarIdentity(quint16 neteasePort, quint16 qqPort, const QByteArray &token);
    void setSidecarCookies(const QByteArray &neteaseCookie, const QByteArray &qqCookie);

protected:
    QNetworkReply *createRequest(Operation operation, const QNetworkRequest &request,
                                 QIODevice *outgoingData = nullptr) override;

private:
    quint16 m_neteasePort = 0;
    quint16 m_qqPort = 0;
    QByteArray m_token;
    QByteArray m_neteaseCookie;
    QByteArray m_qqCookie;
};

// Native C++ replacement for the former PySide `bridge` context object.
// Property names deliberately remain identical, so the QML UI does not need a
// second rewrite while services migrate from Python to Qt/C++.
class MusicBridge final : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString songs READ songs NOTIFY songsChanged)
    Q_PROPERTY(QVariantMap currentSong READ currentSong NOTIFY currentSongChanged)
    Q_PROPERTY(QString lyrics READ lyrics NOTIFY lyricsChanged)
    Q_PROPERTY(int activeIndex READ activeIndex NOTIFY positionChanged)
    Q_PROPERTY(bool isPlaying READ isPlaying NOTIFY playingChanged)
    Q_PROPERTY(int positionMs READ positionMs NOTIFY positionChanged)
    Q_PROPERTY(int durationMs READ durationMs NOTIFY durationChanged)
    Q_PROPERTY(QString platform READ platform NOTIFY platformChanged)
    Q_PROPERTY(QString viewMode READ viewMode NOTIFY viewModeChanged)
    Q_PROPERTY(QVariantList fluidColors READ fluidColors NOTIFY fluidColorsChanged)
    Q_PROPERTY(bool fullLyrics READ fullLyrics NOTIFY fullLyricsChanged)
    Q_PROPERTY(bool windowFullscreen READ windowFullscreen NOTIFY windowFullscreenChanged)
    Q_PROPERTY(bool desktopLyricActive READ desktopLyricActive NOTIFY desktopLyricActiveChanged)
    Q_PROPERTY(QString repeatMode READ repeatMode NOTIFY repeatModeChanged)
    Q_PROPERTY(bool isShuffle READ isShuffle NOTIFY shuffleChanged)
    Q_PROPERTY(int volume READ volume NOTIFY volumeChanged)
    Q_PROPERTY(QString queueList READ queueList NOTIFY queueChanged)
    Q_PROPERTY(QString toastMessage READ toastMessage NOTIFY toastChanged)
    Q_PROPERTY(bool isQueueDrawerOpen READ isQueueDrawerOpen NOTIFY queueDrawerChanged)
    Q_PROPERTY(bool isLoginModalOpen READ isLoginModalOpen NOTIFY loginModalChanged)
    Q_PROPERTY(QVariantMap playlistDetail READ playlistDetail NOTIFY playlistDetailChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery NOTIFY searchQueryChanged)
    Q_PROPERTY(QStringList searchHistory READ searchHistory NOTIFY searchHistoryChanged)
    Q_PROPERTY(QVariantList searchArtists READ searchArtists NOTIFY searchExtrasChanged)
    Q_PROPERTY(QVariantList searchAlbums READ searchAlbums NOTIFY searchExtrasChanged)
    Q_PROPERTY(QVariantList searchPlaylists READ searchPlaylists NOTIFY searchExtrasChanged)
    Q_PROPERTY(QVariantMap settings READ settings NOTIFY settingsChanged)
    Q_PROPERTY(int lyricOffset READ lyricOffset WRITE set_lyric_offset NOTIFY lyricOffsetChanged)
    Q_PROPERTY(QString loginPlatform READ loginPlatform NOTIFY loginStateChanged)
    Q_PROPERTY(QString loginStatus READ loginStatus NOTIFY loginStateChanged)
    Q_PROPERTY(QString loginQrImage READ loginQrImage NOTIFY loginStateChanged)
    Q_PROPERTY(QVariantMap account READ account NOTIFY accountChanged)
    Q_PROPERTY(QVariantMap accounts READ accounts NOTIFY accountChanged)
    Q_PROPERTY(QString userPlaylists READ userPlaylists NOTIFY userPlaylistsChanged)
    Q_PROPERTY(QString localSongs READ localSongs NOTIFY localSongsChanged)
    Q_PROPERTY(QAbstractItemModel *songsModel READ songsModel CONSTANT)
    Q_PROPERTY(QAbstractItemModel *queueModel READ queueModel CONSTANT)
    Q_PROPERTY(QAbstractItemModel *lyricsModel READ lyricsModel CONSTANT)
    Q_PROPERTY(QAbstractItemModel *playlistsModel READ playlistsModel CONSTANT)
    Q_PROPERTY(QAbstractItemModel *homePlaylistsModel READ homePlaylistsModel CONSTANT)
    Q_PROPERTY(QAbstractItemModel *localSongsModel READ localSongsModel CONSTANT)
    Q_PROPERTY(QAbstractItemModel *playHistoryModel READ playHistoryModel CONSTANT)
    Q_PROPERTY(QVariantMap listeningStats READ listeningStats NOTIFY historyChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY mutedChanged)
    Q_PROPERTY(QString audioEffectMode READ audioEffectMode NOTIFY audioEffectChanged)
    Q_PROPERTY(int channelBalance READ channelBalance NOTIFY audioEffectChanged)
    Q_PROPERTY(bool eqEnabled READ eqEnabled NOTIFY audioEffectChanged)
    Q_PROPERTY(QString eqPreset READ eqPreset NOTIFY audioEffectChanged)
    Q_PROPERTY(QVariantList eqBands READ eqBands NOTIFY audioEffectChanged)
    Q_PROPERTY(int crossfadeMs READ crossfadeMs NOTIFY audioEffectChanged)
    Q_PROPERTY(QString themeMode READ themeMode NOTIFY themeChanged)
    Q_PROPERTY(bool darkMode READ darkMode NOTIFY themeChanged)
    Q_PROPERTY(QVariantMap themeColors READ themeColors NOTIFY themeChanged)
    Q_PROPERTY(QString currentAudioQuality READ currentAudioQuality NOTIFY currentAudioQualityChanged)

public:
    explicit MusicBridge(QObject *parent = nullptr);
    ~MusicBridge() override;
    void setWindow(QWindow *window);
    void setDesktopLyricWindow(QWindow *window);
    void ensureSidecarReadyOnWake();

    // 纯函数，公开以便单元测试直接调用（不依赖 QMediaPlayer/网络状态）。
    static QJsonArray parseLrc(const QString &text);
    static QJsonArray parseYrc(const QString &text);
    static QJsonArray parseQrc(const QString &text);
    static QString filterQqLyricLines(const QString &text);
    static int compareVersions(const QString &left, const QString &right);
    Q_INVOKABLE int lyric_index_at(int adjustedMilliseconds) const;

    QString songs() const;
    QVariantMap currentSong() const;
    QString lyrics() const;
    int activeIndex() const;
    bool isPlaying() const;
    int positionMs() const;
    int durationMs() const;
    QString platform() const;
    QString viewMode() const;
    QVariantList fluidColors() const;
    bool fullLyrics() const;
    bool windowFullscreen() const;
    bool desktopLyricActive() const;
    QString repeatMode() const;
    bool isShuffle() const;
    int volume() const;
    QString queueList() const;
    QString toastMessage() const;
    bool isQueueDrawerOpen() const;
    bool isLoginModalOpen() const;
    QVariantMap playlistDetail() const;
    QString searchQuery() const;
    QStringList searchHistory() const;
    QVariantList searchArtists() const;
    QVariantList searchAlbums() const;
    QVariantList searchPlaylists() const;
    QVariantMap settings() const;
    int lyricOffset() const { return m_lyricOffset; }
    QString loginPlatform() const;
    QString loginStatus() const;
    QString loginQrImage() const;
    QVariantMap account() const;
    QVariantMap accounts() const;
    QString userPlaylists() const;
    QString localSongs() const;
    QAbstractItemModel *songsModel() { return &m_songsModel; }
    QAbstractItemModel *queueModel() { return &m_queueModel; }
    QAbstractItemModel *lyricsModel() { return &m_lyricsModel; }
    QAbstractItemModel *playlistsModel() { return &m_playlistsModel; }
    QAbstractItemModel *homePlaylistsModel() { return &m_homePlaylistsModel; }
    QAbstractItemModel *localSongsModel() { return &m_localSongsModel; }
    QAbstractItemModel *playHistoryModel() { return &m_playHistoryModel; }
    QVariantMap listeningStats() const;
    bool busy() const { return m_busy; }
    QString lastError() const { return m_lastError; }
    bool muted() const { return m_muted; }
    bool sidecarReady() const { return m_sidecarReady; }

    Q_INVOKABLE void show_toast(const QString &message);
    Q_INVOKABLE void set_platform(const QString &platform);
    Q_INVOKABLE void load_home_recommendations();
    Q_INVOKABLE void load_browse(const QString &category = QStringLiteral("all"));
    Q_INVOKABLE void open_playlist(const QString &name, const QString &query, const QString &cover = {});
    Q_INVOKABLE void set_view_mode(const QString &mode);
    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE void open_artist_detail(const QString &artistId, const QString &name,
                                        const QString &cover = {}, const QString &source = {});
    Q_INVOKABLE void open_album_detail(const QString &albumId, const QString &name,
                                       const QString &artist = {}, const QString &cover = {},
                                       const QString &source = {});
    Q_INVOKABLE void open_search_playlist(int index);
    Q_INVOKABLE void add_search_history(const QString &query);
    Q_INVOKABLE void remove_search_history_item(const QString &query);
    Q_INVOKABLE void clear_search_history();
    Q_INVOKABLE void play(int index);
    Q_INVOKABLE void play_search_result(int index);
    Q_INVOKABLE void play_local(int index);
    Q_INVOKABLE void play_queue_index(int index);
    Q_INVOKABLE void remove_queue_index(int index);
    Q_INVOKABLE void clear_queue();
    Q_INVOKABLE void toggle_repeat();
    Q_INVOKABLE void toggle_shuffle();
    Q_INVOKABLE void cycle_play_mode();
    Q_INVOKABLE void set_volume(int volume);
    Q_INVOKABLE void toggle_mute();
    Q_INVOKABLE void set_setting(const QString &key, bool value);
    Q_INVOKABLE void set_setting_value(const QString &key, const QVariant &value);
    Q_INVOKABLE void set_audio_quality(const QString &quality);
    Q_INVOKABLE void set_audio_effect_mode(const QString &mode);
    Q_INVOKABLE void cycle_audio_effect_mode();
    Q_INVOKABLE void set_channel_balance(int balance);
    Q_INVOKABLE void set_eq_enabled(bool enabled);
    Q_INVOKABLE void set_eq_band(int index, double gainDb);
    Q_INVOKABLE void apply_eq_preset(const QString &presetId);
    Q_INVOKABLE void reset_eq();
    Q_INVOKABLE void set_crossfade_ms(int milliseconds);
    Q_INVOKABLE void set_theme_mode(const QString &mode);
    Q_INVOKABLE void toggle_theme();
    Q_INVOKABLE void play_history_index(int index);
    Q_INVOKABLE void play_top_song(int index);
    Q_INVOKABLE void clear_play_history();
    Q_INVOKABLE void clear_listening_stats();
    Q_INVOKABLE bool export_lyric_card(const QVariantList &lines, const QString &style, bool saveToFile);
    QString audioEffectMode() const;
    int channelBalance() const;
    bool eqEnabled() const;
    QString eqPreset() const;
    QVariantList eqBands() const;
    int crossfadeMs() const;
    QString themeMode() const;
    bool darkMode() const { return m_darkMode; }
    QVariantMap themeColors() const;
    QString currentAudioQuality() const { return m_currentAudioQuality; }
    Q_INVOKABLE void set_lyric_offset(int milliseconds);
    Q_INVOKABLE void nudge_lyric_offset(int deltaMs);
    Q_INVOKABLE void sync_lyric_line_to_now(int lineIndex);
    Q_INVOKABLE void set_qq_cookie(const QString &cookie);
    Q_INVOKABLE void toggle_queue_drawer();
    Q_INVOKABLE void toggle_login_modal();
    Q_INVOKABLE void begin_login(const QString &platform);
    Q_INVOKABLE void refresh_login_qr();
    Q_INVOKABLE void login_via_web(const QString &platform);
    Q_INVOKABLE void complete_web_login(const QString &platform, const QString &cookie);
    Q_INVOKABLE void open_user_playlist(int index);
    Q_INVOKABLE void refresh_user_playlists();
    Q_INVOKABLE void open_home_playlist(int index);
    Q_INVOKABLE void open_daily_playlist();
    Q_INVOKABLE void logout(const QString &platform);
    Q_INVOKABLE void toggle_like(const QString &songId);
    Q_INVOKABLE bool isFavorite(const QString &songId) const;
    Q_INVOKABLE void import_local_files();
    Q_INVOKABLE void import_local_folder();
    Q_INVOKABLE void import_local_paths(const QVariantList &urls);
    Q_INVOKABLE void remove_local_song(const QString &songId);
    Q_INVOKABLE void clear_cache();
    Q_INVOKABLE void check_for_updates();
    Q_INVOKABLE void apply_performance_preset();
    Q_INVOKABLE void toggle_play();
    Q_INVOKABLE void seek(int milliseconds);
    Q_INVOKABLE void next();
    Q_INVOKABLE void prev();
    Q_INVOKABLE void toggle_full_lyrics();
    Q_INVOKABLE void window_set_fullscreen(bool enabled);
    Q_INVOKABLE void window_toggle_fullscreen();
    Q_INVOKABLE void toggle_desktop_lyric();
    Q_INVOKABLE void set_desktop_lyric_locked(bool locked);
    Q_INVOKABLE void window_start_drag();
    Q_INVOKABLE void window_minimize();
    Q_INVOKABLE void window_maximize();
    Q_INVOKABLE void window_close();

signals:
    void songsChanged();
    void currentSongChanged();
    void lyricsChanged();
    void positionChanged(int milliseconds);
    void durationChanged(int milliseconds);
    void playingChanged(bool playing);
    void fullLyricsChanged(bool visible);
    void windowFullscreenChanged(bool fullscreen);
    void desktopLyricActiveChanged(bool active);
    void platformChanged(const QString &platform);
    void fluidColorsChanged();
    void viewModeChanged(const QString &mode);
    void favoritesChanged();
    void repeatModeChanged(const QString &mode);
    void shuffleChanged(bool shuffle);
    void volumeChanged(int volume);
    void queueChanged();
    void toastChanged(const QString &message);
    void searchQueryChanged(const QString &query);
    void searchHistoryChanged();
    void searchExtrasChanged();
    void queueDrawerChanged(bool open);
    void loginModalChanged(bool open);
    void playlistDetailChanged();
    void settingsChanged();
    void lyricOffsetChanged(int offset);
    void loginStateChanged();
    void accountChanged();
    void userPlaylistsChanged();
    void webLoginRequested(const QString &platform);
    void localSongsChanged();
    void busyChanged();
    void lastErrorChanged();
    void mutedChanged(bool muted);
    void audioEffectChanged();
    void themeChanged();
    void historyChanged();
    void currentAudioQualityChanged();

private:
    void checkForUpdates(bool silent);
    void requestHome();
    void requestNeteaseHomePlaylists();
    void requestSearch(const QString &query);
    void requestSearchExtras(const QString &query, quint64 contentSerial);
    void fetchNeteaseArtistPage(const QString &artistId, const QString &name,
                                int offset, const QJsonArray &accumulated, quint64 contentSerial);
    void fetchQqArtistPage(const QString &artistId, const QString &name,
                           int page, const QJsonArray &accumulated, quint64 contentSerial);
    void requestQqSearch(const QString &query);
    void requestQqHome();
    void requestFastHomeSongs();
    void requestQqPublicSearch(const QString &query);
    void handleQqSongs(const QByteArray &payload);
    void requestLyrics(const QJsonObject &song);
    void requestPlayUrl(const QJsonObject &song, bool autoplay, qint64 resumePositionMs = -1,
                        int startQualityIndex = 0);
    void startResolvedPlayback(const QJsonObject &song, const QString &mediaUrl,
                               bool autoplay, quint64 serial,
                               const QString &qualityLabel = {}, qint64 resumePositionMs = -1);
    void skipUnavailableTrack(const QString &reason);
    void prefetchNextPlayUrl();
    QString playCacheKey(const QJsonObject &song) const;
    void invalidatePlayUrlCache();
    void requestQqPlayUrl(const QJsonObject &song, bool autoplay, quint64 serial,
                          int qualityIndex = 0, qint64 resumePositionMs = -1);
    void requestQqCreatedPlaylists(const QString &uin, bool silent = false);
    void requestQqLikedPlaylist(const QString &uin, const QJsonArray &createdPlaylists, bool silent = false);
    void requestQqCollectedPlaylists(const QString &uin, const QJsonArray &createdPlaylists, bool silent = false);
    void requestPlayLevel(const QJsonObject &song, const QStringList &levels,
                          int levelIndex, bool autoplay, quint64 serial,
                          qint64 resumePositionMs = -1);
    void requestNeteaseFallbackSongUrl(const QJsonObject &song, bool autoplay, quint64 serial,
                                       qint64 resumePositionMs = -1);
    void attemptCrossPlatformFallback(const QJsonObject &song, bool autoplay, quint64 serial,
                                      qint64 resumePositionMs, const QString &fallbackReason);
    void resolveCrossPlatformCandidates(const QJsonObject &origSong, const QJsonArray &candidates,
                                        bool autoplay, quint64 serial, qint64 resumePositionMs,
                                        const QString &fallbackReason);
    void syncEqToPlayer();
    void refreshSystemTheme();
    void recordTrackPlay(const QJsonObject &song);
    void accumulateListeningTime(qint64 deltaMs);
    QImage loadCoverImageSync(const QString &coverUrl) const;
    void requestLoginQrKey();
    void requestLoginQrImage(const QString &key);
    void pollLoginQr();
    void completeNeteaseLogin(const QString &cookie);
    void requestNeteaseAccount(bool silent = false);
    void requestNeteaseVipInfo(const QString &userId);
    void requestNeteaseLikeList(const QString &userId);
    void requestQqLoginQr();
    void requestQqAccount(bool silent = false);
    void requestQqVipInfo();
    void requestQqLikedSongsSync(const QString &uin);
    void requestQqUserPlaylists(const QString &uin, bool silent = false);
    void refreshAllAccountsOnLaunch();
    void requestUserPlaylists(const QString &userId, bool silent = false);
    void requestPlaylistDetail(const QJsonObject &playlist);
    void requestQqPlaylistDetail(const QJsonObject &playlist);
    QString playlistCacheKey(const QJsonObject &playlist) const;
    qint64 restorePlaylistCache(const QJsonObject &playlist);
    void storePlaylistCache(const QJsonObject &playlist, const QJsonObject &detail,
                            const QJsonArray &songs);
    void requestCoverPalette(const QString &coverUrl);
    void computeFluidPalette(QImage image);
    void cacheCover(const QString &coverUrl);
    void cacheAvatar(const QString &avatarUrl, const QString &platform);
    void replaceCoverWithCachedFile(const QString &remoteUrl, const QString &localUrl);
    void replaceAvatarWithCachedFile(const QString &platform, const QString &remoteUrl, const QString &localUrl);
    void importLocalFiles(const QStringList &paths);
    void probeNextLocalMetadata();
    void applyLocalMetadata();
    void handleSongs(const QByteArray &payload, bool home);
    void handleNeteaseHomeSongs(const QByteArray &payload);
    void setHomePlaylists(QJsonArray playlists);
    void cacheCurrentHomeSongs();
    void prepareAudioOutput();
    void setSongs(QJsonArray songs);
    bool songIsFavorite(const QJsonObject &song) const;
    void applyFavoriteStates(QJsonArray &songs) const;
    void mergeSongsIntoFavorites(const QJsonArray &songs);
    void setCurrentIndex(int index, bool autoplay = true, bool resetFailureCount = true);
    void loadLegacyStorage();
    void saveLegacyStorage();
    void flushLegacyStorage();
    void ensureLocalApi();
    bool ensureSidecarAlive();
    void probeLocalApi(int attemptsRemaining, quint64 generation);
    void refreshSidecarCookies();
    QUrl localApiUrl(const QString &path, const QUrlQuery &query = {}) const;
    void saveSettings();
    void setBusy(bool busy);
    void setLastError(const QString &message);
    void persistLocalLibrary();
    void restoreLocalLibrary();
    void refreshPosition(qint64 position);
    static QString compactJson(const QJsonValue &value);
    static QString highResolutionCover(QString url, const QString &source);
    static QJsonObject qqPlaylistFromJson(const QJsonObject &item);
    static QJsonArray fallbackSongs();

    QPointer<QWindow> m_window;
    QPointer<QWindow> m_desktopLyricWindow;
    SidecarNetworkAccessManager m_network;
    SpatialAudioPlayer m_player;
    QMediaPlayer m_metaReader;
    QProcess m_localApi;
    QJsonArray m_songs;
    QJsonArray m_queue;
    QJsonArray m_lyrics;
    QJsonArray m_fluidColors;
    QJsonObject m_current;
    QJsonObject m_favorites;
    QJsonObject m_lyricOffsets;
    QJsonObject m_settings;
    QJsonObject m_playlistDetail;
    QJsonObject m_accounts;
    QJsonObject m_userPlaylistsByPlatform;
    QJsonObject m_homeSongsByPlatform;
    QJsonObject m_homePlaylistsByPlatform;
    QJsonArray m_userPlaylists;
    QJsonArray m_homePlaylists;
    QJsonArray m_localSongs;
    QJsonObject m_storageRoot;
    JsonListModel m_songsModel;
    JsonListModel m_queueModel;
    JsonListModel m_lyricsModel;
    JsonListModel m_playlistsModel;
    JsonListModel m_homePlaylistsModel;
    JsonListModel m_localSongsModel;
    JsonListModel m_playHistoryModel;
    QJsonArray m_playHistory;
    QJsonObject m_listeningStats;
    QSet<QString> m_pendingCoverDownloads;
    QSet<QString> m_pendingAvatarDownloads;
    QHash<QString, QJsonObject> m_playlistCache;
    QHash<QString, QString> m_playUrlCache;
    QHash<QString, QString> m_playQualityCache;
    QHash<QString, qint64> m_playUrlCachedAt;
    QString m_currentAudioQuality;
    QSet<QString> m_pendingPlayPrefetch;
    quint64 m_playCacheGeneration = 0;
    QString m_storagePath;
    QString m_cookie;
    QString m_qqCookie;
    QString m_loginQrKey;
    QString m_platform = QStringLiteral("netease");
    QString m_viewMode = QStringLiteral("discover");
    QString m_repeatMode = QStringLiteral("off");
    bool m_shuffle = false;
    QString m_searchQuery;
    QStringList m_searchHistory;
    QVariantList m_searchArtists;
    QVariantList m_searchAlbums;
    QVariantList m_searchPlaylists;
    QJsonArray m_searchPlaylistsJson;
    QStringList m_metaQueue;
    int m_metaSongIndex = -1;
    QString m_toast;
    QString m_loginPlatform = QStringLiteral("netease");
    QString m_loginStatus;
    QString m_loginQrImage;
    int m_currentIndex = -1;
    int m_volume = 80;
    int m_volumeBeforeMute = 80;
    quint64 m_playRequestSerial = 0;
    quint64 m_lyricRequestSerial = 0;
    quint64 m_playlistRequestSerial = 0;
    quint64 m_contentRequestSerial = 0;
    quint64 m_paletteRequestSerial = 0;
    QString m_activePlaylistKey;
    quint16 m_neteasePort = 0;
    quint16 m_qqPort = 0;
    QByteArray m_sidecarToken;
    QRect m_beforeFullscreenGeometry;
    bool m_beforeFullscreenMaximized = false;
    bool m_fullLyrics = false;
    bool m_fullscreen = false;
    bool m_desktopLyricActive = false;
    bool m_queueDrawerOpen = false;
    bool m_loginModalOpen = false;
    bool m_ownsLocalApi = false;
    bool m_busy = false;
    bool m_muted = false;
    bool m_sidecarReady = false;
    bool m_sidecarStarting = false;
    bool m_sidecarNeteaseLogged = false;
    bool m_sidecarQqLogged = false;
    bool m_shuttingDown = false;
    int m_sidecarRestartCount = 0;
    quint64 m_sidecarGeneration = 0;
    qint64 m_lastAccountRefreshMs = 0;
    bool m_hasPendingPlay = false;
    QJsonObject m_pendingPlaySong;
    bool m_pendingPlayAutoplay = true;
    qint64 m_pendingPlayResumeMs = -1;
    bool m_playRecoveryAttempted = false;
    int m_playFallbackQualityStep = 0;
    bool m_crossPlatformAttempted = false;
    bool m_usingCrossPlatformSource = false;
    quint64 m_historyRecordedSerial = 0;
    quint64 m_crossfadeTriggeredSerial = 0;
    qint64 m_lastListeningTickMs = 0;
    bool m_handlingPlaybackFailure = false;
    int m_consecutivePlaybackFailures = 0;
    bool m_darkMode = false;
    bool m_systemDark = false;
    QString m_lastError;
    QTimer m_loginTimer;
    QTimer m_storageSaveTimer;
    QTimer m_themePollTimer;
    bool m_storageDirty = false;
    int m_lyricOffset = 0;
};
