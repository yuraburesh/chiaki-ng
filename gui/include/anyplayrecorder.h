// AnyPlay 188: запис гри у файл на комп'ютері ведучого (кнопка «Записати» в трансляції).
// Відео не перекодовується: у файл ідуть ті самі кадри H.264/H.265 з PS5, що й у гру та глядачам. Звук гри (Opus)
// перекодовується в AAC, щоб файл відкривався всюди (QuickTime на Mac, «Кіно й ТБ» на Windows, телефони).
// Файл — фрагментований MP4: навіть якщо програма закриється посеред запису, записане до того відкривається.
// Потоки chiaki лише кладуть байти в чергу; запис на диск у власному потоці, тож гра не гальмує.
#pragma once

#include "anyplaylivemedia.h"

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace anyplaylive {

class Recorder
{
public:
	Recorder();
	~Recorder();
	// path — повний шлях до .mp4; header — SPS/PPS гри (без нього запис чекає перший заголовок у потоці)
	bool start(const std::string &path, const StreamHeader &header, std::string *err);
	void stop();   // дописує файл і закриває (чекає потік)
	bool running() const { return running_.load(); }

	// з потоків chiaki (дешево)
	void pushVideo(const uint8_t *data, size_t size, int64_t us);
	void pushHeader(const StreamHeader &h);
	void pushAudio(const uint8_t *data, size_t size, uint32_t samples, int64_t us);

	std::atomic<int64_t> bytes{0};       // скільки вже записано у файл
	std::atomic<int64_t> duration_us{0};
	std::atomic<bool> waiting_key{true};
	std::atomic<int64_t> last_push_us{0};   // коли прийшов останній кадр (гра закінчилась — запис закриваємо)
	std::string error() const;

private:
	struct Item
	{
		int kind = 0;   // 0 відео, 1 звук, 2 заголовок
		std::vector<uint8_t> data;
		int64_t us = 0;
		uint32_t samples = 0;
	};
	void run();
	struct Impl;
	Impl *impl_ = nullptr;
	std::thread thread_;
	std::mutex mutex_;
	std::condition_variable cv_;
	std::deque<Item> queue_;
	size_t queued_bytes_ = 0;
	std::atomic<bool> running_{false};
	bool quit_ = false;
	mutable std::mutex err_mutex_;
	std::string error_;
};

} // namespace anyplaylive
