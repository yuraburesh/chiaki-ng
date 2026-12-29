#pragma once

#include "anyplaycinema.h"
#include "anyplayqueuedrain.h"
#include "streamsession.h"
#include "settings.h"

#include <QPointer>

#include <QMutex>
#include <QTimer>
#include <QAtomicInteger>
#include <QElapsedTimer>
#include <QVariantMap>
#include <QSet>
#include <QByteArray>
#include <QWindow>
#include <QQuickWindow>
#include <QtGui/qtguiglobal.h>
#if QT_CONFIG(vulkan)
class QVulkanInstance;
#endif
#include <QLoggingCategory>
#include <deque>
#include <atomic>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/hwcontext_vulkan.h>
#include <libplacebo/opengl.h>
#include <libplacebo/options.h>
#include <libplacebo/vulkan.h>
#include <libplacebo/renderer.h>
#include <libplacebo/shaders/custom.h>
#include <libplacebo/utils/frame_queue.h>
#include <libplacebo/log.h>
#include <libplacebo/cache.h>
}

#include <vulkan/vulkan.h>
#if defined(Q_OS_LINUX)
#include <xcb/xcb.h>
#include <vulkan/vulkan_xcb.h>
#include <vulkan/vulkan_wayland.h>
#elif defined(Q_OS_MACOS)
#include <vulkan/vulkan_metal.h>
#elif defined(Q_OS_WIN)
#include <vulkan/vulkan_win32.h>
#endif

Q_DECLARE_LOGGING_CATEGORY(chiakiGui);

class Settings;
class StreamSession;
class QmlBackend;
class QOffscreenSurface;
class QOpenGLContext;
class QOpenGLFramebufferObject;
class QWidget;
class QLabel;
class QVBoxLayout;
class QHBoxLayout;
class QFrame;
class StatsOverlayWidget;
class BufferedPlaybackPacerThread;
class DeferredPresentPacerThread;
class DeferredSwapThread;
class SteadyPresentThread;

class QmlMainWindow : public QWindow
{
    Q_OBJECT
    Q_PROPERTY(bool hasVideo READ hasVideo NOTIFY hasVideoChanged)
    Q_PROPERTY(int droppedFrames READ droppedFrames NOTIFY droppedFramesChanged)
    Q_PROPERTY(int streamFps READ streamFps NOTIFY streamFpsChanged)
    Q_PROPERTY(int shownFps READ shownFps NOTIFY streamFpsChanged)
    Q_PROPERTY(bool keepVideo READ keepVideo WRITE setKeepVideo NOTIFY keepVideoChanged)
    Q_PROPERTY(bool loadingTransitionComplete READ loadingTransitionComplete NOTIFY loadingTransitionCompleteChanged)
    Q_PROPERTY(VideoMode videoMode READ videoMode WRITE setVideoMode NOTIFY videoModeChanged)
    Q_PROPERTY(float ZoomFactor READ zoomFactor WRITE setZoomFactor NOTIFY zoomFactorChanged)
    Q_PROPERTY(VideoPreset videoPreset READ videoPreset WRITE setVideoPreset NOTIFY videoPresetChanged)
    Q_PROPERTY(bool directStream READ directStream NOTIFY directStreamChanged)
    Q_PROPERTY(int runtimeRendererBackend READ runtimeRendererBackend CONSTANT)
    Q_PROPERTY(double queueDepthAverage READ queueDepthAverage NOTIFY queueDepthAverageChanged)
    Q_PROPERTY(double pendingFrameAge READ pendingFrameAge NOTIFY pendingFrameAgeChanged)
    // AnyPlay: «Картинка» — повзунки -100…100, 0 = типові значення AnyPlay (див. anyplayColorAdjustment у .cpp)
    Q_PROPERTY(int picBrightness READ picBrightness WRITE setPicBrightness NOTIFY pictureChanged)
    Q_PROPERTY(int picContrast READ picContrast WRITE setPicContrast NOTIFY pictureChanged)
    Q_PROPERTY(int picSaturation READ picSaturation WRITE setPicSaturation NOTIFY pictureChanged)
    Q_PROPERTY(int picWarmth READ picWarmth WRITE setPicWarmth NOTIFY pictureChanged)
    Q_PROPERTY(int picSharpness READ picSharpness WRITE setPicSharpness NOTIFY pictureChanged)   // 195: чіткість
    Q_PROPERTY(bool quickResponse READ quickResponse WRITE setQuickResponse NOTIFY quickResponseChanged)   // 195: «Швидкий відгук»
    Q_PROPERTY(bool picIsDefault READ picIsDefault NOTIFY pictureChanged)
    // AnyPlay «Підказки клавіш»: рядки підказок гри, біля яких показати клавішу (setKeyHintsActive)
    Q_PROPERTY(double rightInset READ rightInset WRITE setRightInset NOTIFY rightInsetChanged)   // 192: частка ширини праворуч під чат трансляції
    Q_PROPERTY(QVariantList keyHints READ keyHints NOTIFY keyHintsChanged)
    // 196 «Режим кіно»: у GTA VI зараз кіносцена (anyplaycinema.h); оновлюється, поки увімкнено setKeyHintsActive
    Q_PROPERTY(bool gtaCinema READ gtaCinema NOTIFY gtaCinemaChanged)

public:
    enum class UpdateRequestReason {
        Unknown,
        SceneChanged,
        RenderRequested,
        Timer,
        QueueStoredFrame,
        QueueReset,
        PendingFrame,
        Replay,
        PlaceboReset,
        FinalizePending,
        NoSwapchain,
        VSync
    };
    Q_ENUM(UpdateRequestReason);

    enum class VideoMode {
        Normal,
        Stretch,
        Zoom
    };
    Q_ENUM(VideoMode);

    enum class VideoPreset {
        Fast,
        Default,
        HighQuality,
        HighQualitySpatial,
        HighQualityAdvancedSpatial,
        Custom
    };
    Q_ENUM(VideoPreset);

    QmlMainWindow(Settings *settings,  bool exit_app_on_stream_exit = false);
    QmlMainWindow(const StreamSessionConnectInfo &connect_info);
    ~QmlMainWindow();
    void updateWindowType(WindowType type);
    void setSettings(Settings *new_settings);

    bool hasVideo() const;
    int droppedFrames() const;
    void increaseDroppedFrames();

    bool directStream() const;
    int runtimeRendererBackend() const { return static_cast<int>(render_backend); }
    QString gpuName() const { return QString::fromUtf8(vk_device_props.deviceName); }   // AnyPlay: назва відеокарти (Vulkan; порожньо на OpenGL)
    bool loadingTransitionComplete() const { return loading_transition_complete.loadAcquire() != 0; }

    bool keepVideo() const;
    void setKeepVideo(bool keep);

    VideoMode videoMode() const;
    void setVideoMode(VideoMode mode);
    double rightInset() const { return right_inset.loadAcquire() / 1000000.0; }
    void setRightInset(double part);
    Q_INVOKABLE bool liveChatKeysFree() const;   // 9 і 0 не стоять на діях у розкладці гравця

    float zoomFactor() const;
    void setZoomFactor(float factor);

    double queueDepthAverage() const;
    double pendingFrameAge() const;
    QString describePlaceboDiscardReason(qint64 now_us) const;

    bool amdCard() const;
    bool nvidiaCard() const;
    bool wasMaximized() const { return was_maximized; };
    bool isWindowAdjustable() const { return is_window_adjustable; }
    void setWindowAdjustable(bool adjustable) { is_window_adjustable = adjustable; }

    void fullscreenTime();
    void normalTime();

    bool isStreamWindowAdjustable() { return is_stream_window_adjustable; }
    void setStreamWindowAdjustable(bool adjustable) { is_stream_window_adjustable = adjustable; }

    QmlBackend *getBackend();

    VideoPreset videoPreset() const;
    void setVideoPreset(VideoPreset mode);

    // AnyPlay 121: вимір обробки картинки за проміжок. Розрізняє «кадр не прийшов з мережі» (його тут немає зовсім),
    // «кадр прийшов пачкою після затримки в мережі» (late_burst: показати всі кадри пачки неможливо) і «кадр прийшов
    // вчасно, але комп'ютер не встиг його показати» (late_slow). Рахує й час відеокарти на кадр (якщо драйвер дає
    // таймери) та скільки разів перемальовано інтерфейс поверх гри.
    struct RenderTick {
        int arrived = 0;          // кадрів гри прийшло від декодера
        int shown = 0;            // різних кадрів гри показано
        int late_slow = 0;        // прийшов вчасно, але його замінив наступний, поки комп'ютер малював попередній
        int late_burst = 0;       // замінив наступний, що прийшов майже одразу (пачка після затримки в мережі)
        int lost = 0;             // загублено в мережі (frames_lost від приймача)
        int gpu_frames = 0;       // кадрів з виміряним часом відеокарти
        double gpu_ms_sum = 0, gpu_ms_max = 0;        // час відеокарти на кадр гри (усі проходи libplacebo)
        int render_frames = 0;
        double render_ms_sum = 0, render_ms_max = 0;  // час виклику рендеру на процесорі (pl_render_image)
        int quick_renders = 0;    // скільки разів перемальовано інтерфейс (QML) поверх гри
        int repeat_renders = 0;   // кадр гри намальовано ще раз без нового кадру (через зміну інтерфейсу чи вікна)
        int ui_coalesced = 0;     // зміни інтерфейсу, що пішли разом з наступним кадром гри, а не окремим проходом
        int delay_frames = 0;     // 195: нових кадрів гри з виміряною затримкою показу
        double delay_ms_sum = 0, delay_ms_max = 0;    // від готового кадру (декодер) до кінця показу на цьому комп'ютері
        int drained = 0;          // 195: кадрів пропущено навмисно, щоб прибрати зайвий кадр із черги показу
        qint64 span_us = 0;       // тривалість проміжку
    };
    RenderTick takeRenderTick();          // для AnyPlayCloud::renderCheck (раз на 2 с); журнал має свої лічильники
    double displayRefreshRate() const;    // частота екрана, Гц (60, якщо невідома)
    bool directFrameMapping() const { return bypass_frame_queue; }   // прямий показ кадру (без черги libplacebo)

    Q_INVOKABLE void grabInput();
    Q_INVOKABLE void releaseInput();
    Q_INVOKABLE void requestOverlayUpdate();
    Q_INVOKABLE void setOverlayInteractionActive(bool active);
    Q_INVOKABLE void setStatsOverlayActive(bool active);
    Q_INVOKABLE void noteLoadingTransitionComplete();
    Q_INVOKABLE void presentStartupWarmupFrame(unsigned width, unsigned height, bool hdr);

    // AnyPlay: «Картинка» (кольори під час гри, діють одразу)
    int picBrightness() const { return pic_brightness.load(std::memory_order_relaxed); }
    int picContrast() const { return pic_contrast.load(std::memory_order_relaxed); }
    int picSaturation() const { return pic_saturation.load(std::memory_order_relaxed); }
    int picWarmth() const { return pic_warmth.load(std::memory_order_relaxed); }
    int picSharpness() const { return pic_sharpness.load(std::memory_order_relaxed); }
    bool picIsDefault() const { return !picBrightness() && !picContrast() && !picSaturation() && !picWarmth() && !picSharpness(); }
    bool quickResponse() const { return quick_response.load(std::memory_order_relaxed); }
    void setQuickResponse(bool on);
    void setPicSharpness(int v);
    void setPicBrightness(int v);
    void setPicContrast(int v);
    void setPicSaturation(int v);
    void setPicWarmth(int v);
    Q_INVOKABLE void resetPicture();

    // AnyPlay К14: плавність показу за час від попереднього виклику (і скидання лічильників):
    // presentGapMax (мс), presentGaps (пауз довших за 2 кадри), swapchainResets, steadyRepaints (скільки разів
    // повторно показали кадр, щоб монітор зі змінною частотою не блимав), vrr (null: невідомо)
    Q_INVOKABLE QVariantMap takePresentStats();

    // AnyPlay К12: зменшений кадр гри для перегляду адміном. Асинхронно: кадр малюється окремо на відеокарті
    // при наступному показі, копіюється без очікування і стискається в JPEG у фоновому потоці → previewFrameReady.
    // 115: якщо відеокарта не дала кадр за 0,9 с або не вміє (помилка libplacebo, нема формату), кадр знімається
    // програмно з наступного декодованого кадру (копія з апаратного декодера, перерахунок YUV → RGB у фоні).
    // На кожен запит рівно одна відповідь: previewFrameReady або previewFrameFailed (не пізніше ніж за 4 с).
    // quality — якість JPEG (20–90), 0 — звичайна; програма зменшує її, якщо сервер відповів 413.
    // 13.12: screen=true — знімок усього вікна програми (гра + меню й підказки AnyPlay поверх неї), як бачить клієнт.
    // Поки відкрито екран оплати (setPreviewPrivate), замість нього знімається лише гра.
    Q_INVOKABLE void requestPreviewFrame(int maxWidth = 480, int quality = 0, bool screen = false);
    // 13.12: екран оплати відкрито/закрито (key — хто саме, щоб кілька панелей не скидали одна одну)
    Q_INVOKABLE void setPreviewPrivate(const QString &key, bool on);
    // що в останньому відданому кадрі: game | screen | private
    Q_INVOKABLE QString previewKind() const { return preview_last_kind; }
    // AnyPlay «Підказки клавіш»: поки увімкнено (граєш на клавіатурі, перемикач увімкнено, меню закрите),
    // ~3 рази на секунду знімається зменшений кадр гри і в окремому потоці шукаються значки кнопок PS
    // (anyplaykeyhints.h). keyHints — список {x, y, h, keys: [назви клавіш]}: x — де закінчується місце для клавіш
    // (ліворуч від тексту підказки), y — середина рядка, h — висота значка; усе в частках вікна (0..1).
    // 196: з геймпадом замість клавіш — підписи його кнопок (pad: true). slow: підказок не треба, лише стежимо за
    // кіносценами, досить одного знімка на секунду.
    Q_INVOKABLE void setKeyHintsActive(bool on, bool slow = false);
    bool gtaCinema() const { return cinema_now; }
    QVariantList keyHints() const { return key_hints; }
    // 191 «Маршрут у грі»: місце з нашої карти GTA VI (x, y у координатах сайту) — програма сама ставить мітку
    // на карті гри (AnyPlayRoute). Хід і результат — сигнал routeStatus.
    Q_INVOKABLE void anyplayRoute(double x, double y, const QString &name, const QString &server);
    Q_INVOKABLE void cancelAnyplayRoute();
    Q_INVOKABLE bool anyplayRouteBusy() const;
    void armVerbosePlaceboQuietWindow();
    bool startupWarmupFrameActive() const { return startup_warmup_frame_active; }

public slots:
    void resetPlaceboQueue();
    void schedulePlaceboReset();
    void queuePlaceboReset(bool preserve_timeline);

    void updatePlacebo();
    void updateVSync();
    void updateVulkanDeferredSwap();
    void show();
    void presentFrame(ChiakiFfmpegFrame frame, int32_t frames_lost, qint64 decoder_delivery_us = 0);

    AVBufferRef *vulkanHwDeviceCtx();

signals:
    void hasVideoChanged();
    void droppedFramesChanged();
    void keepVideoChanged();
    void videoModeChanged();
    void zoomFactorChanged();
    void videoPresetChanged();
    void menuRequested();
    void mapRequested();   // 191: швидка карта GTA VI (клавіша Y або Create + △)
    void routeStatus(const QString &text, bool done);   // 191: «Маршрут у грі»
    void directStreamChanged();
    void queueDepthAverageChanged();
    void pendingFrameAgeChanged();
    void loadingTransitionCompleteChanged();
    void statsOverlayActiveChanged();
    void streamFpsChanged();
    void pictureChanged();
    void quickResponseChanged();
    void previewFrameReady(const QByteArray &jpeg);
    void previewFrameFailed(const QString &reason);   // К12: кадр не вдалося зняти (причина для журналу)
    void keyHintsChanged();
    void gtaCinemaChanged();
    void rightInsetChanged();
    void liveChatRequested(bool write);   // 192: клавіші 9 (показати чи сховати чат) і 0 (написати)

private:
    friend class BufferedPlaybackPacerThread;
    friend class DeferredPresentPacerThread;
    friend class DeferredSwapThread;
    friend class SteadyPresentThread;

    struct PendingFrameEntry;

    bool makeOpenGLContextCurrent();
    void doneOpenGLContextCurrent();

    void init(Settings *settings, bool exit_app_on_stream_exit = false);
    pl_gpu placeboGpu() const;
    void update();
    void scheduleUpdate(bool force = false);
    void scheduleUpdate(bool force, UpdateRequestReason reason);
    void scheduleBufferedUpdate();
    void scheduleBufferedUpdate(UpdateRequestReason reason);
    void updateStatsOverlayGeometry();
    bool statsOverlayActive() const { return stats_overlay_visible; }
    int streamFps() const { return stream_fps; }
    int shownFps() const { return shown_fps; }
    void armQuickNeedSync(const char *reason);
    void scheduleRenderIfBacklog(UpdateRequestReason reason = UpdateRequestReason::PendingFrame);
    void handleBufferedPlaybackWake(qint64 timer_fire_us);
    void completeStartupVideoVisibility(quint64 generation);
    // AnyPlay: спокійний старт гри — екран завантаження тримається, доки картинка не піде рівно
    void resetStartupSettle();
    // AnyPlay: рівний темп показу і плавність (К14)
    void notePresent(qint64 present_us);
    qint64 steadyPresentTick(qint64 now_us);   // з потоку SteadyPresentThread: повертає, коли перевірити знову
    void noteSwapchainReset(const char *why);
    void savePicture();
    void renderPreviewIfRequested(const struct pl_frame *source);
    void pollPreviewDownload();
    void destroyPreviewResources();
    bool renderWindowCopy(pl_renderer renderer, const struct pl_frame *source, pl_tex tex, bool whole_window);
    void renderScreenCast(const struct pl_frame *source);
    void noteStartupFrame(bool recovered, int32_t frames_dropped);
    void finishStartupSettle(const char *reason);
    bool throttleFramePresentation(double interval_s);
    void handleDeferredPresentWake(qint64 timer_fire_us);
    bool enqueueDeferredSwap(qint64 submit_begin_us,
                             int queue_depth_at_submit,
                             int depth_limit,
                             bool pending_frame_waiting,
                             bool pending_overflow_waiting,
                             qint64 present_interval_us,
                             qint64 present_submit_interval_us);
    void finalizeDeferredPresentIfIdle();
    void processDeferredSwapTask(qint64 submit_begin_us,
                                 int queue_depth_at_submit,
                                 int depth_limit,
                                 bool pending_frame_waiting,
                                 bool pending_overflow_waiting,
                                 qint64 present_interval_us,
                                 qint64 present_submit_interval_us);
    void drainDeferredSwaps();
    void setStreamMaxFPS(unsigned int max_fps);
    void createSwapchain();
    void destroySwapchain();
    void resizeSwapchain();
    void updateSwapchain();
    void drainRenderThread();
    void sync();
    void beginFrame();
    void endFrame();
    void render();
    // Clears the Vulkan startup marker once Vulkan has presented a frame; callable from any thread
    void confirmVulkanStartup();
    void handleVulkanDeviceLost(const QString &reason);
    void handleVulkanRendererFallback(const QString &title, const QString &message, const QString &fallback_reason);
    void applyPendingFrame();
    void queuePendingFrameRelease();
    bool applyPendingFrameIfQueueHasCapacity();
    bool hasPendingFrame() const;
    bool hasPendingFrameOverflow();
    bool pendingFrameOverflowEnabled() const;
    int effectiveQueueDepthLimit() const;
    int pendingFrameOverflowLimit(int submission_depth_limit) const;
    void clearPendingFrameStateLocked();
    void prunePendingFramesBeforeLocked(double cutoff_pts);
    void insertPendingOverflowLocked(PendingFrameEntry entry);
    bool takePendingFrameLocked(PendingFrameEntry &entry);
    bool dropPendingFrameLocked();
    void resetQueueDepthTracking();
    bool promotePendingFrameFromOverflowLocked();
    bool storePendingFrame(ChiakiFfmpegFrame &frame, bool take_ownership = false, bool synthetic_warmup = false);
    bool storeResetSeedFrame(const AVFrame *frame, double pts, float duration, quint64 generation);
    bool storeResetSeedFromPendingFrame(quint64 generation);
    bool cloneNewestPendingFrameLocked(AVFrame *&clone, double &pts, float &duration, uint64_t *stored_us = nullptr);
    bool applyKeptFrameSnapshot();
    bool applyResetSeedFrame(quint64 generation);
    bool queueStoredFrame(AVFrame *frame, double pts, float duration,
                          void (*discard_cb)(const struct pl_source_frame *),
                          bool synthetic_warmup = false);
    void refreshPendingFrameAge();
    void snapshotPendingFrame();
    bool handleShortcut(QKeyEvent *event);
    bool event(QEvent *event) override;
    void updateMouseLookCapture();
    void syncStreamCursor();
    void startCursorGuard();
    void recenterMouseLookCursor();
    void pollMouseLook();
    QObject *focusObject() const override;
    void updateQueueDepthAverage(int depth);
    void updatePendingFrameAge(double age);
    void snapshotLastFrame(AVFrame *frame, double pts, float duration, bool take_ownership = false);
    void clearSnapshotFrame();
    bool hasBufferedWork();
    bool enqueueKeptFrame(double queue_pts_origin_hint, bool deinterlace_enabled, double &used_origin);
    double queuePtsOriginCached() const;
    void setQueuePtsOriginCached(double queue_pts_origin);
    const struct pl_filter_config *effectiveFrameMixerConfig(const struct pl_render_params *render_params = nullptr) const;
    bool effectiveFrameMixerEnabled(const struct pl_render_params *render_params = nullptr) const;
    bool configuredFrameMixerEnabledForScheduling() const;
    bool has_video = false;
    struct pl_queue_params qparams;
    struct pl_frame_mix frame_mix;
    // frame_mix points at frames owned by placebo_queue, and pl_queue_reset frees them, so
    // render() marks the mix in use until it returns; both guarded by placebo_state_mutex
    bool frame_mix_in_use = false;
    // A timestamp rollback that arrived while frame_mix was in use; the next stored frame resets
    // the queue for it. Guarded by placebo_state_mutex
    bool queue_rollback_pending = false;
    quint64 placebo_queue_resets = 0;
    // Direct rendering retains the displayed mapping and replaces only pending input.
    bool bypass_frame_queue = true;
    QMutex direct_frame_mutex;
    AVFrame *direct_pending_frame = nullptr;
    qint64 direct_pending_arrival_us = 0;   // AnyPlay 121: коли прийшов кадр, що чекає показу (під direct_frame_mutex)
    // AnyPlay 121: вимір обробки (див. RenderTick). Пишуть потік декодера й потік рендеру, читає головний.
    QMutex render_stats_mutex;
    RenderTick render_tick_check;           // з останнього takeRenderTick()
    RenderTick render_tick_log;             // з останнього рядка [anyplay-render]
    RenderTick render_tick_beat;            // 195: з останнього takePresentStats() (звіт на сервер)
    qint64 render_tick_check_mark_us = 0;
    qint64 render_tick_log_mark_us = 0;
    qint64 last_arrival_us = 0;             // коли прийшов попередній кадр (потік декодера)
    QAtomicInteger<qint64> last_arrival_mark_us = 0;   // те саме для головного потоку (чи йдуть кадри гри зараз)
    QTimer *ui_coalesce_timer = nullptr;    // запасний показ зміни інтерфейсу, якщо кадр гри не прийшов
    double frame_gpu_ns = 0;                // сума часу проходів поточного кадру (потік рендеру)
    int frame_gpu_passes = 0;
    QSize render_log_window;                // що показати в журналі: розмір вікна, пікселі, збільшення, гачок
    float render_log_upscale = 0.0f;
    int render_log_hook = 0;                // 0 — без ШІ, 1 — FSR, 2 — FSRCNNX 8, 3 — FSRCNNX 16
    template <typename F> void withRenderStats(F &&f)   // однакова зміна в обох наборах лічильників
    {
        QMutexLocker locker(&render_stats_mutex);
        f(render_tick_check);
        f(render_tick_log);
        f(render_tick_beat);
    }
    void noteShownFrame();
    void logRenderStats();
    static void renderPassInfo(void *priv, const struct pl_render_info *info);
    struct pl_frame direct_frame = {};
    QAtomicInteger<int> direct_frame_reset = 0;
    uint64_t ts_start = 0;
    double queue_pts_origin = -1.0;
    double newest_queued_frame_pts = -1.0;
    bool playback_started = false;
    bool preserve_playback_timeline = false;
    bool was_maximized = false;
    bool amd_card = false;
    bool nvidia_card = false;
    bool direct_stream = false;
    std::atomic<qint64> queue_pts_origin_cached_us = -1;
    uint64_t next_frame_target_us = 0;
    double last_throttle_interval_s = 0.0;
    QAtomicInteger<int> present_backpressure_active = 0;
    QAtomicInteger<int> present_pace_timer_rearm = 0;
    QAtomicInteger<int> present_pacing_reset_pending = 0;
    QAtomicInteger<int> ui_priority_update_pending = 0;
    QAtomicInteger<int> overlay_interaction_active = 0;
    bool keep_video = false;
    RenderBackend render_backend = RenderBackend::Vulkan;
    int grab_input = 0;
    bool mouse_look_active = false;
    QTimer *mouse_look_timer = nullptr;
    QTimer *cursor_guard_timer = nullptr;
    // AnyPlay: скільки кадрів гри показано за останню секунду (для індикатора під час гри)
    QAtomicInteger<int> stream_frames_current = 0;
    int stream_fps = 0;
    qint64 stream_fps_mark_us = 0;
    QAtomicInteger<int> shown_frames_current = 0;   // різні кадри гри, що справді дійшли до екрана
    int shown_fps = 0;
    uint64_t last_shown_signature = 0;
    int dropped_frames = 0;
    bool is_window_adjustable = false;
    bool is_stream_window_adjustable = false;
    QAtomicInteger<int> dropped_frames_current = 0;
    bool going_full = false;
    VideoMode video_mode = VideoMode::Normal;
    QAtomicInt right_inset;   // 192: мільйонні частки ширини вікна (читає потік рендеру)
    float zoom_factor = 0;
    VideoPreset video_preset = VideoPreset::HighQuality;
    Settings *settings = {};

    QmlBackend *backend = {};
    StreamSession *session = {};
    AVBufferRef *vulkan_hw_dev_ctx = nullptr;
    // ── AnyPlay: рівний темп показу, лічильники плавності, «Картинка», кадр для перегляду ──
    SteadyPresentThread *steady_present_thread = nullptr;
    bool steady_present_enabled = true;
    QAtomicInteger<qint64> steady_last_present_us = 0;
    QAtomicInteger<qint64> steady_last_kick_us = 0;
    QAtomicInteger<qint64> present_gap_max_us = 0;
    QAtomicInteger<int> present_gaps = 0;
    QAtomicInteger<int> swapchain_resets = 0;
    QAtomicInteger<int> steady_repaints = 0;
    QAtomicInteger<int> swapchain_resets_total = 0;
    bool hint_logged_valid = false;
    int hint_logged_prim = -1, hint_logged_trc = -1;
    int swapchain_logged_prim = -1, swapchain_logged_trc = -1;
    std::atomic<int> pic_brightness{0}, pic_contrast{0}, pic_saturation{0}, pic_warmth{0}, pic_sharpness{0};
    std::atomic<bool> quick_response{true};
    bool lowLatencyPresent() const;         // 195: показувати кадр одразу, без вирівнювання темпу
    AnyPlayQueueDrain queue_drain;          // 195: лише потік рендеру
    qint64 direct_shown_arrival_us = 0;     // 195: коли прийшов новий кадр, який малює цей прохід (0 — кадр той самий)
    struct pl_color_adjustment anyplay_color_adj = {};
    QAtomicInteger<int> preview_request_width = 0;   // >0 — чекаємо кадр такої ширини
    bool preview_download_pending = false;
    int preview_w = 0, preview_h = 0;
    pl_renderer preview_renderer = {};
    pl_tex preview_tex = {};
    pl_buf preview_buf = {};
    QAtomicInteger<int> preview_encoding = 0;
    // 192: живе відео вікна для адміна (лише потік малювання)
    pl_renderer cast_renderer = {};
    pl_tex cast_tex = {};
    pl_buf cast_buf = {};
    bool cast_pending = false;
    int cast_w = 0, cast_h = 0, cast_failures = 0;
    int64_t cast_retry_us = 0;
    int64_t cast_us = 0;
    // К12 (115): номери запитів, щоб відповідь була одна, і запасний шлях — програмно з декодованого кадру
    QAtomicInteger<quint32> preview_request_id = 0;   // останній запит (головний потік пише, потік малювання читає)
    QAtomicInteger<quint32> preview_gpu_id = 0;       // для якого запиту працює шлях через відеокарту
    QAtomicInteger<quint32> preview_cpu_id = 0;       // > preview_delivered_id — знімаємо з наступного кадру гри
    QAtomicInteger<int> preview_gpu_broken = 0;       // шлях через відеокарту в цій грі не спрацював — одразу програмно
    QAtomicInteger<int> preview_quality = 60;
    quint32 preview_delivered_id = 0;                 // лише головний потік
    int preview_cpu_width = 480;                      // лише головний потік
    bool preview_cpu_busy = false;                    // лише головний потік
    QString preview_last_path;                        // лише головний потік: gpu | cpu (для журналу)
    QAtomicInteger<int> preview_screen = 0;           // 13.12: адмін хоче все вікно, а не лише гру
    QAtomicInteger<int> preview_private = 0;          // 13.12: відкрито екран оплати — вікно не знімаємо
    QAtomicInteger<int> preview_render_kind = 0;      // що намалював шлях відеокарти: 0 гра, 1 вікно, 2 гра (екран оплати)
    QSet<QString> preview_private_keys;               // лише головний потік
    QString preview_last_kind = QStringLiteral("game");   // лише головний потік
    void deliverPreviewFrame(quint32 id, const QByteArray &jpeg, const char *path);
    void failPreviewFrame(quint32 id, const QString &reason);
    void armPreviewCpuFallback(quint32 id, const QString &why);
    void capturePreviewFromFrame(const AVFrame *frame);
    void previewGpuFailed(quint32 id, const char *step);

    // «Підказки клавіш» (див. setKeyHintsActive). Потік малювання: знімок, копія з відеокарти; фон: розпізнавання.
    void renderKeyHintsIfRequested(const struct pl_frame *source, const struct pl_frame *target);
    void pollKeyHintDownload();
    void destroyKeyHintResources();
    void keyHintScanTick();                                   // головний потік, таймер
    void applyKeyHintRows(const QVariantList &rows, bool full);   // головний потік: стійкість і клавіші з розкладки
    QAtomicInteger<int> key_hint_request = 0;                 // головний потік просить знімок
    QAtomicInteger<int> key_hint_broken = 0;                  // відеокарта не вміє: підказки в цій грі вимкнено
    bool key_hint_download_pending = false;                   // лише потік малювання
    int key_hint_w = 0, key_hint_h = 0;                       // лише потік малювання
    double key_hint_video[4] = {0, 0, 1, 1};                  // лише потік малювання: де гра у вікні (x0 y0 x1 y1, частки)
    pl_renderer key_hint_renderer = {};
    pl_tex key_hint_tex = {};
    pl_buf key_hint_buf = {};
    bool key_hints_on = false;                                // лише головний потік
    bool key_hints_slow = false;                              // лише головний потік
    AnyPlayCinema cinema;                                     // лише головний потік: «Режим кіно»
    bool cinema_now = false;
    void setCinema(bool on);
    bool key_hint_inflight = false;                           // лише головний потік
    qint64 key_hint_asked_ms = 0;                             // лише головний потік
    QTimer *key_hint_timer = nullptr;
    // 24.12: підказка на екрані — місце (частки вікна), значки gx0..gx1, швидкість (частки/с), коли бачили востаннє
    struct KeyHintTrack {
        QString sig; QStringList buttons;
        double x = 0, y = 0, h = 0, gx0 = 0, gx1 = 0, vx = 0, vy = 0;
        bool dim = false;
        qint64 seen_ms = 0;
    };
    // 24.12: що шукати в наступному знімку: увесь кадр чи лише навколо показаних підказок (частки вікна)
    QMutex key_hint_roi_mutex;
    bool key_hint_roi_full = true;
    QVector<QRectF> key_hint_roi;
    int key_hint_tick = 0;                                    // лише головний потік
    QList<KeyHintTrack> key_hint_tracks;                      // лише головний потік
    QVariantList key_hints;                                   // лише головний потік
    QSet<QString> key_hint_unknown_logged;                    // лише головний потік
    // 191 «Маршрут у грі»: той самий знімок кадру (висота 1080) віддається AnyPlayRoute
    class AnyPlayRoute *route = nullptr;
    QPointer<StreamSession> route_session;                    // гра, у якій маршрут почали
    QAtomicInteger<int> route_frame_request = 0;              // 1 — маршрут просить кадр, 2 — знімок для нього вже йде

    std::atomic<double> queue_depth_average{0.0};
    QAtomicInteger<int> queue_depth_cached = 0;
    double pending_frame_age = 0.0;
    uint64_t last_placebo_reset_ts = 0;
    uint64_t pending_frame_stored_us = 0;
    mutable QMutex pending_frame_age_mutex;
    bool startup_warmup_preserve_next_session_change = false;

    pl_cache placebo_cache = {};
    pl_log placebo_log = {};
    pl_vk_inst placebo_vk_inst = {};
    pl_vulkan placebo_vulkan = {};
    pl_opengl placebo_opengl = {};
    pl_swapchain placebo_swapchain = {};
    pl_renderer placebo_renderer = {};
    pl_queue placebo_queue = {};
    std::array<pl_tex, 8> placebo_tex{};
    VkSurfaceKHR surface = VK_NULL_HANDLE;
    int vk_decode_queue_index = -1;
    QSize swapchain_size;
    QThread *render_thread = {};
    bool owns_render_thread = false;
    QMutex render_schedule_mutex;
    QMutex placebo_state_mutex;
    QMutex placebo_swapchain_mutex;
    bool render_scheduled = false;
    bool render_pending = false;
    QAtomicInteger<int> render_pending_during_cycle = 0;
    QAtomicInteger<int> last_update_request_reason = 0;
    QAtomicInteger<int> queue_stored_frame_pending = 0;
    QAtomicInteger<int> pending_frame_submission_active = 0;
    QMutex pending_frame_mutex;
    struct PendingFrameEntry {
        AVFrame *frame = nullptr;
        double pts = 0.0;
        float duration = 0.0f;
        double queue_origin = 0.0;
        uint64_t stored_us = 0;
        bool synthetic_warmup = false;
    };
    AVFrame *pending_frame = nullptr;
    std::deque<PendingFrameEntry> pending_frame_overflow;
    bool pending_frame_synthetic_warmup = false;
    double pending_pts = 0.0;
    float pending_duration = 0.0f;
    double pending_frame_queue_origin = 0.0;
    QAtomicInteger<int> pending_frame_present = 0;
    QAtomicInteger<int> pending_frame_release_queued = 0;
    QAtomicInteger<qint64> pending_frame_release_queued_us = 0;
    QMutex reset_seed_mutex;
    AVFrame *reset_seed_frame = nullptr;
    double reset_seed_pts = 0.0;
    float reset_seed_duration = 0.0f;
    quint64 reset_seed_generation = 0;
    QAtomicInteger<quint64> snapshot_generation = 0;
    QAtomicInteger<quint64> pending_reset_snapshot_generation = 0;
    QAtomicInteger<quint64> last_reset_snapshot_generation = 0;
    QAtomicInteger<int> stream_session_active = 0;
    QMutex kept_frame_mutex;
    AVFrame *kept_frame = nullptr;
    double kept_frame_pts = 0.0;
    float kept_frame_duration = 0.0f;
    AVFrame *fallback_frame = nullptr;
    QAtomicInteger<int> swapchain_recreate_pending = 0;
    QAtomicInteger<int> vulkan_device_lost = 0;
    QAtomicInteger<int> renderer_cache_flush_pending = 0;
    QAtomicInteger<int> placebo_reset_pending = 0;
    QAtomicInteger<int> placebo_reset_preserve_timeline = 0;
    QAtomicInteger<int> reset_seed_capture_active = 0;
    QAtomicInteger<quint64> reset_seed_capture_generation = 0;
    QAtomicInteger<quint64> placebo_reset_throttle_generation = 0;
    QAtomicInteger<int> render_active = 0;
    QAtomicInteger<int> deferred_present_in_flight = 0;
    QAtomicInteger<int> startup_video_visible_pending = 0;
    QAtomicInteger<int> startup_first_real_frame_queued_pending_visibility = 0;
    QAtomicInteger<int> loading_transition_complete = 0;
    QAtomicInteger<int> startup_video_visible_refresh_pending = 0;
    QAtomicInteger<int> stats_overlay_active = 0;
    StatsOverlayWidget *stats_overlay_widget = nullptr;
    bool stats_overlay_visible = false;
    QAtomicInteger<quint64> startup_video_visible_generation = 0;
    bool startup_warmup_frame_active = false;
    // AnyPlay: спокійний старт гри (усе в потоці інтерфейсу)
    int startup_settle_state = 0;            // 0 — першого кадру гри ще не було, 1 — чекаємо рівну картинку, 2 — можна показувати
    int startup_settle_hold_ms = 0;          // скільки щонайменше тримати екран завантаження після першого кадру
    int startup_settle_streak = 0;           // кадрів поспіль без втрат і пауз
    int startup_settle_frames = 0;           // усього кадрів гри за час очікування
    int startup_settle_restarts = 0;         // скільки разів відлік починався знову
    int startup_settle_net_lost = 0;         // лічильник загублених у мережі кадрів на минулому кадрі
    qint64 startup_settle_last_frame_ms = 0;
    QElapsedTimer startup_settle_clock;      // від першого кадру гри
    // AnyPlay 115: на старті кадри, які декодер позначив зламаними (або до першого ключового), на екран не йдуть,
    // доки не прийде рівний (не довше kStartupCorruptHoldMs від першого такого кадру)
    QElapsedTimer startup_corrupt_clock;
    int startup_corrupt_dropped = 0;
    // AnyPlay: колірний простір вікна під час гри (лише потік малювання), див. render()
    struct pl_color_space stream_hint_last = {};
    bool stream_hint_last_valid = false;
    bool vulkan_deferred_swap_enabled = false;
    bool present_vsync_enabled = true;

#if QT_CONFIG(vulkan)
    QVulkanInstance *qt_vk_inst = {};
#endif
    QOpenGLContext *qt_gl_context = {};
    QOffscreenSurface *qt_gl_offscreen_surface = {};
    QQmlEngine *qml_engine = {};
    QQuickWindow *quick_window = {};
    QQuickRenderControl *quick_render = {};
    QQuickItem *quick_item = {};
    BufferedPlaybackPacerThread *buffered_pace_thread = {};
    DeferredPresentPacerThread *present_pace_thread = {};
    DeferredSwapThread *deferred_swap_thread = {};
    VkFormat quick_vk_format = VK_FORMAT_UNDEFINED;
    pl_tex quick_tex = {};
    QOpenGLFramebufferObject *quick_fbo = {};
    VkSemaphore quick_sem = VK_NULL_HANDLE;
    uint64_t quick_sem_value = 0;
    VkImage quick_vk_image = VK_NULL_HANDLE;
    bool quick_frame = false;
    QAtomicInteger<int> quick_need_sync = 0;
    QAtomicInteger<int> quick_need_render = 0;
    qint64 quick_begin_wait_last_us = 0;
    int quick_render_skip_next = 0;
    QAtomicInteger<int> update_pending = 0;
    QAtomicInteger<int> schedule_frame_mixer_active = 0;
    double source_frame_interval_ms = 16.6667;
    double stream_configured_frame_interval_ms = 16.6667;
    QAtomicInteger<qint64> last_schedule_update_us = 0;
    QAtomicInteger<qint64> last_render_dispatch_us = 0;
    QAtomicInteger<qint64> last_render_entry_us = 0;
    QAtomicInteger<qint64> last_render_idle_us = 0;
    QAtomicInteger<qint64> last_swap_return_us = 0;
    QAtomicInteger<qint64> last_present_complete_us = 0;
    QAtomicInteger<qint64> last_present_target_us = 0;
    QAtomicInteger<qint64> last_present_wakeup_target_us = 0;
    QAtomicInteger<qint64> swap_to_start_gap_estimate_us = 0;
    QAtomicInteger<qint64> start_frame_block_estimate_us = 0;
    QAtomicInteger<qint64> render_submit_estimate_us = 0;
    QAtomicInteger<int> surface_create_failures = 0;
    qint64 surface_create_failure_first_us = 0;
    QAtomicInteger<int> swapchain_start_failures = 0;
    qint64 swapchain_start_failure_first_us = 0;
    QAtomicInteger<int> buffered_timer_fired = 0;
    qint64 last_update_us = 0;
    qint64 next_buffered_update_us = 0;
    qint64 last_buffered_interval_us = 0;
    QString pending_renderer_fallback_reason;
    QAtomicInteger<int> vulkan_startup_confirmed = 0;
    VkPhysicalDeviceProperties vk_device_props = {};
    VkPhysicalDeviceDriverProperties vk_device_driver_props = {};
    pl_options renderparams_opts = {};
    bool renderparams_changed = false;
    const struct pl_hook *fsr_hook = nullptr;
    const struct pl_hook *sharp_hook = nullptr;   // 195: лише чіткість, без збільшення
    const struct pl_hook *fsrcnnx_hook_8 = nullptr;
    const struct pl_hook *fsrcnnx_hook_16 = nullptr;

    struct {
        PFN_vkGetDeviceProcAddr vkGetDeviceProcAddr;
#if defined(Q_OS_LINUX)
        PFN_vkCreateXcbSurfaceKHR vkCreateXcbSurfaceKHR;
        PFN_vkCreateWaylandSurfaceKHR vkCreateWaylandSurfaceKHR;
#elif defined(Q_OS_MACOS)
        PFN_vkCreateMetalSurfaceEXT vkCreateMetalSurfaceEXT;
#elif defined(Q_OS_WIN)
        PFN_vkCreateWin32SurfaceKHR vkCreateWin32SurfaceKHR;
#endif
        PFN_vkDestroySurfaceKHR vkDestroySurfaceKHR;
        PFN_vkWaitSemaphores vkWaitSemaphores;
        PFN_vkGetPhysicalDeviceQueueFamilyProperties vkGetPhysicalDeviceQueueFamilyProperties;
        PFN_vkGetPhysicalDeviceProperties2 vkGetPhysicalDeviceProperties2;
    } vk_funcs;

    friend class QmlBackend;
};
