// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

// AnyPlay: тактильна віддача DualSense через Bluetooth, як при грі прямо з приставки.
//
// PS5 надсилає вібрацію не як «мотори», а як звук для двох котушок (3000 Гц, стерео). Через USB його грає
// звуковий пристрій джойстика, а через Bluetooth chiaki-ng досі перетворював звук на грубе «гудіння моторів»,
// і дрібні клацання (гортання телефону в GTA VI) губились. Тут цей звук іде в джойстик напряму звітом HID 0x32,
// як це робить сама приставка.
//
// Формат звіту з відкритого дослідження SAxense (Sdore, https://apps.sdore.me/SAxense,
// https://github.com/egormanga/SAxense): 141 байт, у ньому пакет 0x11 (лічильник) і пакет 0x12 з 64 знаковими
// 8-бітними відліками (32 стерео-кадри, 10,67 мс), у кінці CRC32 із зерном 0xA2.

#ifndef ANYPLAY_BT_HAPTICS_H
#define ANYPLAY_BT_HAPTICS_H

#include <chiaki/log.h>

#include <atomic>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <deque>
#include <functional>
#include <mutex>
#include <thread>
#include <vector>

class AnyPlayBtHaptics
{
	public:
		explicit AnyPlayBtHaptics(ChiakiLog *log);
		~AnyPlayBtHaptics();

		// Шукає DualSense, під'єднані через Bluetooth, і запускає потік надсилання. true, якщо знайдено хоча б один.
		bool Start();
		// Для тесту: замість джойстика звіти отримує writer (false — «джойстик відпав»)
		using Writer = std::function<bool(const uint8_t *report, size_t size)>;
		bool StartWithWriter(Writer writer);
		void Stop();
		bool IsActive() const { return active.load(); }

		// Кадр тактильного звуку з PS5: стерео int16, 3000 Гц. gain — множник (налаштування сили віддачі).
		void Push(const int16_t *stereo, size_t frames, float gain);

		// Складає один звіт 0x32 (141 байт) з 64 відліків (32 стерео-кадри). Відкрито для тесту.
		static void BuildReport(uint8_t *report, const int8_t *samples, uint8_t counter);
		static uint32_t Crc32(const uint8_t *data, size_t size);
		static int8_t ToSample(int16_t v, float gain);

		static constexpr size_t ReportSize = 141;
		static constexpr size_t SamplesPerReport = 64;   // 32 стерео-кадри
		static constexpr int SampleRate = 3000;

	private:
		void Run();
		size_t WriteAll(const uint8_t *report);

		ChiakiLog *log;
		std::vector<void *> devices;                       // SDL_hid_device *
		Writer test_writer;
		std::thread thread;
		std::mutex mutex;
		std::condition_variable cv;
		std::deque<int8_t> queue;
		std::atomic<bool> active{false};
		bool stopping = false;
		bool hid_inited = false;
		uint8_t counter = 0;
};

#endif // ANYPLAY_BT_HAPTICS_H
