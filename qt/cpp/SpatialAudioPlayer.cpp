#include "SpatialAudioPlayer.h"

#include <QFile>
#include <QMediaDevices>
#include <QMetaObject>

#include <algorithm>
#include <cmath>
#include <cstring>

#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mferror.h>
#include <wrl/client.h>
#endif

namespace {
constexpr float kPi = 3.14159265358979323846f;

void spatialTrace(const QByteArray &message)
{
    const QString path = qEnvironmentVariable("BETA_STARTUP_TRACE");
    if (path.isEmpty()) return;
    QFile file(path);
    if (file.open(QIODevice::WriteOnly | QIODevice::Append)) {
        file.write(message + '\n');
        file.flush();
    }
}

inline float softLimit(float x)
{
    if (x > 0.85f || x < -0.85f) {
        return std::tanh(x * 0.92f) / 0.92f;
    }
    return x;
}

inline float readFracDelay(const std::vector<float> &buf, size_t writePos, float delaySamples)
{
    const size_t size = buf.size();
    if (size == 0) return 0.0f;
    float pos = float(writePos) - delaySamples;
    while (pos < 0.0f) pos += float(size);
    const size_t i0 = size_t(pos) % size;
    const size_t i1 = (i0 + 1) % size;
    const float frac = pos - std::floor(pos);
    return buf[i0] + (buf[i1] - buf[i0]) * frac;
}
} // namespace

// ---------- Pull-mode QIODevice (lives on m_audioThread) ----------

class SpatialAudioPlayer::DspPullDevice : public QIODevice
{
public:
    DspPullDevice(SpatialAudioPlayer *owner, QAudioFormat::SampleFormat fmt, QObject *parent = nullptr)
        : QIODevice(parent), m_owner(owner), m_sampleFormat(fmt) {}

    qint64 readData(char *data, qint64 maxSize) override
    {
        return m_owner ? m_owner->readAudioFrames(data, maxSize, m_sampleFormat) : 0;
    }

    qint64 writeData(const char *, qint64) override { return 0; }

    qint64 bytesAvailable() const override
    {
        return 8192 + QIODevice::bytesAvailable();
    }

private:
    SpatialAudioPlayer *m_owner = nullptr;
    QAudioFormat::SampleFormat m_sampleFormat = QAudioFormat::Float;
};

// ---------- Dedicated High-Priority Audio Output Worker (lives on m_audioThread) ----------

class SpatialAudioPlayer::AudioOutputWorker : public QObject
{
public:
    explicit AudioOutputWorker(SpatialAudioPlayer *owner)
        : m_owner(owner) {}

    ~AudioOutputWorker() override
    {
        stopSink();
    }

    void startSink(uint64_t generation, int sampleRate, qint64 durationMs, const QAudioDevice &dev)
    {
        if (!m_owner || m_owner->m_generation.load() != generation || m_owner->m_usingFallback.load())
            return;

        m_owner->m_dsp.configure(sampleRate);

        QAudioFormat format;
        format.setSampleRate(sampleRate);
        format.setChannelCount(2);
        format.setSampleFormat(QAudioFormat::Float);

        QAudioDevice activeDev = dev.isNull() ? QMediaDevices::defaultAudioOutput() : dev;
        if (!activeDev.isFormatSupported(format)) {
            format.setSampleFormat(QAudioFormat::Int16);
            if (!activeDev.isFormatSupported(format)) {
                QMetaObject::invokeMethod(m_owner, [owner = m_owner, generation] {
                    owner->activateFallbackOnMainThread(generation, owner->m_sourceUrl);
                }, Qt::QueuedConnection);
                return;
            }
        }

        stopSink();
        m_device = activeDev;
        m_sampleRate = sampleRate;
        m_pullDevice = std::make_unique<DspPullDevice>(m_owner, format.sampleFormat(), this);
        m_pullDevice->open(QIODevice::ReadOnly);

        m_sink = std::make_unique<QAudioSink>(activeDev, format, this);
        // 160ms hardware buffer on a TimeCritical thread eliminates glitches
        // while keeping real-time surround/balance transitions snappy.
        m_sink->setBufferSize(format.bytesForDuration(160000));
        applyVolume();

        const bool shouldPlay = m_owner->m_desiredPlaying.load();
        if (shouldPlay) {
            m_sink->start(m_pullDevice.get());
            if (m_sink->error() != QAudio::NoError || m_sink->state() == QAudio::StoppedState) {
                spatialTrace(QByteArray("spatial:sink-start-failed err=")
                             + QByteArray::number(int(m_sink->error()))
                             + " state=" + QByteArray::number(int(m_sink->state())));
                stopSink();
                QMetaObject::invokeMethod(m_owner, [owner = m_owner, generation] {
                    owner->activateFallbackOnMainThread(generation, owner->m_sourceUrl);
                }, Qt::QueuedConnection);
                return;
            }
            spatialTrace(QByteArray("spatial:sink-started rate=") + QByteArray::number(sampleRate)
                         + " dev=" + activeDev.description().toUtf8());
        }
        m_owner->m_sinkActive.store(true);

        QMetaObject::invokeMethod(m_owner, [owner = m_owner, generation, durationMs, shouldPlay] {
            owner->onSinkReadyOnMainThread(generation, durationMs, shouldPlay);
        }, Qt::QueuedConnection);
    }

    void play()
    {
        if (!m_sink || !m_pullDevice) return;
        applyVolume();
        if (m_sink->state() == QAudio::SuspendedState) {
            m_sink->resume();
        } else if (m_sink->state() == QAudio::StoppedState) {
            m_sink->start(m_pullDevice.get());
        }
        if (m_sink->error() != QAudio::NoError || m_sink->state() == QAudio::StoppedState) {
            spatialTrace(QByteArray("spatial:sink-play-failed err=")
                         + QByteArray::number(int(m_sink->error())));
            const uint64_t gen = m_owner ? m_owner->m_generation.load() : 0;
            stopSink();
            if (m_owner) {
                QMetaObject::invokeMethod(m_owner, [owner = m_owner, gen] {
                    owner->activateFallbackOnMainThread(gen, owner->m_sourceUrl);
                }, Qt::QueuedConnection);
            }
        }
    }

    void pause()
    {
        if (m_sink && m_sink->state() == QAudio::ActiveState) {
            m_sink->suspend();
        }
    }

    void suspendForEos(uint64_t generation)
    {
        if (!m_owner || m_owner->m_generation.load() != generation) return;
        if (m_sink && m_sink->state() == QAudio::ActiveState) {
            m_sink->suspend();
        }
    }

    void stopSink()
    {
        if (m_sink) {
            m_sink->stop();
            m_sink.reset();
        }
        if (m_pullDevice) {
            m_pullDevice->close();
            m_pullDevice.reset();
        }
        if (m_owner) {
            m_owner->m_sinkActive.store(false);
            m_owner->m_dsp.reset();
        }
    }

    void resetDsp()
    {
        if (m_owner) m_owner->m_dsp.reset();
    }

    void applyVolume()
    {
        if (m_sink && m_owner) {
            m_sink->setVolume(m_owner->m_muted.load() ? 0.0f : m_owner->m_volume.load());
        }
    }

    void setDevice(const QAudioDevice &dev, uint64_t generation, qint64 durationMs)
    {
        if (dev.isNull() || dev == m_device) return;
        m_device = dev;
        if (m_sink && m_owner && !m_owner->m_usingFallback.load()) {
            startSink(generation, m_sampleRate, durationMs, dev);
        }
    }

private:
    SpatialAudioPlayer *m_owner = nullptr;
    QAudioDevice m_device;
    int m_sampleRate = 44100;
    std::unique_ptr<QAudioSink> m_sink;
    std::unique_ptr<DspPullDevice> m_pullDevice;
};

// ---------- Reverb / Filter Helpers ----------

void SpatialAudioPlayer::CombFilter::init(size_t length)
{
    buf.assign(std::max<size_t>(16, length), 0.0f);
    idx = 0;
    filterStore = 0.0f;
}

void SpatialAudioPlayer::CombFilter::reset()
{
    std::fill(buf.begin(), buf.end(), 0.0f);
    idx = 0;
    filterStore = 0.0f;
}

inline float SpatialAudioPlayer::CombFilter::process(float input)
{
    const float output = buf[idx];
    filterStore = output * damp2 + filterStore * damp1;
    buf[idx] = input + filterStore * feedback;
    if (++idx >= buf.size()) idx = 0;
    return output;
}

void SpatialAudioPlayer::AllpassFilter::init(size_t length)
{
    buf.assign(std::max<size_t>(16, length), 0.0f);
    idx = 0;
}

void SpatialAudioPlayer::AllpassFilter::reset()
{
    std::fill(buf.begin(), buf.end(), 0.0f);
    idx = 0;
}

inline float SpatialAudioPlayer::AllpassFilter::process(float input)
{
    const float bufOut = buf[idx];
    const float output = -input + bufOut;
    buf[idx] = input + bufOut * feedback;
    if (++idx >= buf.size()) idx = 0;
    return output;
}

void SpatialAudioPlayer::BiquadBand::configurePeaking(float sampleRate, float freqHz, float q, float gainDb)
{
    const float clampedGain = std::clamp(gainDb, -12.0f, 12.0f);
    if (std::abs(clampedGain) < 0.05f || sampleRate < 8000.0f) {
        b0 = 1.0f; b1 = 0.0f; b2 = 0.0f;
        a1 = 0.0f; a2 = 0.0f;
        active = false;
        return;
    }
    const float clampedFreq = std::clamp(freqHz, 20.0f, sampleRate * 0.45f);
    const float A = std::pow(10.0f, clampedGain / 40.0f);
    const float w0 = 2.0f * kPi * clampedFreq / sampleRate;
    const float cosW = std::cos(w0);
    const float alpha = std::sin(w0) / (2.0f * q);

    const float a0 = 1.0f + alpha / A;
    const float invA0 = 1.0f / a0;
    b0 = (1.0f + alpha * A) * invA0;
    b1 = (-2.0f * cosW) * invA0;
    b2 = (1.0f - alpha * A) * invA0;
    a1 = (-2.0f * cosW) * invA0;
    a2 = (1.0f - alpha / A) * invA0;
    active = true;
}

void SpatialAudioPlayer::BiquadBand::reset()
{
    z1L = z2L = z1R = z2R = 0.0f;
}

inline void SpatialAudioPlayer::BiquadBand::processStereo(float &l, float &r)
{
    if (!active) return;
    const float outL = b0 * l + z1L;
    z1L = b1 * l - a1 * outL + z2L;
    z2L = b2 * l - a2 * outL;
    if (std::abs(z1L) < 1e-20f) z1L = 0.0f;
    if (std::abs(z2L) < 1e-20f) z2L = 0.0f;
    l = outL;

    const float outR = b0 * r + z1R;
    z1R = b1 * r - a1 * outR + z2R;
    z2R = b2 * r - a2 * outR;
    if (std::abs(z1R) < 1e-20f) z1R = 0.0f;
    if (std::abs(z2R) < 1e-20f) z2R = 0.0f;
    r = outR;
}

void SpatialAudioPlayer::DspState::configure(int rate)
{
    sampleRate = std::max(8000, rate);
    const float scale = float(sampleRate) / 44100.0f;
    // 1-pole low-pass cutoff at 140 Hz for bass-mono anchor
    const float rc = 1.0f / (2.0f * kPi * 140.0f);
    const float dt = 1.0f / float(sampleRate);
    lpAlpha = dt / (rc + dt);

    // 80ms stereo delay line for Haas / early reflections / ITD
    const size_t delayLen = std::max<size_t>(256, size_t(sampleRate * 0.080f));
    delayL.assign(delayLen, 0.0f);
    delayR.assign(delayLen, 0.0f);
    delayPos = 0;

    // Prime-length Schroeder comb & allpass filters (decorrelated L/R)
    static constexpr size_t kCombBase[4] = {1116, 1188, 1277, 1356};
    static constexpr size_t kApBase[2] = {225, 341};
    for (int i = 0; i < 4; ++i) {
        combL[i].init(size_t(kCombBase[i] * scale));
        combR[i].init(size_t((kCombBase[i] + 23) * scale));
        combL[i].feedback = 0.72f;
        combR[i].feedback = 0.72f;
        combL[i].damp1 = 0.28f;
        combL[i].damp2 = 0.72f;
        combR[i].damp1 = 0.28f;
        combR[i].damp2 = 0.72f;
    }
    for (int i = 0; i < 2; ++i) {
        apL[i].init(size_t(kApBase[i] * scale));
        apR[i].init(size_t((kApBase[i] + 23) * scale));
    }
    eqAppliedVersion = 0;
    reset();
}

void SpatialAudioPlayer::DspState::reset()
{
    lowL = 0.0f;
    lowR = 0.0f;
    shadowL = 0.0f;
    shadowR = 0.0f;
    fadeGain = 1.0f;
    fadeStepPerSample = 0.0f;
    for (int b = 0; b < kEqBandCount; ++b) {
        eq[b].reset();
    }
    std::fill(delayL.begin(), delayL.end(), 0.0f);
    std::fill(delayR.begin(), delayR.end(), 0.0f);
    delayPos = 0;
    for (int i = 0; i < 4; ++i) {
        combL[i].reset();
        combR[i].reset();
    }
    for (int i = 0; i < 2; ++i) {
        apL[i].reset();
        apR[i].reset();
    }
}

// ---------- SpatialAudioPlayer Lifecycle ----------

SpatialAudioPlayer::SpatialAudioPlayer(QObject *parent)
    : QObject(parent)
    , m_ring(kRingCapacitySamples, 0.0f)
{
    for (auto &g : m_eqGainsDb) g.store(0.0f);
    m_device = QMediaDevices::defaultAudioOutput();
    m_fallbackPlayer.setAudioOutput(&m_fallbackAudio);
    m_fallbackAudio.setVolume(m_volume.load());
    m_fallbackAudio.setMuted(m_muted.load());
    m_dsp.configure(44100);

    m_outputWorker = new AudioOutputWorker(this);
    m_outputWorker->moveToThread(&m_audioThread);
    m_audioThread.start(QThread::TimeCriticalPriority);

    connect(&m_mediaDevices, &QMediaDevices::audioOutputsChanged, this, [this] {
        const QAudioDevice defaultDev = QMediaDevices::defaultAudioOutput();
        if (!defaultDev.isNull() && defaultDev != m_device) {
            spatialTrace(QByteArray("spatial:device-changed=") + defaultDev.description().toUtf8());
            setAudioDevice(defaultDev);
        }
    });

    m_positionTimer.setInterval(40);
    connect(&m_positionTimer, &QTimer::timeout, this, [this] {
        if (!m_usingFallback.load() && m_state == QMediaPlayer::PlayingState) {
            emit positionChanged(position());
        }
    });

    connect(&m_fallbackPlayer, &QMediaPlayer::positionChanged, this, [this](qint64 pos) {
        if (m_usingFallback.load()) emit positionChanged(pos);
    });
    connect(&m_fallbackPlayer, &QMediaPlayer::durationChanged, this, [this](qint64 dur) {
        if (m_usingFallback.load()) emit durationChanged(dur);
    });
    connect(&m_fallbackPlayer, &QMediaPlayer::playbackStateChanged, this,
            [this](QMediaPlayer::PlaybackState state) {
        if (m_usingFallback.load()) {
            m_state = state;
            emit playbackStateChanged(state);
        }
    });
    connect(&m_fallbackPlayer, &QMediaPlayer::mediaStatusChanged, this,
            [this](QMediaPlayer::MediaStatus status) {
        if (m_usingFallback.load()) emit mediaStatusChanged(status);
    });
    connect(&m_fallbackPlayer, &QMediaPlayer::errorOccurred, this,
            [this](QMediaPlayer::Error err, const QString &msg) {
        if (m_usingFallback.load()) emit errorOccurred(err, msg);
    });
}

SpatialAudioPlayer::~SpatialAudioPlayer()
{
    spatialTrace("spatial:~begin");
    ++m_generation;
    m_desiredPlaying.store(false);
    m_positionTimer.stop();
    stopWorker();
    m_fallbackPlayer.stop();
    if (m_outputWorker && m_audioThread.isRunning()) {
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker] {
            w->stopSink();
        }, Qt::BlockingQueuedConnection);
    }
    m_audioThread.quit();
    m_audioThread.wait();
    delete m_outputWorker;
    m_outputWorker = nullptr;
    spatialTrace("spatial:~end");
}

SpatialAudioPlayer::EffectMode SpatialAudioPlayer::parseEffectMode(const QString &mode)
{
    const QString key = mode.trimmed().toLower();
    if (key == QStringLiteral("wide") || key == QStringLiteral("dual") || key == QStringLiteral("binaural"))
        return EffectMode::WideStereo;
    if (key == QStringLiteral("surround") || key == QStringLiteral("3d"))
        return EffectMode::Surround3D;
    if (key == QStringLiteral("surround8d") || key == QStringLiteral("8d"))
        return EffectMode::Surround8D;
    return EffectMode::Stereo;
}

QString SpatialAudioPlayer::effectModeToString(EffectMode mode)
{
    switch (mode) {
    case EffectMode::WideStereo: return QStringLiteral("wide");
    case EffectMode::Surround3D: return QStringLiteral("surround");
    case EffectMode::Surround8D: return QStringLiteral("surround8d");
    case EffectMode::Stereo:
    default: return QStringLiteral("stereo");
    }
}

void SpatialAudioPlayer::setEffectMode(const QString &mode)
{
    m_effectMode.store(static_cast<int>(parseEffectMode(mode)));
}

QString SpatialAudioPlayer::effectMode() const
{
    return effectModeToString(static_cast<EffectMode>(m_effectMode.load()));
}

void SpatialAudioPlayer::setChannelBalance(float balance)
{
    m_channelBalance.store(std::clamp(balance, -1.0f, 1.0f));
}

float SpatialAudioPlayer::channelBalance() const
{
    return m_channelBalance.load();
}

void SpatialAudioPlayer::setEqEnabled(bool enabled)
{
    m_eqEnabled.store(enabled);
    m_eqVersion.fetch_add(1);
}

bool SpatialAudioPlayer::eqEnabled() const
{
    return m_eqEnabled.load();
}

void SpatialAudioPlayer::setEqBands(const std::array<float, kEqBandCount> &gainsDb)
{
    for (int i = 0; i < kEqBandCount; ++i) {
        m_eqGainsDb[i].store(std::clamp(gainsDb[i], -12.0f, 12.0f));
    }
    m_eqVersion.fetch_add(1);
}

std::array<float, SpatialAudioPlayer::kEqBandCount> SpatialAudioPlayer::eqBands() const
{
    std::array<float, kEqBandCount> result{};
    for (int i = 0; i < kEqBandCount; ++i) {
        result[i] = m_eqGainsDb[i].load();
    }
    return result;
}

void SpatialAudioPlayer::setCrossfadeMs(int milliseconds)
{
    m_crossfadeMs.store(std::clamp(milliseconds, 0, 8000));
}

int SpatialAudioPlayer::crossfadeMs() const
{
    return m_crossfadeMs.load();
}

void SpatialAudioPlayer::setAudioDevice(const QAudioDevice &device)
{
    if (device.isNull() || m_device == device) return;
    m_device = device;
    m_fallbackAudio.setDevice(device);
    if (m_outputWorker && !m_usingFallback.load()) {
        const uint64_t gen = m_generation.load();
        const qint64 dur = m_durationMs.load();
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker, device, gen, dur] {
            w->setDevice(device, gen, dur);
        }, Qt::QueuedConnection);
    }
}

void SpatialAudioPlayer::setVolume(float volume)
{
    const float clamped = std::clamp(volume, 0.0f, 1.0f);
    m_volume.store(clamped);
    m_fallbackAudio.setVolume(clamped);
    if (m_outputWorker) {
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker] {
            w->applyVolume();
        }, Qt::QueuedConnection);
    }
}

void SpatialAudioPlayer::setMuted(bool muted)
{
    m_muted.store(muted);
    m_fallbackAudio.setMuted(muted);
    if (m_outputWorker) {
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker] {
            w->applyVolume();
        }, Qt::QueuedConnection);
    }
}

void SpatialAudioPlayer::stopWorker()
{
    m_stopRequested.store(true);
    m_ringCv.notify_all();
    if (m_worker.joinable()) {
        m_worker.join();
    }
    m_stopRequested.store(false);
}

void SpatialAudioPlayer::stopAudioSinkAsync()
{
    m_positionTimer.stop();
    m_sinkActive.store(false);
    if (m_outputWorker) {
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker] {
            w->stopSink();
        }, Qt::QueuedConnection);
    }
}

void SpatialAudioPlayer::setSource(const QUrl &url)
{
    const uint64_t gen = ++m_generation;
    stopWorker();
    stopAudioSinkAsync();
    m_fallbackPlayer.stop();
    m_fallbackPlayer.setSource(QUrl());

    {
        std::lock_guard<std::mutex> lock(m_ringMutex);
        m_ringRead = 0;
        m_ringWrite = 0;
        m_ringCount = 0;
    }

    m_sourceUrl = url;
    m_usingFallback.store(false);
    m_desiredPlaying.store(false);
    m_eofDecoded.store(false);
    m_eosNotified.store(false);
    m_pendingSeekMs.store(-1);
    m_durationMs.store(0);
    m_seekBaseMs.store(0);
    m_playedFrames.store(0);
    const int cf = m_crossfadeMs.load();
    m_pendingFadeInMs.store(cf > 0 ? std::clamp(cf / 2, 260, 2200) : 70);
    setPlaybackStateInternal(QMediaPlayer::StoppedState);

    if (url.isEmpty()) return;

#ifdef Q_OS_WIN
    startWorker(gen, url);
#else
    activateFallbackOnMainThread(gen, url);
#endif
}

void SpatialAudioPlayer::play()
{
    if (m_sourceUrl.isEmpty()) return;
    m_desiredPlaying.store(true);

    if (m_usingFallback.load()) {
        m_fallbackPlayer.play();
        return;
    }

    if (m_eofDecoded.load() && m_eosNotified.load()) {
        setPosition(0);
    }

    if (m_sinkActive.load() && m_outputWorker) {
        if (m_state == QMediaPlayer::PausedState) {
            m_pendingFadeInMs.store(65);
        }
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker] {
            w->play();
        }, Qt::QueuedConnection);
        m_positionTimer.start();
        setPlaybackStateInternal(QMediaPlayer::PlayingState);
    } else if (!m_worker.joinable()) {
        const uint64_t gen = ++m_generation;
        m_eofDecoded.store(false);
        m_eosNotified.store(false);
        startWorker(gen, m_sourceUrl);
    }
}

void SpatialAudioPlayer::pause()
{
    m_desiredPlaying.store(false);
    if (m_usingFallback.load()) {
        m_fallbackPlayer.pause();
        return;
    }
    if (m_outputWorker) {
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker] {
            w->pause();
        }, Qt::QueuedConnection);
    }
    m_positionTimer.stop();
    if (m_state != QMediaPlayer::StoppedState) {
        setPlaybackStateInternal(QMediaPlayer::PausedState);
    }
}

void SpatialAudioPlayer::stop()
{
    ++m_generation;
    m_desiredPlaying.store(false);
    stopWorker();
    stopAudioSinkAsync();
    m_fallbackPlayer.stop();
    m_usingFallback.store(false);
    {
        std::lock_guard<std::mutex> lock(m_ringMutex);
        m_ringRead = 0;
        m_ringWrite = 0;
        m_ringCount = 0;
    }
    m_seekBaseMs.store(0);
    m_playedFrames.store(0);
    m_eofDecoded.store(false);
    m_eosNotified.store(false);
    setPlaybackStateInternal(QMediaPlayer::StoppedState);
}

void SpatialAudioPlayer::setPosition(qint64 milliseconds)
{
    const qint64 clamped = std::max<qint64>(0, milliseconds);
    if (m_usingFallback.load()) {
        m_fallbackPlayer.setPosition(clamped);
        return;
    }

    m_seekBaseMs.store(clamped);
    m_playedFrames.store(0);
    m_eofDecoded.store(false);
    m_eosNotified.store(false);
    m_pendingSeekMs.store(clamped);
    {
        std::lock_guard<std::mutex> lock(m_ringMutex);
        m_ringRead = 0;
        m_ringWrite = 0;
        m_ringCount = 0;
    }
    if (m_outputWorker) {
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker] {
            w->resetDsp();
        }, Qt::QueuedConnection);
    }
    m_ringCv.notify_all();
    emit positionChanged(clamped);
}

qint64 SpatialAudioPlayer::position() const
{
    if (m_usingFallback.load()) return m_fallbackPlayer.position();
    const int rate = std::max(1, m_sampleRate.load());
    const qint64 elapsed = (m_playedFrames.load() * 1000LL) / rate;
    const qint64 pos = m_seekBaseMs.load() + elapsed;
    const qint64 dur = m_durationMs.load();
    return dur > 0 ? std::min(pos, dur) : pos;
}

qint64 SpatialAudioPlayer::duration() const
{
    if (m_usingFallback.load()) return m_fallbackPlayer.duration();
    return m_durationMs.load();
}

QMediaPlayer::PlaybackState SpatialAudioPlayer::playbackState() const
{
    if (m_usingFallback.load()) return m_fallbackPlayer.playbackState();
    return m_state;
}

void SpatialAudioPlayer::setPlaybackStateInternal(QMediaPlayer::PlaybackState state)
{
    if (m_state == state) return;
    m_state = state;
    emit playbackStateChanged(state);
}

// ---------- Worker Thread (Windows Media Foundation Decoder) ----------

void SpatialAudioPlayer::startWorker(uint64_t generation, const QUrl &url)
{
    m_stopRequested.store(false);
    m_worker = std::thread([this, generation, url] {
        workerLoop(generation, url);
    });
}

void SpatialAudioPlayer::workerLoop(uint64_t generation, const QUrl &url)
{
#ifdef Q_OS_WIN
    using Microsoft::WRL::ComPtr;

    const HRESULT hrCom = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const bool comOwned = SUCCEEDED(hrCom);
    const HRESULT hrMf = MFStartup(MF_VERSION, MFSTARTUP_LITE);
    if (FAILED(hrMf)) {
        if (comOwned) CoUninitialize();
        QMetaObject::invokeMethod(this, [this, generation, url] {
            activateFallbackOnMainThread(generation, url);
        }, Qt::QueuedConnection);
        return;
    }

    auto cleanup = [&] {
        MFShutdown();
        if (comOwned) CoUninitialize();
    };

    const QString sourceStr = url.isLocalFile() ? url.toLocalFile() : url.toString();
    const std::wstring wideSource = sourceStr.toStdWString();

    ComPtr<IMFAttributes> attrs;
    MFCreateAttributes(&attrs, 2);
    if (attrs) {
        attrs->SetUINT32(MF_LOW_LATENCY, TRUE);
    }

    ComPtr<IMFSourceReader> reader;
    HRESULT hr = MFCreateSourceReaderFromURL(wideSource.c_str(), attrs.Get(), &reader);
    if (FAILED(hr) || !reader) {
        spatialTrace(QByteArray("spatial:mf-open-failed hr=0x") + QByteArray::number(quint32(hr), 16));
        cleanup();
        if (!m_stopRequested.load() && m_generation.load() == generation) {
            QMetaObject::invokeMethod(this, [this, generation, url] {
                activateFallbackOnMainThread(generation, url);
            }, Qt::QueuedConnection);
        }
        return;
    }
    spatialTrace("spatial:mf-open-ok");

    reader->SetStreamSelection(DWORD(MF_SOURCE_READER_ALL_STREAMS), FALSE);
    hr = reader->SetStreamSelection(DWORD(MF_SOURCE_READER_FIRST_AUDIO_STREAM), TRUE);
    if (FAILED(hr)) {
        cleanup();
        if (!m_stopRequested.load() && m_generation.load() == generation) {
            QMetaObject::invokeMethod(this, [this, generation, url] {
                activateFallbackOnMainThread(generation, url);
            }, Qt::QueuedConnection);
        }
        return;
    }

    // Query native sample rate & duration
    UINT32 nativeRate = 44100;
    {
        ComPtr<IMFMediaType> nativeType;
        if (SUCCEEDED(reader->GetNativeMediaType(DWORD(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0, &nativeType)) && nativeType) {
            UINT32 sr = 0;
            if (SUCCEEDED(nativeType->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &sr)) && sr >= 8000 && sr <= 192000) {
                nativeRate = sr;
            }
        }
    }

    qint64 durationMs = 0;
    {
        PROPVARIANT var;
        PropVariantInit(&var);
        if (SUCCEEDED(reader->GetPresentationAttribute(DWORD(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION, &var))) {
            LONGLONG hns = 0;
            if (var.vt == VT_UI8) hns = LONGLONG(var.uhVal.QuadPart);
            else if (var.vt == VT_I8) hns = var.hVal.QuadPart;
            if (hns > 0) {
                durationMs = hns / 10000LL;
            }
        }
        PropVariantClear(&var);
    }

    // Request 32-bit IEEE float stereo PCM
    ComPtr<IMFMediaType> pcmType;
    MFCreateMediaType(&pcmType);
    pcmType->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    pcmType->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_Float);
    pcmType->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 2);
    pcmType->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 32);
    pcmType->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, nativeRate);
    hr = reader->SetCurrentMediaType(DWORD(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr, pcmType.Get());
    if (FAILED(hr)) {
        pcmType.Reset();
        MFCreateMediaType(&pcmType);
        pcmType->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
        pcmType->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_Float);
        pcmType->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 2);
        hr = reader->SetCurrentMediaType(DWORD(MF_SOURCE_READER_FIRST_AUDIO_STREAM), nullptr, pcmType.Get());
    }
    if (FAILED(hr)) {
        cleanup();
        if (!m_stopRequested.load() && m_generation.load() == generation) {
            QMetaObject::invokeMethod(this, [this, generation, url] {
                activateFallbackOnMainThread(generation, url);
            }, Qt::QueuedConnection);
        }
        return;
    }

    ComPtr<IMFMediaType> actualType;
    UINT32 actualRate = nativeRate;
    UINT32 actualChannels = 2;
    if (SUCCEEDED(reader->GetCurrentMediaType(DWORD(MF_SOURCE_READER_FIRST_AUDIO_STREAM), &actualType)) && actualType) {
        UINT32 sr = 0, ch = 0;
        if (SUCCEEDED(actualType->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &sr)) && sr >= 8000)
            actualRate = sr;
        if (SUCCEEDED(actualType->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &ch)) && ch >= 1)
            actualChannels = ch;
    }

    if (actualChannels != 2 && actualChannels != 1) {
        cleanup();
        if (!m_stopRequested.load() && m_generation.load() == generation) {
            QMetaObject::invokeMethod(this, [this, generation, url] {
                activateFallbackOnMainThread(generation, url);
            }, Qt::QueuedConnection);
        }
        return;
    }

    m_sampleRate.store(int(actualRate));
    m_durationMs.store(durationMs);

    if (!m_stopRequested.load() && m_generation.load() == generation) {
        startSinkFromDecoder(generation, int(actualRate), durationMs);
    }

    // Decode loop
    std::vector<float> stereoTemp;
    bool needClockSync = true;
    bool decodedAnyAudio = false;
    while (!m_stopRequested.load() && m_generation.load() == generation) {
        const qint64 seekTarget = m_pendingSeekMs.exchange(-1);
        if (seekTarget >= 0) {
            PROPVARIANT var;
            PropVariantInit(&var);
            var.vt = VT_I8;
            var.hVal.QuadPart = seekTarget * 10000LL;
            reader->SetCurrentPosition(GUID_NULL, var);
            PropVariantClear(&var);
            m_eofDecoded.store(false);
            m_eosNotified.store(false);
            needClockSync = true;
        }

        {
            std::unique_lock<std::mutex> lock(m_ringMutex);
            m_ringCv.wait(lock, [&] {
                return m_stopRequested.load()
                    || m_generation.load() != generation
                    || m_pendingSeekMs.load() >= 0
                    || m_ringCount < (kRingCapacitySamples * 3) / 4;
            });
        }
        if (m_stopRequested.load() || m_generation.load() != generation) break;
        if (m_pendingSeekMs.load() >= 0) continue;

        if (m_eofDecoded.load()) {
            std::unique_lock<std::mutex> lock(m_ringMutex);
            m_ringCv.wait_for(lock, std::chrono::milliseconds(80), [&] {
                return m_stopRequested.load()
                    || m_generation.load() != generation
                    || m_pendingSeekMs.load() >= 0;
            });
            continue;
        }

        DWORD streamFlags = 0;
        LONGLONG timestamp = 0;
        ComPtr<IMFSample> sample;
        hr = reader->ReadSample(DWORD(MF_SOURCE_READER_FIRST_AUDIO_STREAM), 0, nullptr,
                                &streamFlags, &timestamp, &sample);
        if (FAILED(hr)) {
            spatialTrace(QByteArray("spatial:read-failed hr=0x") + QByteArray::number(quint32(hr), 16)
                         + " decoded=" + (decodedAnyAudio ? "1" : "0"));
            if (!decodedAnyAudio) {
                cleanup();
                if (!m_stopRequested.load() && m_generation.load() == generation) {
                    QMetaObject::invokeMethod(this, [this, generation, url] {
                        activateFallbackOnMainThread(generation, url);
                    }, Qt::QueuedConnection);
                }
                return;
            }
            m_eofDecoded.store(true);
            continue;
        }
        if (streamFlags & MF_SOURCE_READERF_ENDOFSTREAM) {
            if (!decodedAnyAudio) {
                spatialTrace("spatial:eof-before-audio-fallback");
                cleanup();
                if (!m_stopRequested.load() && m_generation.load() == generation) {
                    QMetaObject::invokeMethod(this, [this, generation, url] {
                        activateFallbackOnMainThread(generation, url);
                    }, Qt::QueuedConnection);
                }
                return;
            }
            m_eofDecoded.store(true);
            continue;
        }
        if (!sample) continue;
        decodedAnyAudio = true;

        // 将播放时钟与 Media Foundation 实际解码时间戳对齐，消除 VBR MP3 / AAC / HTTP 拖动后的长期漂移。
        if (timestamp >= 0) {
            const qint64 sampleMs = timestamp / 10000LL;
            size_t bufferedSamples = 0;
            {
                std::lock_guard<std::mutex> lock(m_ringMutex);
                bufferedSamples = m_ringCount;
            }
            const qint64 bufferedMs = (qint64(bufferedSamples / 2) * 1000LL) / std::max<UINT32>(1, actualRate);
            const qint64 actualPlayingMs = std::max<qint64>(0, sampleMs - bufferedMs);
            const qint64 currentReportedMs = position();
            if (needClockSync || std::abs(actualPlayingMs - currentReportedMs) > 350) {
                m_seekBaseMs.store(actualPlayingMs);
                m_playedFrames.store(0);
                needClockSync = false;
            }
        }

        ComPtr<IMFMediaBuffer> buffer;
        if (FAILED(sample->ConvertToContiguousBuffer(&buffer)) || !buffer) continue;

        BYTE *rawBytes = nullptr;
        DWORD rawLength = 0;
        if (FAILED(buffer->Lock(&rawBytes, nullptr, &rawLength)) || !rawBytes || rawLength == 0)
            continue;

        const size_t floatCount = rawLength / sizeof(float);
        const float *srcFloats = reinterpret_cast<const float *>(rawBytes);

        const float *pushPtr = srcFloats;
        size_t pushSamples = floatCount;
        if (actualChannels == 1) {
            stereoTemp.resize(floatCount * 2);
            for (size_t i = 0; i < floatCount; ++i) {
                stereoTemp[i * 2] = srcFloats[i];
                stereoTemp[i * 2 + 1] = srcFloats[i];
            }
            pushPtr = stereoTemp.data();
            pushSamples = stereoTemp.size();
        } else {
            pushSamples = (floatCount / 2) * 2;
        }

        size_t offset = 0;
        while (offset < pushSamples && !m_stopRequested.load() && m_generation.load() == generation
               && m_pendingSeekMs.load() < 0) {
            std::unique_lock<std::mutex> lock(m_ringMutex);
            const size_t freeSpace = kRingCapacitySamples - m_ringCount;
            if (freeSpace == 0) {
                m_ringCv.wait_for(lock, std::chrono::milliseconds(15));
                continue;
            }
            const size_t toWrite = std::min(freeSpace, pushSamples - offset);
            const size_t firstChunk = std::min(toWrite, kRingCapacitySamples - m_ringWrite);
            std::memcpy(m_ring.data() + m_ringWrite, pushPtr + offset, firstChunk * sizeof(float));
            const size_t secondChunk = toWrite - firstChunk;
            if (secondChunk > 0) {
                std::memcpy(m_ring.data(), pushPtr + offset + firstChunk, secondChunk * sizeof(float));
            }
            m_ringWrite = (m_ringWrite + toWrite) % kRingCapacitySamples;
            m_ringCount += toWrite;
            offset += toWrite;
        }

        buffer->Unlock();
    }

    cleanup();
#else
    Q_UNUSED(generation)
    Q_UNUSED(url)
#endif
}

void SpatialAudioPlayer::startSinkFromDecoder(uint64_t generation, int sampleRate, qint64 durationMs)
{
    if (!m_outputWorker) return;
    const QAudioDevice dev = m_device;
    QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker, generation, sampleRate, durationMs, dev] {
        w->startSink(generation, sampleRate, durationMs, dev);
    }, Qt::QueuedConnection);
}

void SpatialAudioPlayer::onSinkReadyOnMainThread(uint64_t generation, qint64 durationMs, bool started)
{
    if (m_generation.load() != generation || m_usingFallback.load()) return;
    if (durationMs > 0) {
        emit durationChanged(durationMs);
    }
    if (started) {
        m_positionTimer.start();
        setPlaybackStateInternal(QMediaPlayer::PlayingState);
    } else if (m_desiredPlaying.load() && m_outputWorker) {
        // Fix lost-wakeup race when play() ran just before startSink() set m_sinkActive.
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker] {
            w->play();
        }, Qt::QueuedConnection);
        m_positionTimer.start();
        setPlaybackStateInternal(QMediaPlayer::PlayingState);
    } else {
        setPlaybackStateInternal(QMediaPlayer::PausedState);
    }
}

void SpatialAudioPlayer::activateFallbackOnMainThread(uint64_t generation, const QUrl &url)
{
    if (m_generation.load() != generation) return;
    spatialTrace(QByteArray("spatial:fallback-activated desired=")
                 + (m_desiredPlaying.load() ? "1" : "0"));
    stopAudioSinkAsync();
    m_usingFallback.store(true);
    m_fallbackAudio.setDevice(m_device.isNull() ? QMediaDevices::defaultAudioOutput() : m_device);
    m_fallbackAudio.setVolume(m_volume.load());
    m_fallbackAudio.setMuted(m_muted.load());
    m_fallbackPlayer.setSource(url);
    const qint64 pendingPos = m_seekBaseMs.load();
    if (pendingPos > 0) {
        m_fallbackPlayer.setPosition(pendingPos);
    }
    if (m_desiredPlaying.load()) {
        m_fallbackPlayer.play();
    }
}

void SpatialAudioPlayer::handleDspEndOfStream(uint64_t generation)
{
    if (m_generation.load() != generation || m_usingFallback.load()) return;
    m_positionTimer.stop();
    if (m_outputWorker) {
        QMetaObject::invokeMethod(m_outputWorker, [w = m_outputWorker, generation] {
            w->suspendForEos(generation);
        }, Qt::QueuedConnection);
    }
    setPlaybackStateInternal(QMediaPlayer::StoppedState);
    emit mediaStatusChanged(QMediaPlayer::EndOfMedia);
}

// ---------- Real-Time Pull + Stereo / Surround DSP (runs on m_audioThread) ----------

qint64 SpatialAudioPlayer::readAudioFrames(char *data, qint64 maxSize, QAudioFormat::SampleFormat sampleFormat)
{
    if (!data || maxSize <= 0) return 0;

    const int bytesPerSample = (sampleFormat == QAudioFormat::Float) ? 4 : 2;
    const int bytesPerFrame = bytesPerSample * 2;
    const size_t requestedFrames = size_t(maxSize / bytesPerFrame);
    if (requestedFrames == 0) return 0;
    const size_t requestedSamples = requestedFrames * 2;

    if (m_scratchFloat.size() < requestedSamples) {
        m_scratchFloat.resize(requestedSamples);
    }

    size_t gotSamples = 0;
    bool hitEos = false;
    {
        std::lock_guard<std::mutex> lock(m_ringMutex);
        const size_t available = (m_ringCount / 2) * 2;
        gotSamples = std::min(available, requestedSamples);
        if (gotSamples > 0) {
            const size_t firstChunk = std::min(gotSamples, kRingCapacitySamples - m_ringRead);
            std::memcpy(m_scratchFloat.data(), m_ring.data() + m_ringRead, firstChunk * sizeof(float));
            const size_t secondChunk = gotSamples - firstChunk;
            if (secondChunk > 0) {
                std::memcpy(m_scratchFloat.data() + firstChunk, m_ring.data(), secondChunk * sizeof(float));
            }
            m_ringRead = (m_ringRead + gotSamples) % kRingCapacitySamples;
            m_ringCount -= gotSamples;
        }
        hitEos = m_eofDecoded.load() && (m_ringCount < 2);
    }
    m_ringCv.notify_one();

    if (gotSamples < requestedSamples) {
        std::fill(m_scratchFloat.begin() + gotSamples,
                  m_scratchFloat.begin() + requestedSamples, 0.0f);
    }

    if (gotSamples > 0) {
        m_playedFrames.fetch_add(int64_t(gotSamples / 2));
        processDspBlock(m_scratchFloat.data(), requestedFrames);
    }

    if (hitEos && !m_eosNotified.exchange(true)) {
        const uint64_t gen = m_generation.load();
        QMetaObject::invokeMethod(this, [this, gen] {
            handleDspEndOfStream(gen);
        }, Qt::QueuedConnection);
    }

    if (sampleFormat == QAudioFormat::Float) {
        std::memcpy(data, m_scratchFloat.data(), requestedSamples * sizeof(float));
    } else {
        auto *dst = reinterpret_cast<int16_t *>(data);
        for (size_t i = 0; i < requestedSamples; ++i) {
            const float clamped = std::clamp(m_scratchFloat[i], -1.0f, 1.0f);
            dst[i] = static_cast<int16_t>(std::lrint(clamped * 32767.0f));
        }
    }

    return qint64(requestedFrames * bytesPerFrame);
}

void SpatialAudioPlayer::processDspBlock(float *interleaved, size_t frames)
{
    const auto mode = static_cast<EffectMode>(m_effectMode.load());
    const float targetBalance = m_channelBalance.load();
    const float targetWide = (mode == EffectMode::WideStereo) ? 1.0f : 0.0f;
    const float targetSurround = (mode == EffectMode::Surround3D) ? 1.0f : 0.0f;
    const float target8d = (mode == EffectMode::Surround8D) ? 1.0f : 0.0f;

    const float sr = float(m_dsp.sampleRate);

    // Sync 10-band EQ coefficients on the audio thread when modified
    const bool eqOn = m_eqEnabled.load();
    const uint32_t eqVer = m_eqVersion.load();
    if (eqVer != m_dsp.eqAppliedVersion) {
        static constexpr float kBandFreqs[kEqBandCount] = {
            31.0f, 62.0f, 125.0f, 250.0f, 500.0f,
            1000.0f, 2000.0f, 4000.0f, 8000.0f, 16000.0f
        };
        for (int b = 0; b < kEqBandCount; ++b) {
            m_dsp.eq[b].configurePeaking(sr, kBandFreqs[b], 1.414f, m_eqGainsDb[b].load());
        }
        m_dsp.eqAppliedVersion = eqVer;
    }

    // Arm smooth fade-in ramp on track start or pause->resume
    const int fadeInMs = m_pendingFadeInMs.exchange(0);
    if (fadeInMs > 0) {
        m_dsp.fadeGain = 0.0f;
        const float rampSamples = std::max(64.0f, sr * (float(fadeInMs) / 1000.0f));
        m_dsp.fadeStepPerSample = 1.0f / rampSamples;
    }

    // Equal-power fade-out envelope near track end when Crossfade is enabled
    const int cfMs = m_crossfadeMs.load();
    const qint64 durMs = m_durationMs.load();
    float endFadeStart = 1.0f;
    float endFadeEnd = 1.0f;
    if (cfMs > 0 && durMs > 12000) {
        const qint64 posMs = position();
        const float blockMs = (float(frames) * 1000.0f) / std::max(1.0f, sr);
        const float remStart = float(durMs - posMs);
        const float remEnd = std::max(0.0f, remStart - blockMs);
        if (remStart < float(cfMs)) {
            const float t0 = std::clamp(remStart / float(cfMs), 0.0f, 1.0f);
            const float t1 = std::clamp(remEnd / float(cfMs), 0.0f, 1.0f);
            endFadeStart = 0.5f * (1.0f - std::cos(kPi * t0));
            endFadeEnd = 0.5f * (1.0f - std::cos(kPi * t1));
        }
    }
    const float invFrames = frames > 1 ? (1.0f / float(frames - 1)) : 0.0f;

    const size_t delaySize = m_dsp.delayL.size();
    const float tap1 = sr * 0.009f;  // 9ms
    const float tap2 = sr * 0.015f;  // 15ms
    const float tap3 = sr * 0.023f;  // 23ms
    const float tap4 = sr * 0.033f;  // 33ms
    const float haasWide = sr * 0.0065f; // 6.5ms subtle Haas widening
    const float maxItdSamples = sr * 0.00055f; // 0.55ms binaural ITD for 8D
    const double orbitInc = (2.0 * double(kPi) * 0.13) / double(sr);
    constexpr float kSmooth = 0.0025f;

    for (size_t i = 0; i < frames; ++i) {
        m_dsp.smoothBalance += (targetBalance - m_dsp.smoothBalance) * kSmooth;
        m_dsp.smoothWideMix += (targetWide - m_dsp.smoothWideMix) * kSmooth;
        m_dsp.smoothSurroundMix += (targetSurround - m_dsp.smoothSurroundMix) * kSmooth;
        m_dsp.smooth8dMix += (target8d - m_dsp.smooth8dMix) * kSmooth;

        float inL = interleaved[i * 2];
        float inR = interleaved[i * 2 + 1];

        if (eqOn) {
            for (int b = 0; b < kEqBandCount; ++b) {
                m_dsp.eq[b].processStereo(inL, inR);
            }
        }

        m_dsp.delayL[m_dsp.delayPos] = inL;
        m_dsp.delayR[m_dsp.delayPos] = inR;

        const bool anySpatial = (m_dsp.smoothWideMix > 0.001f)
                             || (m_dsp.smoothSurroundMix > 0.001f)
                             || (m_dsp.smooth8dMix > 0.001f);

        float outL = inL;
        float outR = inR;

        if (anySpatial) {
            // Bass-safe crossover (<140Hz stays anchored in center)
            m_dsp.lowL += m_dsp.lpAlpha * (inL - m_dsp.lowL);
            m_dsp.lowR += m_dsp.lpAlpha * (inR - m_dsp.lowR);
            const float lowMono = 0.5f * (m_dsp.lowL + m_dsp.lowR);
            const float hiL = inL - m_dsp.lowL;
            const float hiR = inR - m_dsp.lowR;
            const float hiMid = 0.5f * (hiL + hiR);
            const float hiSide = 0.5f * (hiL - hiR);

            float revL = 0.0f;
            float revR = 0.0f;
            if (m_dsp.smoothSurroundMix > 0.001f || m_dsp.smooth8dMix > 0.001f) {
                const float revIn = (hiL + hiR) * 0.28f;
                for (int c = 0; c < 4; ++c) {
                    revL += m_dsp.combL[c].process(revIn);
                    revR += m_dsp.combR[c].process(revIn);
                }
                revL *= 0.25f;
                revR *= 0.25f;
                for (int a = 0; a < 2; ++a) {
                    revL = m_dsp.apL[a].process(revL);
                    revR = m_dsp.apR[a].process(revR);
                }
            }

            float wideL = inL;
            float wideR = inR;
            if (m_dsp.smoothWideMix > 0.001f) {
                const float hR = readFracDelay(m_dsp.delayR, m_dsp.delayPos, haasWide);
                const float hL = readFracDelay(m_dsp.delayL, m_dsp.delayPos, haasWide);
                wideL = lowMono + (hiMid + hiSide * 1.55f) * 0.94f + (hL - hR * 0.45f) * 0.09f;
                wideR = lowMono + (hiMid - hiSide * 1.55f) * 0.94f + (hR - hL * 0.45f) * 0.09f;
            }

            float surL = inL;
            float surR = inR;
            if (m_dsp.smoothSurroundMix > 0.001f) {
                const float erL = readFracDelay(m_dsp.delayR, m_dsp.delayPos, tap1) * 0.22f
                                + readFracDelay(m_dsp.delayL, m_dsp.delayPos, tap2) * 0.16f
                                + readFracDelay(m_dsp.delayR, m_dsp.delayPos, tap3) * 0.12f
                                - readFracDelay(m_dsp.delayL, m_dsp.delayPos, tap4) * 0.08f;
                const float erR = readFracDelay(m_dsp.delayL, m_dsp.delayPos, tap1) * 0.22f
                                + readFracDelay(m_dsp.delayR, m_dsp.delayPos, tap2) * 0.16f
                                + readFracDelay(m_dsp.delayL, m_dsp.delayPos, tap3) * 0.12f
                                - readFracDelay(m_dsp.delayR, m_dsp.delayPos, tap4) * 0.08f;
                const float dryL = lowMono + (hiMid * 0.92f + hiSide * 1.82f) * 0.90f;
                const float dryR = lowMono + (hiMid * 0.92f - hiSide * 1.82f) * 0.90f;
                surL = dryL + erL * 0.42f + revL * 0.22f;
                surR = dryR + erR * 0.42f + revR * 0.22f;
            }

            float d8L = inL;
            float d8R = inR;
            if (m_dsp.smooth8dMix > 0.001f) {
                m_dsp.orbitPhase += orbitInc;
                if (m_dsp.orbitPhase >= 2.0 * double(kPi))
                    m_dsp.orbitPhase -= 2.0 * double(kPi);
                const float pan = std::sin(float(m_dsp.orbitPhase));
                const float frontBack = std::cos(float(m_dsp.orbitPhase));

                const float angle = (pan * 0.72f + 1.0f) * (kPi * 0.25f);
                const float gainL = std::cos(angle) * 1.12f;
                const float gainR = std::sin(angle) * 1.12f;

                const float delayForL = pan > 0.0f ? (pan * maxItdSamples) : 0.0f;
                const float delayForR = pan < 0.0f ? (-pan * maxItdSamples) : 0.0f;
                const float itdL = readFracDelay(m_dsp.delayL, m_dsp.delayPos, delayForL);
                const float itdR = readFracDelay(m_dsp.delayR, m_dsp.delayPos, delayForR);

                const float rearDark = (frontBack < 0.0f) ? (-frontBack * 0.22f) : 0.0f;
                const float cutL = std::clamp(0.72f - std::max(0.0f, pan) * 0.36f - rearDark, 0.18f, 0.85f);
                const float cutR = std::clamp(0.72f - std::max(0.0f, -pan) * 0.36f - rearDark, 0.18f, 0.85f);
                m_dsp.shadowL += cutL * (itdL - m_dsp.shadowL);
                m_dsp.shadowR += cutR * (itdR - m_dsp.shadowR);

                d8L = m_dsp.shadowL * gainL + revL * 0.26f;
                d8R = m_dsp.shadowR * gainR + revR * 0.26f;
            }

            const float dryMix = std::max(0.0f, 1.0f - m_dsp.smoothWideMix - m_dsp.smoothSurroundMix - m_dsp.smooth8dMix);
            outL = inL * dryMix + wideL * m_dsp.smoothWideMix + surL * m_dsp.smoothSurroundMix + d8L * m_dsp.smooth8dMix;
            outR = inR * dryMix + wideR * m_dsp.smoothWideMix + surR * m_dsp.smoothSurroundMix + d8R * m_dsp.smooth8dMix;
        }

        const float bal = m_dsp.smoothBalance;
        const float balL = bal > 0.0f ? (1.0f - bal) : 1.0f;
        const float balR = bal < 0.0f ? (1.0f + bal) : 1.0f;

        if (m_dsp.fadeGain < 1.0f && m_dsp.fadeStepPerSample > 0.0f) {
            m_dsp.fadeGain = std::min(1.0f, m_dsp.fadeGain + m_dsp.fadeStepPerSample);
        }
        const float endEnv = endFadeStart + (endFadeEnd - endFadeStart) * (float(i) * invFrames);
        const float env = m_dsp.fadeGain * endEnv;

        interleaved[i * 2] = softLimit(outL * balL * env);
        interleaved[i * 2 + 1] = softLimit(outR * balR * env);

        if (++m_dsp.delayPos >= delaySize) m_dsp.delayPos = 0;
    }
}
