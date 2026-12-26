// 192: обробка голосу гравця перед трансляцією.
// Мікрофон відкрито напряму через SDL, тож ні система, ні браузер його не чистять. Через це глядач чув сам себе (його голос
// з колонок гравця знову потрапляв у мікрофон) і гру вдруге (її вже не прибрати повзунком), а самого гравця тихо.
// Тут: вирізаємо з мікрофона те, що щойно грали колонки (голоси глядачів і гра), приглушуємо шум і вирівнюємо гучність.
// 195: на справжньому ноутбуці гра з колонок буває гучніша за голос, а маленькі колонки ще й спотворюють її, тож самого
// вирізання замало. Додано: точний відлік того, що колонки вже зіграли (FarTrack), спектральне приглушення залишку гри
// (Residual) і тиша в ефірі, поки гравець мовчить, як у Google Meet чи Discord.
#ifndef ANYPLAYVOICE_H
#define ANYPLAYVOICE_H

#include <atomic>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <mutex>
#include <vector>

namespace anyplayvoice
{

const int kRate = 48000;
const int kFrame = 960;   // 20 мс

// Те, що пішло на колонки (моно). Пише потік відтворення, читає мікрофон. Місце читання прив'язане до того, скільки
// пристрій уже справді забрав: черга гри то росте, то зникає, і без цього «зразок» не збігався з почутим.
class FarTrack
{
public:
	FarTrack() : buf_(kRate, 0) {}   // 1 с
	void push(const int16_t *pcm, size_t frames, int channels);
	// ahead — скільки семплів з черги пристрій ще не зіграв; lag — запас, коли черги не видно (голоси)
	void pop(int16_t *out, size_t frames, size_t ahead, size_t lag);
	void clear();

private:
	std::mutex mutex_;
	std::vector<int16_t> buf_;
	int64_t written_ = 0, read_ = 0;
	int errs_[8] = {};
	int err_n_ = 0;
};

// Приглушення залишку: за тим, як гучність у смугах мікрофона йде слідом за колонками, вчимося, скільки гри туди
// потрапляє, і прибираємо смуги, де немає нічого, крім неї. Працює і зі спотвореннями, яких вирізання не бере.
class Residual
{
public:
	static const int kN = 1024, kHop = 480, kBands = 24, kLags = 26;   // затримка до 260 мс
	Residual();
	void reset();
	// 480 семплів мікрофона й двох зразків; на виході чисті 480 семплів (із запізненням 10 мс)
	void hop(float *mic, const float *far_voice, const float *far_game, bool talking);
	float nearDb() const { return near_db_; }     // наскільки почуте гучніше за очікуваний залишок колонок
	bool learning() const { return ref_[1].corr > 0.5f && ref_[1].pace > 0.8f; }   // перші секунди з грою в колонках: до голосу вимогливіші
	float farDb() const { return far_db_; }       // очікуваний залишок колонок у мікрофоні

private:
	struct Ref
	{
		float in[kHop] = {};
		float hist[kLags + 1][kBands];             // спектр зразка за останні 270 мс, дБ
		float env[kLags + 1];                      // його загальна гучність
		float leak[kBands];                        // скільки доходить до мікрофона, дБ
		float tail[kBands];                        // відлуння кімнати
		float mx[kLags], my[kLags], xx[kLags], xy[kLags], yy[kLags];
		int lag = 6, head = 0;
		float corr = 0;
		float pace = 1;                            // навчання: спершу швидко, далі спокійно, щоб не бігти за голосом
	};
	void spectrum(const float *prev, const float *cur, float *re, float *im) const;
	void bands(const float *re, const float *im, float *out_db) const;
	void track(Ref &r, const float *x, const float *mic_db, float mic_env, float *pred);

	Ref ref_[2];
	float mic_[kHop], ola_[kHop], gain_[kBands];
	float window_[kHop * 2];
	int band_of_[kN / 2 + 1];
	float near_db_ = 0, far_db_ = -100;
};

class Processor
{
public:
	Processor() = default;
	~Processor() { close(); }
	Processor(const Processor &) = delete;
	Processor &operator=(const Processor &) = delete;

	void open();    // перед ввімкненням мікрофона
	void close();   // після вимкнення (колбек мікрофона вже не працює)
	void setUserGain(float g) { user_gain_.store(g); }   // повзунок «Гучність мікрофона»

	// що зараз грають колонки; коли мікрофон вимкнено, нічого не робить
	void playedVoices(const int16_t *stereo, size_t frames) { if(open_.load(std::memory_order_relaxed)) voices_.push(stereo, frames, 2); }
	// гра: що поставлено в чергу пристрою; годинник каже, скільки семплів (на канал) з неї ще не зіграно
	void queuedGame(const int16_t *pcm, size_t frames, int channels) { if(open_.load(std::memory_order_relaxed)) game_.push(pcm, frames, channels); }
	void setGameClock(std::function<size_t()> ahead);

	// сирий звук мікрофона (моно 48 кГц) → готові кадри по 20 мс
	void process(const int16_t *pcm, size_t frames, const std::function<void(const int16_t *, size_t)> &out);

	static bool hasEchoCancel();
	float gainDb() const { return shown_gain_db_.load(); }     // для журналу
	float speechDb() const { return shown_speech_db_.load(); }

private:
	void frame(int16_t *pcm);

	std::atomic<bool> open_{ false };
	std::atomic<float> user_gain_{ 1.0f };
	std::atomic<float> shown_gain_db_{ 0.0f }, shown_speech_db_{ 0.0f };
	FarTrack voices_, game_;
	std::mutex clock_mutex_;
	std::function<size_t()> game_ahead_;
	Residual residual_;
	std::vector<int16_t> pending_;
	void *echo_ = nullptr;   // SpeexEchoState
	void *pre_ = nullptr;    // SpeexPreprocessState
	int16_t delay_[2][kFrame] = {};   // 40 мс запасу: встигаємо відкритись до першого складу
	float floor_db_ = -70.0f;    // рівень тиші в кімнаті
	float speech_db_ = -34.0f;   // звичний рівень голосу гравця
	float gain_db_ = 14.0f;
	float last_gain_ = 0.0f;
	float duck_ = 0.0f;
	int near_run_ = 0, talk_hold_ = 0;
	bool learned_ = false;
};

Processor &processor();   // один на програму, живе до її кінця

}

#endif
