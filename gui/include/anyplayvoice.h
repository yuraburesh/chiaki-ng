// 192: обробка голосу гравця перед трансляцією.
// Мікрофон відкрито напряму через SDL, тож ні система, ні браузер його не чистять. Через це глядач чув сам себе (його голос
// з колонок гравця знову потрапляв у мікрофон) і гру вдруге (її вже не прибрати повзунком), а самого гравця тихо.
// Тут: вирізаємо з мікрофона те, що щойно грали колонки (голоси глядачів і гра), приглушуємо шум і вирівнюємо гучність.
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

// Черга того, що пішло на колонки (моно). Пише потік відтворення, читає мікрофон.
class FarRing
{
public:
	FarRing() : buf_(kRate, 0) {}   // 1 с
	void push(const int16_t *pcm, size_t frames, int channels);
	void pop(int16_t *out, size_t frames);
	void clear();

private:
	std::mutex mutex_;
	std::vector<int16_t> buf_;
	size_t read_ = 0, fill_ = 0;
	bool primed_ = false;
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
	void playedGame(const int16_t *pcm, size_t frames, int channels) { if(open_.load(std::memory_order_relaxed)) game_.push(pcm, frames, channels); }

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
	FarRing voices_, game_;
	std::vector<int16_t> pending_;
	void *echo_ = nullptr;   // SpeexEchoState
	void *pre_ = nullptr;    // SpeexPreprocessState
	float floor_db_ = -70.0f;    // рівень тиші в кімнаті
	float speech_db_ = -34.0f;   // звичний рівень голосу гравця
	float gain_db_ = 14.0f;
	float last_gain_ = 0.0f;
	float duck_ = 1.0f;
	int far_hold_ = 0;           // скільки ще кадрів вважати, що глядач говорить
	int near_hold_ = 0, talk_hold_ = 0;
	float far_env_db_ = -100.0f; // гучність голосів глядачів останні ~300 мс
	float residual_db_ = 0.0f;   // скільки з неї лишається в мікрофоні після вирізання
	float game_env_db_ = -100.0f, game_residual_db_ = 0.0f;   // те саме для звуку гри
	bool learned_ = false;
};

Processor &processor();   // один на програму, живе до її кінця

}

#endif
