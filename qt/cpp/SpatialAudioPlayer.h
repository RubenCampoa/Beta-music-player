#pragma once

#include <QAudioDevice>
#include <QAudioFormat>
#include <QAudioOutput>
#include <QAudioSink>
#include <QIODevice>
#include <QMediaDevices>
#include <QMediaPlayer>
#include <QObject>
#include <QString>
#include <QThread>
#include <QTimer>
#include <QUrl>

#include <array>
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

class SpatialAudioPlayer : public QObject
{
    Q_OBJECT

public:
    enum class EffectMode : int {
        Stereo = 0,     // 原声双声道
        WideStereo = 1, // 宽广双声道
        Surround3D = 2, // 3D 环绕音
        Surround8D = 3  // 8D 动态环绕
    };

    explicit SpatialAudioPlayer(QObject *parent = nullptr);
    ~SpatialAudioPlayer() override;

    void setSource(const QUrl &url);
    void play();
    void pause();
    void stop();
    void setPosition(qint64 milliseconds);

    qint64 position() const;
    qint64 duration() const;
    QMediaPlayer::PlaybackState playbackState() const;

    void setVolume(float volume);
    void setMuted(bool muted);
    void setAudioDevice(const QAudioDevice &device);

    void setEffectMode(const QString &mode);
    QString effectMode() const;

    // -1.0 (全左声道) .. 0.0 (均衡) .. +1.0 (全右声道)
    void setChannelBalance(float balance);
    float channelBalance() const;

    // 10 段图形均衡器 (31, 62, 125, 250, 500, 1k, 2k, 4k, 8k, 16k Hz, 单位 dB: -12..+12)
    static constexpr int kEqBandCount = 10;
    void setEqEnabled(bool enabled);
    bool eqEnabled() const;
    void setEqBands(const std::array<float, kEqBandCount> &gainsDb);
    std::array<float, kEqBandCount> eqBands() const;

    // 淡入淡出时长 (0 = 关闭, 1000..8000 ms)
    void setCrossfadeMs(int milliseconds);
    int crossfadeMs() const;

    bool isUsingDspBackend() const { return !m_usingFallback.load(); }

signals:
    void positionChanged(qint64 position);
    void durationChanged(qint64 duration);
    void playbackStateChanged(QMediaPlayer::PlaybackState state);
    void mediaStatusChanged(QMediaPlayer::MediaStatus status);
    void errorOccurred(QMediaPlayer::Error error, const QString &errorString);

private:
    class DspPullDevice;
    class AudioOutputWorker;
    friend class DspPullDevice;
    friend class AudioOutputWorker;

    struct CombFilter {
        std::vector<float> buf;
        size_t idx = 0;
        float filterStore = 0.0f;
        float damp1 = 0.25f;
        float damp2 = 0.75f;
        float feedback = 0.72f;

        void init(size_t length);
        void reset();
        inline float process(float input);
    };

    struct AllpassFilter {
        std::vector<float> buf;
        size_t idx = 0;
        float feedback = 0.5f;

        void init(size_t length);
        void reset();
        inline float process(float input);
    };

    struct BiquadBand {
        float b0 = 1.0f, b1 = 0.0f, b2 = 0.0f;
        float a1 = 0.0f, a2 = 0.0f;
        float z1L = 0.0f, z2L = 0.0f;
        float z1R = 0.0f, z2R = 0.0f;
        bool active = false;

        void configurePeaking(float sampleRate, float freqHz, float q, float gainDb);
        void reset();
        inline void processStereo(float &l, float &r);
    };

    struct DspState {
        int sampleRate = 44100;
        // 10-band graphic EQ
        BiquadBand eq[kEqBandCount];
        uint32_t eqAppliedVersion = 0;
        // Smooth fade-in / crossfade envelope
        float fadeGain = 1.0f;
        float fadeStepPerSample = 0.0f;
        // Bass-safe crossover state
        float lpAlpha = 0.02f;
        float lowL = 0.0f;
        float lowR = 0.0f;
        // Early reflection & ITD ring buffer (stereo interleaved)
        std::vector<float> delayL;
        std::vector<float> delayR;
        size_t delayPos = 0;
        // Freeverb-style diffuse surround filters
        CombFilter combL[4];
        CombFilter combR[4];
        AllpassFilter apL[2];
        AllpassFilter apR[2];
        // 8D azimuth orbit & head-shadow LPF
        double orbitPhase = 0.0;
        float shadowL = 0.0f;
        float shadowR = 0.0f;
        // Smoothed control parameters to prevent clicks
        float smoothBalance = 0.0f;
        float smoothWideMix = 0.0f;
        float smoothSurroundMix = 0.0f;
        float smooth8dMix = 0.0f;

        void configure(int rate);
        void reset();
    };

    void stopWorker();
    void stopAudioSinkAsync();
    void startWorker(uint64_t generation, const QUrl &url);
    void workerLoop(uint64_t generation, const QUrl &url);
    void startSinkFromDecoder(uint64_t generation, int sampleRate, qint64 durationMs);
    void onSinkReadyOnMainThread(uint64_t generation, qint64 durationMs, bool started);
    void activateFallbackOnMainThread(uint64_t generation, const QUrl &url);
    void handleDspEndOfStream(uint64_t generation);
    void setPlaybackStateInternal(QMediaPlayer::PlaybackState state);
    qint64 readAudioFrames(char *data, qint64 maxSize, QAudioFormat::SampleFormat sampleFormat);
    void processDspBlock(float *interleaved, size_t frames);

    static EffectMode parseEffectMode(const QString &mode);
    static QString effectModeToString(EffectMode mode);

    // Fallback QMediaPlayer for codecs/streams not supported by Media Foundation
    QMediaPlayer m_fallbackPlayer;
    QAudioOutput m_fallbackAudio;
    std::atomic<bool> m_usingFallback{false};

    // Dedicated high-priority audio output thread so GUI layout/page switches
    // never block QAudioSink pull callbacks or cause audio stuttering.
    QMediaDevices m_mediaDevices;
    QThread m_audioThread;
    AudioOutputWorker *m_outputWorker = nullptr;
    QAudioDevice m_device;
    std::atomic<bool> m_sinkActive{false};
    QTimer m_positionTimer;

    QUrl m_sourceUrl;
    std::atomic<uint64_t> m_generation{0};
    std::atomic<bool> m_stopRequested{false};
    std::atomic<bool> m_desiredPlaying{false};
    std::atomic<bool> m_eofDecoded{false};
    std::atomic<bool> m_eosNotified{false};
    std::atomic<qint64> m_pendingSeekMs{-1};

    std::atomic<int> m_sampleRate{44100};
    std::atomic<qint64> m_durationMs{0};
    std::atomic<qint64> m_seekBaseMs{0};
    std::atomic<int64_t> m_playedFrames{0};
    std::atomic<float> m_volume{0.80f};
    std::atomic<bool> m_muted{false};
    std::atomic<int> m_effectMode{static_cast<int>(EffectMode::Stereo)};
    std::atomic<float> m_channelBalance{0.0f};
    std::atomic<bool> m_eqEnabled{false};
    std::array<std::atomic<float>, kEqBandCount> m_eqGainsDb;
    std::atomic<uint32_t> m_eqVersion{1};
    std::atomic<int> m_crossfadeMs{0};
    std::atomic<int> m_pendingFadeInMs{0};
    QMediaPlayer::PlaybackState m_state = QMediaPlayer::StoppedState;

    // PCM stereo float ring buffer (interleaved L, R)
    static constexpr size_t kRingCapacitySamples = 48000 * 2 * 2; // ~2.0s stereo buffer
    std::vector<float> m_ring;
    size_t m_ringRead = 0;
    size_t m_ringWrite = 0;
    size_t m_ringCount = 0;
    std::mutex m_ringMutex;
    std::condition_variable m_ringCv;

    // Owned exclusively by m_audioThread during playback
    std::vector<float> m_scratchFloat;
    DspState m_dsp;
    std::thread m_worker;
};
