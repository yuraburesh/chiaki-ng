// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

#ifndef CHIAKI_STREAMSESSION_H
#define CHIAKI_STREAMSESSION_H

#include <chiaki/session.h>
#include "anyplayinput.h"
#include <chiaki/opusdecoder.h>
#include <chiaki/opusencoder.h>
#include <chiaki/ffmpegdecoder.h>

#if CHIAKI_LIB_ENABLE_PI_DECODER
#include <chiaki/pidecoder.h>
#endif

#if CHIAKI_GUI_ENABLE_SETSU
#include <setsu.h>
#include <chiaki/orientation.h>
#endif

#if CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE
#include <sdeck.h>
#include <chiaki/orientation.h>
#endif

// Using Q_OS_MACOS instead of __APPLE__ doesn't work for the necessary enums to be included
#ifdef __APPLE__
#include <macMicPermission.h>
#endif

#include "exception.h"
#include "sessionlog.h"
#include "controllermanager.h"
#include "settings.h"

#include <QObject>
#include <QPointer>
#include <QImage>
#include <QMouseEvent>
#include <QMutex>
#include <QTimer>
#include <QQueue>
#include <QElapsedTimer>
#include <QThread>
#include <QWaitCondition>
#include <QAtomicInteger>
#if CHIAKI_GUI_ENABLE_SPEEX
#include <QQueue>
#include <speex/speex_echo.h>
#include <speex/speex_preprocess.h>
#endif

class QKeyEvent;
class QWheelEvent;
class Settings;

class ChiakiException: public Exception
{
	public:
		explicit ChiakiException(const QString &msg) : Exception(msg) {};
};

#if CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE
typedef struct haptic_packet_t
{
   	int16_t haptic_packet[30];
    uint64_t timestamp;
} haptic_packet_t;

class SdeckHapticsWorker;
#endif

class AnyPlayBtHaptics;

	struct StreamSessionConnectInfo
	{
		Settings *settings;
		QMap<Qt::Key, int> key_map;
		Decoder decoder;
		QString hw_decoder;
		AVBufferRef *hw_device_ctx;
		QString audio_out_device;
		QString audio_in_device;
		uint32_t log_level_mask;
		bool log_sanitize = true;
		QString log_file;
		ChiakiTarget target;
		QString host;
		QString nickname;
		QByteArray regist_key;
		QByteArray morning;
		QString initial_login_pin;
		ChiakiConnectVideoProfile video_profile;
		double packet_loss_max;
		unsigned int audio_buffer_size;
		int audio_volume;
		bool fullscreen;
		bool zoom;
		bool stretch;
		bool enable_keyboard;
		bool keyboard_controller_enabled;
		bool mouse_touch_enabled;
		bool mouse_right_stick_enabled;
		int mouse_stick_horizontal;
		int mouse_stick_vertical;
		int mouse_stick_deadzone;
		bool enable_dualsense;
		bool auto_regist;
		float haptic_override;
		ChiakiDisableAudioVideo audio_video_disabled;
		RumbleHapticsIntensity rumble_haptics_intensity;
		bool buttons_by_pos;
		QStringList remapped_pads;   // AnyPlay: VID:PID геймпадів, де гравець сам переставив кнопки
		bool enable_idr_on_fec_failure;
		bool start_mic_unmuted;
		bool port_guessing_enabled;
		int port_guess_count;
		int port_guess_socket_count;
#if CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE
		bool vertical_sdeck;
		bool enable_steamdeck_haptics;
#endif
#if CHIAKI_GUI_ENABLE_SPEEX
		bool speech_processing_enabled;
		int32_t noise_suppress_level;
		int32_t echo_suppress_level;
#endif
		QString duid;
		QString psn_token;
		QString psn_account_id;
		uint16_t dpad_touch_increment;
		uint dpad_touch_shortcut1;
		uint dpad_touch_shortcut2;
		uint dpad_touch_shortcut3;
		uint dpad_touch_shortcut4;

	StreamSessionConnectInfo() {}
	StreamSessionConnectInfo(
			Settings *settings,
			ChiakiTarget target,
			QString host,
			QString nickname,
			QByteArray regist_key,
			QByteArray morning,
			QString initial_login_pin,
			QString duid,
			bool auto_regist,
			bool fullscreen,
			bool zoom,
			bool stretch);
};

struct MicBuf
{
	int16_t *buf;
	uint32_t size_bytes;
	uint32_t current_byte;
};

class StreamSession : public QObject
{
	friend class StreamSessionPrivate;

	Q_OBJECT
	Q_PROPERTY(QString host READ GetHost CONSTANT)
	Q_PROPERTY(bool connected READ GetConnected NOTIFY ConnectedChanged)
	Q_PROPERTY(int networkRttMs READ GetNetworkRttMs NOTIFY ConnectedChanged)	// 195: дорога до приставки й назад, мс
	Q_PROPERTY(double measuredBitrate READ GetMeasuredBitrate NOTIFY MeasuredBitrateChanged)
	// AnyPlay: false, поки чесного виміру ще немає (перші секунди гри): індикатор замість числа пише «вимірюю»
	Q_PROPERTY(bool measuredBitrateReady READ GetMeasuredBitrateReady NOTIFY MeasuredBitrateReadyChanged)
	// AnyPlay: «віддача на екрані» — сила вібрації 0..1 з плавним згасанням (0, коли вимкнено або грають геймпадом)
	Q_PROPERTY(double rumbleLevel READ GetRumbleLevel NOTIFY RumbleLevelChanged)
	Q_PROPERTY(double averagePacketLoss READ GetAveragePacketLoss NOTIFY AveragePacketLossChanged)
	// AnyPlay: приставка знизила якість під час гри (0 ні, 1 схоже на те за швидкістю, 2 так, менша роздільність);
	// повертає її лише нове підключення
	Q_PROPERTY(int qualityDrop READ GetQualityDrop NOTIFY QualityDropChanged)
	Q_PROPERTY(bool muted READ GetMuted WRITE SetMuted NOTIFY MutedChanged)
	Q_PROPERTY(bool cantDisplay READ GetCantDisplay NOTIFY CantDisplayChanged)
	Q_PROPERTY(int framesLost READ GetFramesLost NOTIFY FramesLostChanged)
	Q_PROPERTY(QString controlProfile READ GetControlProfile NOTIFY ControlProfileChanged)
	Q_PROPERTY(bool gamepadMode READ GetGamepadMode NOTIFY GamepadModeChanged)
	// AnyPlay 196: геймпад, яким зараз грають, підписаний інакше, ніж кнопки в грі (Xbox: Y замість △)
	Q_PROPERTY(bool padLabels READ HasPadLabels NOTIFY PadLabelsChanged)
	// AnyPlay input4: злам машини з клавіатури (V) — {active, angle, offset, rumble, tip} для підказки на екрані
	Q_PROPERTY(QVariantMap anyplayMinigame READ GetAnyplayMinigame NOTIFY AnyplayMinigameChanged)

	private:
		SessionLog log;
		ChiakiSession session;
		ChiakiOpusDecoder opus_decoder;
		ChiakiAudioSink anyplay_opus_sink;   // AnyPlay 118: справжній приймач Opus (декодер); перед ним — копія для трансляції
		ChiakiOpusEncoder opus_encoder;
		bool connected;
		bool muted;
		bool mic_connected;
		bool port_guessing_enabled;
		int port_guess_count;
		int port_guess_socket_count;
#ifdef Q_OS_MACOS
		bool mic_authorization;
#endif
		bool allow_unmute;
		int input_block;
		QString host;
		int audio_volume;
		double measured_bitrate = 0;
		// AnyPlay: вимір швидкості потоку вважаємо чесним лише після другого звіту приставки й кількох секунд гри
		bool measured_bitrate_ready = false;
		QAtomicInteger<int> video_frames_started{0};   // 1 — декодер уже віддав перший кадр
		QElapsedTimer bitrate_ready_clock;
		double bitrate_ready_last = 0;
		int bitrate_ready_reports = 0;
		void UpdateMeasuredBitrateReady();
		// AnyPlay: «віддача на екрані». Вібрацію пишуть потоки мережі, читає потік інтерфейсу разом з кадром гри.
		Settings *anyplay_settings = nullptr;
		QAtomicInteger<int> screen_rumble_on{0};        // налаштування ввімкнено і зараз грають клавіатурою й мишею
		QAtomicInteger<int> screen_rumble_state{0};     // класична вібрація: останнє значення моторів, 0..255
		QAtomicInteger<qint64> screen_rumble_state_ms{0};
		QAtomicInteger<int> screen_rumble_peak{0};      // тактильний звук DualSense: найбільша середня гучність від минулого кадру
		double rumble_level = 0;                        // згладжене значення 0..1
		double rumble_level_shown = 0;                  // те, що віддано в QML (кроками)
		qint64 rumble_tick_ms = 0;
		qint64 rumble_emit_ms = 0;
		qint64 rumble_trackpad_ms = 0;
		void UpdateScreenRumbleEnabled();
		double average_packet_loss = 0;
		int quality_drop = 0;
		int32_t frames_lost = 0;
		int32_t pending_frames_lost = 0;
		// AnyPlay: «кадр позначено зламаним» від декодера — запобіжник, якщо декодер позначає так усе підряд
		QAtomicInteger<qint64> corrupt_flag_window_start_ms = 0;
		QAtomicInteger<qint64> corrupt_flag_last_ms = 0;
		QAtomicInteger<int> corrupt_flag_window_count = 0;
		QAtomicInteger<int> corrupt_flag_ignored = 0;
		quint32 last_idr_requests_total = 0;
		double packet_loss_max = 0;
		QList<double> packet_loss_history;
		QAtomicInteger<quint64> decoder_flush_generation{0};
		bool cant_display = false;
		int haptics_handheld;
		float rumble_multiplier;
		int ps5_rumble_intensity;
		int ps5_trigger_intensity;
		uint8_t led_color[3];
		uint8_t player_index;
		QHash<int, Controller *> controllers;
#if CHIAKI_GUI_ENABLE_SETSU
		Setsu *setsu;
		QMap<QPair<QString, SetsuTrackingId>, uint8_t> setsu_ids;
		ChiakiControllerState setsu_state;
		SetsuDevice *setsu_motion_device;
		ChiakiOrientationTracker orient_tracker;
		ChiakiAccelNewZero setsu_accel_zero, setsu_real_accel;
		bool orient_dirty;
#endif

#if CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE
		SDeck *sdeck;
		QMutex sdeck_mutex;
		QThread *sdeck_haptics_thread = nullptr;
		SdeckHapticsWorker *sdeck_haptics_worker = nullptr;
		ChiakiControllerState sdeck_state;
		bool enable_steamdeck_haptics;
		ChiakiOrientationTracker sdeck_orient_tracker;
		ChiakiAccelNewZero sdeck_accel_zero, sdeck_real_accel;
		bool sdeck_orient_dirty;
		bool vertical_sdeck;
#endif
		QQueue<uint16_t> rumble_haptics;
		bool rumble_haptics_connected;
		bool rumble_haptics_on;
		float PS_TOUCHPAD_MAX_X, PS_TOUCHPAD_MAX_Y;
		ChiakiControllerState keyboard_state;
		AnyPlayInput *anyplay = nullptr; // AnyPlay: game-style keyboard/mouse profiles (replaces key_map)
		// AnyPlay: чим клієнт керує просто зараз — геймпадом чи клавіатурою з мишкою (перемикається само, за останнім натисканням)
		bool gamepad_mode = false;
		APPadStyle pad_style = APPadStyle::Same;    // геймпад, на якому натискали востаннє
		QPointer<Controller> pad_style_of;
		bool pad_by_position = false;
		QStringList pad_remapped;
		void UpdatePadStyle(Controller *used);
		void SetGamepadMode(bool gamepad);
		// AnyPlay: кнопка геймпада для меню AnyPlay. Create (Share) тримають 1 с → AnyPlayMenuRequested; поки вирішуємо,
		// Create на приставку не йде (інакше вона робила б знімок), коротке натискання віддаємо їй потім як тап.
		// L3 + R3 разом 1 с — запасний варіант (перемикач menu_sticks).
		bool menu_share_held = false;
		bool menu_share_consumed = false;
		bool menu_sticks_held = false;
		// 191: Create + △ — одразу карта GTA VI (AnyPlayMapRequested). △ на приставку не йде, поки його тримають після комбінації
		bool menu_map_held = false;
		bool menu_map_enabled = false;   // 192: лише в GTA VI (SetMapCombo); в інших іграх △ і Create йдуть на приставку
		bool menu_pyramid_before = false;   // △ уже тримали, коли натиснули Create: це не комбінація
		QTimer menu_hold_timer;
		ChiakiControllerState menu_tap_state;
		ChiakiControllerState route_state;
		bool route_active = false;
		void UpdateMenuButton(uint32_t buttons);
		bool cmd_pending = false;   // Cmd is down and not sent yet: it may be the start of Cmd+O
		bool cmd_forwarded = false; // Cmd press was sent to the game, so its release must be sent too
		bool shift_pending = false; // 14.12: Shift pressed while Cmd is pending: may be Cmd+Shift+3/4/5 (macOS screenshot)
		bool shift_with_cmd = false; // 14.12: Shift was pressed during this Cmd hold: releasing Cmd is not a PS tap
		bool sys_combo = false;     // 14.12: a macOS screenshot shortcut is held: nothing goes to the game until Cmd is up
		ChiakiControllerState touch_state;
		QMap<int, uint8_t> touch_tracker;
		int8_t mouse_touch_id;
		ChiakiControllerState dpad_touch_state;
		uint16_t dpad_touch_increment;
		float trigger_override;
		float haptic_override;
		bool keyboard_controller_enabled;
		bool mouse_touch_enabled;
		bool mouse_right_stick_enabled;
		bool dpad_regular;
		bool dpad_regular_touch_switched;
		uint dpad_touch_shortcut1;
		uint dpad_touch_shortcut2;
		uint dpad_touch_shortcut3;
		uint dpad_touch_shortcut4;
		int8_t dpad_touch_id;
		QPair<uint16_t, uint16_t> dpad_touch_value;
		QTimer *dpad_touch_timer, *dpad_touch_stop_timer;
		QElapsedTimer double_tap_timer;
		RumbleHapticsIntensity rumble_haptics_intensity;
		bool start_mic_unmuted;
		bool session_started;

		ChiakiFfmpegDecoder *ffmpeg_decoder;
		void TriggerFfmpegFrameAvailable();
#if CHIAKI_LIB_ENABLE_PI_DECODER
		ChiakiPiDecoder *pi_decoder;
#endif

		QString audio_out_device_name;
		QString audio_in_device_name;
		SDL_AudioDeviceID audio_out;
		SDL_AudioDeviceID audio_in;
		size_t audio_out_sample_size;
		QMutex audio_out_ring_mutex;
		QByteArray audio_out_ring_buf;
		size_t audio_out_ring_read_pos = 0;
		size_t audio_out_ring_write_pos = 0;
		size_t audio_out_ring_fill = 0;
		bool audio_out_overflow_logged = false;
		QMutex audio_out_drain_mutex;
		QWaitCondition audio_out_drain_wait;
		QThread *audio_out_drain_thread = nullptr;
		bool audio_out_drain_thread_running = false;
		bool audio_out_drain_requested = false;
		size_t haptics_buffer_size;
		unsigned int audio_buffer_size;
		ChiakiHolepunchSession holepunch_session;
#if CHIAKI_GUI_ENABLE_SPEEX
		SpeexEchoState *echo_state;
		SpeexPreprocessState *preprocess_state;
		bool speech_processing_enabled;
		SDL_AudioCVT mic_speex_cvt;
		SDL_AudioCVT echo_speex_cvt;
		uint8_t *echo_resampler_buf, *mic_resampler_buf;
		QMutex echo_to_cancel_mutex;
		QQueue<QByteArray> echo_to_cancel;
#endif
		SDL_AudioDeviceID haptics_output;
		// A connected controller restarts the retries; older ones stop
		quint64 haptics_retry_generation = 0;
		size_t haptics_retry_attempt = 0;
		SDL_AudioCVT haptics_cvt;
		uint8_t *haptics_resampler_buf;
		// AnyPlay: тактильний звук у DualSense через Bluetooth (дрібні клацання, як з приставки)
		AnyPlayBtHaptics *bt_haptics = nullptr;
		quint64 bt_haptics_generation = 0;
		MicBuf mic_buf;
		QMutex mic_ring_mutex;
		QByteArray mic_ring_buf;
		size_t mic_ring_read_pos = 0;
		size_t mic_ring_write_pos = 0;
		size_t mic_ring_fill = 0;
		bool mic_ring_drain_queued = false;
		bool mic_ring_overflow_logged = false;
		QAtomicInteger<bool> mic_active = true;
		QMap<Qt::Key, int> key_map;
		QElapsedTimer connect_timer;

		void StartAudioOutDrainThread();
		void StopAudioOutDrainThread();
		void AudioOutDrainThreadMain();
		void QueueAudioOutData(const QByteArray &audio_data);
		void DrainAudioOutRingBuffer();
		void PushAudioFrame(int16_t *buf, size_t samples_count);
		void PushHapticsFrame(uint8_t *buf, size_t buf_size);
		void CantDisplayMessage(bool cant_display);
		ChiakiErrorCode InitiatePsnConnection(QString psn_token);
#ifdef Q_OS_MACOS
		void SetMicAuthorization(Authorization authorization);
#endif
#if CHIAKI_GUI_ENABLE_SETSU
		void HandleSetsuEvent(SetsuEvent *event);
#endif
#if CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE
		void HandleSDeckEvent(SDeckEvent *event);
#endif
		void AdjustAdaptiveTriggerPacket(uint8_t *buf, uint8_t type);
		void WaitHaptics();
		void RetryHaptics(quint64 generation);

	private slots:
		void InitAudio(unsigned int channels, unsigned int rate);
		void InitMic(unsigned int channels, unsigned int rate);
		void InitHaptics();
		void Event(ChiakiEvent *event);
		void DisconnectHaptics();
		void ConnectHaptics();
		void StartBtHaptics(quint64 generation);
		void StopBtHaptics();
#if CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE
		void ConnectSdeckHaptics();
		void StopSdeckHaptics();
#endif
		void QueueRumbleHaptics(uint16_t strength);
		void ConnectRumbleHaptics();

	public:
		explicit StreamSession(const StreamSessionConnectInfo &connect_info, QObject *parent = nullptr);
		~StreamSession();

		bool IsConnected()	{ return connected; }
		bool IsConnecting()	{ return connect_timer.isValid(); }

		void Start();
		void Stop();
		void GoToBed();
	Q_INVOKABLE bool RequestIDR();
	// AnyPlay 118: ключовий кадр для глядачів трансляції — запит до приставки БЕЗ очікування в приймачі гравця
	// (RequestIDR тримає P-кадри до ключового, і картинка гравця на мить зупинялась би)
	Q_INVOKABLE void RequestLiveKeyframe();
		void ToggleMute();
		void SetLoginPIN(const QString &pin);
		void GoHome();
		QString GetHost() { return host; }
		bool GetConnected() { return connected; }
		double GetMeasuredBitrate()	{ return measured_bitrate; }
		bool GetMeasuredBitrateReady() const	{ return measured_bitrate_ready; }
		double GetRumbleLevel() const	{ return rumble_level_shown; }
		// AnyPlay: «віддача на екрані» — рахує силу вібрації; викликається в потоці інтерфейсу з кожним кадром гри,
		// тому зміна потрапляє на екран разом з кадром і окремих перемальовувань не додає
		void TickScreenRumble();
		double GetAveragePacketLoss()	{ return average_packet_loss; }
		int GetQualityDrop() const	{ return quality_drop; }
		quint64 DecoderFlushGeneration() const { return decoder_flush_generation.loadRelaxed(); }
		int GetFramesLost()		{ return frames_lost; }
		// AnyPlay К14: скільки разів просили ключовий кадр і скільки помилок декодера (від початку гри)
		quint32 GetIdrRequestsTotal();
		int GetNetworkRttMs() const;	// 195: дорога до приставки й назад, мс (виміряно на старті гри); -1 — невідомо
		quint32 GetDecodeErrorsTotal();
		// AnyPlay: декодер зламав картинку — просимо ключовий кадр (з будь-якого потоку)
		void ReportVideoCorrupt(const char *reason, bool decoder_error);
		bool GetMuted()	{ return muted; }
		void SetMuted(bool enable)	{ if (enable != muted) ToggleMute(); }
		void SetAudioVolume(int volume) { audio_volume = volume; }
		bool GetCantDisplay()	{ return cant_display; }
		ChiakiErrorCode ConnectPsnConnection(QString duid, bool ps5);
		/** AnyPlay 155: зовнішня адреса приставки з обміну через PSN (порожньо — невідома) */
		QString PsnConsoleAddr();
		void CancelPsnConnection(bool stop_thread);

		ChiakiLog *GetChiakiLog()				{ return log.GetChiakiLog(); }
		QList<Controller *> GetControllers()	{ return controllers.values(); }
		ChiakiFfmpegDecoder *GetFfmpegDecoder()	{ return ffmpeg_decoder; }
#if CHIAKI_LIB_ENABLE_PI_DECODER
		ChiakiPiDecoder *GetPiDecoder()	{ return pi_decoder; }
#endif
		void HandleKeyboardEvent(QKeyEvent *event);
		void HandleTouchEvent(QTouchEvent *event, qreal width, qreal height);
		void HandleDpadTouchEvent(ChiakiControllerState *state, bool placeholder = false);
		void HandleMouseReleaseEvent(QMouseEvent *event);
		void HandleMousePressEvent(QMouseEvent *event);
		void HandleMouseMoveEvent(QMouseEvent *event, qreal width, qreal height);
		bool HandleMouseWheelEvent(QWheelEvent *event);
		void HandleMouseDeltaEvent(qreal dx, qreal dy);
		void ResetMouseRightStick();
		bool GetMouseRightStickEnabled() const { return mouse_right_stick_enabled; }
		QString GetControlProfile() const { return anyplay ? anyplay->StatusText() : QString(); }
		// AnyPlay: розкладку змінили під час гри — перечитати її без перепідключення
		Q_INVOKABLE void reloadControls() { if(anyplay) { anyplay->Load(); SendFeedbackState(); emit ControlProfileChanged(); } }
		bool GetGamepadMode() const { return gamepad_mode; }
		bool HasPadLabels() const { return pad_style != APPadStyle::Same; }
		// як кнопка гри підписана на геймпаді гравця (порожньо: так само)
		QString PadLabelFor(const QString &button) const { return QString::fromLatin1(APPadLabel(pad_style, button.toLatin1().constData())); }
		// 180: на екрані підказка гри з L2/R2 (міні-гра) — автоматика транспорту не вмикає «Транспорт»
		void NoteTriggerPrompt() { if(anyplay && !gamepad_mode) anyplay->NoteTriggerPrompt(); }
		void NoteScrollPrompt() { if(anyplay && !gamepad_mode) anyplay->NoteScrollPrompt(); }
		void NoteDpadPrompt() { if(anyplay && !gamepad_mode) anyplay->NoteDpadPrompt(); }
		void NoteReelPrompt() { if(anyplay && !gamepad_mode) anyplay->NoteReelPrompt(); }
		void NoteActivityPrompt() { if(anyplay && !gamepad_mode) anyplay->NoteActivityPrompt(); }
		// «Підказки клавіш»: назви всіх клавіш для кнопки геймпада в поточному режимі («Ctrl», «Backspace»), порожньо — нема
		QStringList KeyHintsFor(const QString &button) const
		{
			QStringList names;
			if(anyplay)
				for(const QString &key : anyplay->KeysForButton(button))
					names << AnyPlayInput::DisplayName(key);
			return names;
		}
		QVariantMap GetAnyplayMinigame() const { return anyplay && !gamepad_mode ? anyplay->MinigameState() : QVariantMap(); }
		bool AnyPlayControlsActive() const { return anyplay != nullptr; }
		bool AnyPlayKeyFree(const QString &name) const { return !anyplay || !anyplay->KeyUsed(name); }
		// 192: чи забирати Create + △ для карти GTA VI (Chiaki.cloud.gta6; оновлює QmlBackend)
		void SetMapCombo(bool enabled) { menu_map_enabled = enabled; }
		// 191 «Маршрут у грі»: поки програма сама веде курсор на карті гри, на приставку йде лише її стан
		void SetRouteState(const ChiakiControllerState &state) { route_state = state; route_active = true; SendFeedbackState(); }
		void EndRoute() { if(!route_active) return; route_active = false; chiaki_controller_state_set_idle(&route_state); SendFeedbackState(); }
		// клієнт сам щось тисне (кнопки, стіки, курки, клавіші) — маршрут не бореться з ним, а зупиняється
		bool PhysicalInputBusy() const;
		ChiakiControllerState mouse_state;
		qreal mouse_accum_x = 0;
		qreal mouse_accum_y = 0;
		float mouse_gain_x = 1.0f;
		float mouse_gain_y = 1.0f;
		float mouse_stick_deadzone = 0.0f;
		qreal mouse_smooth_x = 0;
		qreal mouse_smooth_y = 0;
		QElapsedTimer mouse_tick_clock;
		// AnyPlay: колесо — один крок на поділку (120); тачпад і плавні колеса шлють багато дрібних кроків
		int anyplay_wheel_accum = 0;
		QElapsedTimer anyplay_wheel_clock;
		void UpdateMouseRightStick();
#if CHIAKI_GUI_ENABLE_SPEEX
		bool ProcessMicFrame(int16_t *echo_buf);
#endif
		void QueueMicData(const uint8_t *micdata, size_t micdata_size);
		void DrainMicRingBuffer();
		void ReadMic(const QByteArray &micdata);

		void BlockInput(bool block) { if(block && anyplay) anyplay->ReleaseAll(); input_block = block ? 1 : 2; SendFeedbackState(); }
		void ReleaseAnyPlayInputs() { if(anyplay) anyplay->ReleaseAll(); }
		// AnyPlay (Mac): Cmd was the start of a shortcut (Cmd+O), not a tap of the key bound to Cmd
		void CancelAnyPlayModifierTap() { cmd_pending = false; }

	signals:
		void FfmpegFrameAvailable();
		void RumbleHapticPushed(uint16_t strength);
#if CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE
		void SdeckHapticPushed(haptic_packet_t packetl, haptic_packet_t packetr);
#endif
		void DualSenseIntensityChanged(uint8_t intensity);
		void SessionQuit(ChiakiQuitReason reason, const QString &reason_str);
		void LoginPINRequested(bool incorrect);
		void DataHolepunchProgress(bool finished);
		void AutoRegistSucceeded(const ChiakiRegisteredHost &host);
		void NicknameReceived(QString nickname);
		void ConnectedChanged();
		void MeasuredBitrateChanged();
		void MeasuredBitrateReadyChanged();
		void RumbleLevelChanged();
		void AveragePacketLossChanged();
		void QualityDropChanged();
		void FramesLostChanged();
		void MutedChanged();
		void CantDisplayChanged(bool cant_display);
		void FecFailure();
		void ControlProfileChanged();
		void GamepadModeChanged();
		void PadLabelsChanged();
		void AnyplayMinigameChanged();
		// AnyPlay: гравець утримав Create (Share) на геймпаді: відкрити або закрити меню AnyPlay
		void AnyPlayMenuRequested();
		// 191: Create + △ на геймпаді: відкрити або закрити карту GTA VI
		void AnyPlayMapRequested();

	private slots:
		void UpdateGamepads();
		void ControllerStateChanged();
		void DpadSendFeedbackState();
		void SendFeedbackState();
		bool IsMouseInputMapped(MouseKey mouse_key) const;
		bool HandleMappedMouseInput(MouseKey mouse_key, bool pressed);
		void ApplyMappedButton(int button, bool press_event);
};

Q_DECLARE_METATYPE(ChiakiQuitReason)
#if CHIAKI_GUI_ENABLE_STEAMDECK_NATIVE
Q_DECLARE_METATYPE(haptic_packet_t)
#endif

#endif // CHIAKI_STREAMSESSION_H
