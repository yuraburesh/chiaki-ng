// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

#include "anyplaybthaptics.h"

#include <SDL.h>
#if SDL_VERSION_ATLEAST(2, 0, 18)
#include <SDL_hidapi.h>
#define ANYPLAY_BT_HAPTICS_HID 1
#else
#define ANYPLAY_BT_HAPTICS_HID 0
#endif

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <set>
#include <string>

namespace
{
	constexpr uint16_t kSonyVendor = 0x054c;
	constexpr uint16_t kDualSense = 0x0ce6;
	constexpr uint16_t kDualSenseEdge = 0x0df2;
	// Скільки звітів тримати в черзі: більше — довша затримка, менше — розриви при нерівній мережі
	constexpr size_t kMaxQueuedReports = 6;
	constexpr size_t kTrimToReports = 2;
	// Після скількох порожніх звітів поспіль перестати надсилати (джойстик тоді просто мовчить)
	constexpr int kIdleReportsBeforePause = 3;
	// 32 стерео-кадри при 3000 Гц
	constexpr double kReportPeriodUs = 1e6 * (AnyPlayBtHaptics::SamplesPerReport / 2) / AnyPlayBtHaptics::SampleRate;

	bool EnvOff(const char *name)
	{
		const char *v = std::getenv(name);
		return v && (std::strcmp(v, "0") == 0 || std::strcmp(v, "off") == 0);
	}
}

AnyPlayBtHaptics::AnyPlayBtHaptics(ChiakiLog *log)
	: log(log)
{
}

AnyPlayBtHaptics::~AnyPlayBtHaptics()
{
	Stop();
}

uint32_t AnyPlayBtHaptics::Crc32(const uint8_t *data, size_t size)
{
	// CRC-32 (поліном 0xEDB88320), перед даними — заголовок Bluetooth HID 0xA2, як вимагає джойстик
	uint32_t crc = 0xFFFFFFFFu;
	auto feed = [&crc](uint8_t b) {
		crc ^= b;
		for(int i = 0; i < 8; i++)
			crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
	};
	feed(0xA2);
	for(size_t i = 0; i < size; i++)
		feed(data[i]);
	return ~crc;
}

int8_t AnyPlayBtHaptics::ToSample(int16_t v, float gain)
{
	// Округлення, а не відкидання: найтихіші клацання (кілька сотень з 32767) не мають зникати в нуль
	const int32_t s = static_cast<int32_t>(std::lround(static_cast<float>(v) * gain / 256.0f));
	return static_cast<int8_t>(std::clamp<int32_t>(s, -128, 127));
}

void AnyPlayBtHaptics::BuildReport(uint8_t *report, const int8_t *samples, uint8_t counter)
{
	std::memset(report, 0, ReportSize);
	report[0] = 0x32;                 // звіт «аудіо/тактильні дані» через Bluetooth
	report[1] = 0x00;                 // тег і послідовність
	// пакет 0x11 (з розміром): службові дані й лічильник звітів
	report[2] = 0x80 | 0x11;
	report[3] = 7;
	report[4] = 0xFE;
	report[9] = 0xFF;
	report[10] = counter;
	// пакет 0x12 (з розміром): 64 відліки, стерео по черзі (ліва, права котушка)
	report[11] = 0x80 | 0x12;
	report[12] = static_cast<uint8_t>(SamplesPerReport);
	std::memcpy(report + 13, samples, SamplesPerReport);
	const uint32_t crc = Crc32(report, ReportSize - 4);
	report[ReportSize - 4] = static_cast<uint8_t>(crc);
	report[ReportSize - 3] = static_cast<uint8_t>(crc >> 8);
	report[ReportSize - 2] = static_cast<uint8_t>(crc >> 16);
	report[ReportSize - 1] = static_cast<uint8_t>(crc >> 24);
}

bool AnyPlayBtHaptics::Start()
{
	if(active.load())
		return true;
	Stop();   // прибрати те, що лишилось від попереднього запуску (потік, що зупинився сам, і відкриті пристрої)
#if ANYPLAY_BT_HAPTICS_HID
	if(EnvOff("ANYPLAY_BT_HAPTICS"))
	{
		CHIAKI_LOGI(log, "[anyplay-haptics] вібрацію через Bluetooth вимкнено змінною ANYPLAY_BT_HAPTICS");
		return false;
	}
	if(SDL_hid_init() != 0)
	{
		CHIAKI_LOGW(log, "[anyplay-haptics] SDL_hid_init: %s", SDL_GetError());
		return false;
	}
	hid_inited = true;

	std::set<std::string> seen;
	SDL_hid_device_info *list = SDL_hid_enumerate(kSonyVendor, 0);
	for(SDL_hid_device_info *info = list; info; info = info->next)
	{
		if(info->product_id != kDualSense && info->product_id != kDualSenseEdge)
			continue;
		if(!info->path || !seen.insert(info->path).second)
			continue;
		// Через USB HID джойстика — інтерфейс 3, і там вібрацію грає його звуковий пристрій. Через Bluetooth
		// номера немає (-1), а Windows ставить 0. Якщо все ж трапиться USB, пробний звіт нижче не пройде.
		if(info->interface_number > 0)
			continue;
		SDL_hid_device *dev = SDL_hid_open_path(info->path, 0);
		if(!dev)
		{
			CHIAKI_LOGW(log, "[anyplay-haptics] не вдалося відкрити DualSense через Bluetooth: %s", SDL_GetError());
			continue;
		}
		devices.push_back(dev);
	}
	SDL_hid_free_enumeration(list);

	if(!devices.empty())
	{
		// Пробний тихий звіт: якщо джойстик його не приймає, лишається звичайна вібрація моторами
		uint8_t report[ReportSize];
		int8_t silence[SamplesPerReport] = {};
		BuildReport(report, silence, counter++);
		WriteAll(report);
	}
	if(devices.empty())
	{
		SDL_hid_exit();
		hid_inited = false;
		return false;
	}

	CHIAKI_LOGI(log, "[anyplay-haptics] тонка вібрація DualSense через Bluetooth увімкнена (%zu джойст.)", devices.size());
	{
		std::lock_guard<std::mutex> lock(mutex);
		stopping = false;
		queue.clear();
	}
	active.store(true);
	thread = std::thread(&AnyPlayBtHaptics::Run, this);
	return true;
#else
	return false;
#endif
}

bool AnyPlayBtHaptics::StartWithWriter(Writer writer)
{
	if(active.load())
		return true;
	Stop();   // прибрати те, що лишилось від попереднього запуску (потік, що зупинився сам, і відкриті пристрої)
	test_writer = std::move(writer);
	{
		std::lock_guard<std::mutex> lock(mutex);
		stopping = false;
		queue.clear();
	}
	active.store(true);
	thread = std::thread(&AnyPlayBtHaptics::Run, this);
	return true;
}

void AnyPlayBtHaptics::Stop()
{
	{
		std::lock_guard<std::mutex> lock(mutex);
		stopping = true;
	}
	cv.notify_all();
	if(thread.joinable())
		thread.join();
	active.store(false);
	test_writer = nullptr;
#if ANYPLAY_BT_HAPTICS_HID
	for(void *dev : devices)
		SDL_hid_close(static_cast<SDL_hid_device *>(dev));
	devices.clear();
	if(hid_inited)
	{
		SDL_hid_exit();
		hid_inited = false;
	}
#endif
}

void AnyPlayBtHaptics::Push(const int16_t *stereo, size_t frames, float gain)
{
	if(!active.load())
		return;
	{
		std::lock_guard<std::mutex> lock(mutex);
		for(size_t i = 0; i < frames * 2; i++)
			queue.push_back(ToSample(stereo[i], gain));
		// Не даємо черзі розростись (затримка): лишаємо найсвіжіше
		if(queue.size() > kMaxQueuedReports * SamplesPerReport)
			queue.erase(queue.begin(), queue.end() - static_cast<std::ptrdiff_t>(kTrimToReports * SamplesPerReport));
	}
	cv.notify_one();
}

size_t AnyPlayBtHaptics::WriteAll(const uint8_t *report)
{
	if(test_writer)
	{
		if(!test_writer(report, ReportSize))
			test_writer = nullptr;
		return test_writer ? 1 : 0;
	}
#if ANYPLAY_BT_HAPTICS_HID
	for(auto it = devices.begin(); it != devices.end();)
	{
		auto dev = static_cast<SDL_hid_device *>(*it);
		if(SDL_hid_write(dev, report, ReportSize) < 0)
		{
			CHIAKI_LOGW(log, "[anyplay-haptics] джойстик не прийняв вібрацію через Bluetooth: %s", SDL_GetError());
			SDL_hid_close(dev);
			it = devices.erase(it);
			continue;
		}
		++it;
	}
#endif
	return devices.size();
}

void AnyPlayBtHaptics::Run()
{
	using clock = std::chrono::steady_clock;
	const auto period = std::chrono::microseconds(static_cast<long long>(kReportPeriodUs));
	const auto period_frac = std::chrono::nanoseconds(static_cast<long long>(kReportPeriodUs * 1000.0)) - period;
	uint8_t report[ReportSize];
	int8_t samples[SamplesPerReport];

	std::unique_lock<std::mutex> lock(mutex);
	while(!stopping)
	{
		// Чекаємо, доки набереться хоча б один звіт
		cv.wait(lock, [this] { return stopping || queue.size() >= SamplesPerReport; });
		if(stopping)
			break;

		auto deadline = clock::now();
		int idle = 0;
		while(!stopping)
		{
			const size_t n = std::min(queue.size(), SamplesPerReport);
			std::copy(queue.begin(), queue.begin() + static_cast<std::ptrdiff_t>(n), samples);
			queue.erase(queue.begin(), queue.begin() + static_cast<std::ptrdiff_t>(n));
			std::fill(samples + n, samples + SamplesPerReport, 0);
			idle = (n == 0) ? idle + 1 : 0;
			if(idle > kIdleReportsBeforePause)
				break;

			lock.unlock();
			BuildReport(report, samples, counter++);
			const size_t left = WriteAll(report);
			lock.lock();
			if(left == 0)
			{
				CHIAKI_LOGW(log, "[anyplay-haptics] Bluetooth-вібрація зупинена, далі звичайна вібрація");
				active.store(false);
				return;
			}

			deadline += period + period_frac;
			const auto now = clock::now();
			if(now - deadline > std::chrono::milliseconds(50))
				deadline = now;   // сильно відстали (сон системи) — не надолужуємо пачкою
			lock.unlock();
			// SDL_Delay точний до мілісекунди; останній шматок добираємо коротким очікуванням
			for(;;)
			{
				const auto left_us = std::chrono::duration_cast<std::chrono::microseconds>(deadline - clock::now()).count();
				if(left_us <= 0)
					break;
				if(left_us > 1500)
					SDL_Delay(static_cast<Uint32>((left_us - 1000) / 1000));
				else
					std::this_thread::yield();
			}
			lock.lock();
		}
	}
}
