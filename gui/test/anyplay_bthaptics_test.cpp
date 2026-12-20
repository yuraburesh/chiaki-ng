// AnyPlay: тест звіту тактильного звуку DualSense через Bluetooth (без Qt і без джойстика).
// Запуск (один рядок):
//   g++ -std=c++17 -Wall -Wextra -I gui/include -I lib/include $(pkg-config --cflags sdl2) -x c++
//   gui/test/anyplay_bthaptics_test.cpp gui/src/anyplaybthaptics.cpp -x c lib/src/log.c $(pkg-config --libs sdl2)
//   -lpthread -o /tmp/anyplay_bthaptics_test && /tmp/anyplay_bthaptics_test
#include "anyplaybthaptics.h"

#include <chrono>
#include <cstdio>
#include <mutex>
#include <thread>
#include <vector>
#include <cstring>

static int failures = 0;
static int checks = 0;

#define CHECK(cond) do { checks++; if(!(cond)) { failures++; std::printf("ПОМИЛКА %s:%d: %s\n", __FILE__, __LINE__, #cond); } } while(0)

// CRC так, як у дослідженні SAxense: зерно ~0xEADA2D49 уже містить байт 0xA2
static uint32_t SaxenseCrc(const uint8_t *data, size_t size)
{
	uint32_t crc = ~0xEADA2D49u;
	while(size--)
	{
		crc ^= *data++;
		for(unsigned i = 0; i < 8; i++)
			crc = ((crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u))));
	}
	return ~crc;
}

static void test_report_layout()
{
	int8_t samples[AnyPlayBtHaptics::SamplesPerReport];
	for(size_t i = 0; i < sizeof(samples); i++)
		samples[i] = static_cast<int8_t>(static_cast<int>(i) * 3 - 90);
	uint8_t r[AnyPlayBtHaptics::ReportSize];
	AnyPlayBtHaptics::BuildReport(r, samples, 0x5A);

	CHECK(AnyPlayBtHaptics::ReportSize == 141);
	CHECK(r[0] == 0x32);
	CHECK(r[1] == 0x00);
	CHECK(r[2] == 0x91);   // пакет 0x11 з розміром
	CHECK(r[3] == 7);
	const uint8_t p11[7] = {0xFE, 0, 0, 0, 0, 0xFF, 0x5A};
	CHECK(std::memcmp(r + 4, p11, 7) == 0);
	CHECK(r[11] == 0x92);  // пакет 0x12 з розміром
	CHECK(r[12] == 64);
	CHECK(std::memcmp(r + 13, samples, 64) == 0);
	bool zero_tail = true;
	for(size_t i = 13 + 64; i < 137; i++)
		zero_tail = zero_tail && r[i] == 0;
	CHECK(zero_tail);

	const uint32_t crc = SaxenseCrc(r, 137);
	const uint32_t stored = r[137] | (r[138] << 8) | (r[139] << 16) | (static_cast<uint32_t>(r[140]) << 24);
	CHECK(stored == crc);
	CHECK(AnyPlayBtHaptics::Crc32(r, 137) == crc);
}

static void test_samples()
{
	CHECK(AnyPlayBtHaptics::ToSample(0, 1.0f) == 0);
	CHECK(AnyPlayBtHaptics::ToSample(32767, 1.0f) == 127);
	CHECK(AnyPlayBtHaptics::ToSample(-32768, 1.0f) == -128);
	CHECK(AnyPlayBtHaptics::ToSample(256, 1.0f) == 1);
	CHECK(AnyPlayBtHaptics::ToSample(-256, 1.0f) == -1);
	CHECK(AnyPlayBtHaptics::ToSample(20000, 2.0f) == 127);    // сила понад максимум обрізається
	CHECK(AnyPlayBtHaptics::ToSample(-20000, 2.0f) == -128);
	CHECK(AnyPlayBtHaptics::ToSample(12800, 0.5f) == 25);
	CHECK(AnyPlayBtHaptics::ToSample(12800, 0.0f) == 0);
	CHECK(AnyPlayBtHaptics::ToSample(200, 1.0f) == 1);       // тихе клацання не зникає
	CHECK(AnyPlayBtHaptics::ToSample(-200, 1.0f) == -1);
	CHECK(AnyPlayBtHaptics::ToSample(100, 1.0f) == 0);
}

static void test_no_controller()
{
	// Без джойстика запуск не вдається, а Push і Stop нічого не ламають
	ChiakiLog log;
	chiaki_log_init(&log, 0, nullptr, nullptr);
	AnyPlayBtHaptics h(&log);
	int16_t frame[60] = {};
	h.Push(frame, 30, 1.0f);
	CHECK(!h.IsActive());
	h.Stop();
	CHECK(!h.IsActive());
}

struct Sent
{
	std::chrono::steady_clock::time_point at;
	std::vector<uint8_t> report;
};

static void test_sender_timing()
{
	// Справжній потік надсилання з «джойстиком»-записувачем: рівний крок 10,67 мс, відліки по порядку,
	// після кінця даних кілька тихих звітів і пауза
	ChiakiLog log;
	chiaki_log_init(&log, 0, nullptr, nullptr);
	AnyPlayBtHaptics h(&log);
	std::mutex m;
	std::vector<Sent> sent;
	CHECK(h.StartWithWriter([&](const uint8_t *r, size_t size) {
		std::lock_guard<std::mutex> lock(m);
		sent.push_back({std::chrono::steady_clock::now(), std::vector<uint8_t>(r, r + size)});
		return true;
	}));
	CHECK(h.IsActive());
	// 4 пакети з PS5 по 30 стерео-кадрів (як у грі, кожні 10 мс): 240 відліків = 3,75 звіту
	int16_t frame[60];
	int v = 0;
	for(int p = 0; p < 4; p++)
	{
		for(int i = 0; i < 60; i++)
			frame[i] = static_cast<int16_t>(((v++ % 100) + 1) * 256);
		h.Push(frame, 30, 1.0f);
		std::this_thread::sleep_for(std::chrono::milliseconds(10));
	}
	std::this_thread::sleep_for(std::chrono::milliseconds(150));
	h.Stop();

	std::lock_guard<std::mutex> lock(m);
	// 4 звіти з даними (останній неповний) + до 3 тихих, далі тиша
	CHECK(sent.size() >= 5 && sent.size() <= 8);
	std::vector<int8_t> got;
	for(auto &s : sent)
		for(size_t i = 0; i < 64; i++)
			got.push_back(static_cast<int8_t>(s.report[13 + i]));
	bool in_order = got.size() >= 240;
	for(int i = 0; in_order && i < 240; i++)
		in_order = got[i] == static_cast<int8_t>((i % 100) + 1);
	CHECK(in_order);
	bool counter_ok = true;
	for(size_t i = 1; i < sent.size(); i++)
		counter_ok = counter_ok && sent[i].report[10] == static_cast<uint8_t>(sent[i - 1].report[10] + 1);
	CHECK(counter_ok);
	double max_gap = 0, sum_gap = 0;
	for(size_t i = 1; i < sent.size(); i++)
	{
		const double gap = std::chrono::duration<double, std::milli>(sent[i].at - sent[i - 1].at).count();
		sum_gap += gap;
		max_gap = gap > max_gap ? gap : max_gap;
	}
	const double avg_gap = sum_gap / (sent.size() - 1);
	std::printf("звітів %zu, середній крок %.2f мс, найбільший %.2f мс\n", sent.size(), avg_gap, max_gap);
	CHECK(avg_gap > 10.0 && avg_gap < 11.5);
	CHECK(max_gap < 16.0);
}

static void test_overflow_trim()
{
	// Якщо дані прийшли пачкою (мережа «кашлянула»), зайве відкидається, щоб вібрація не відставала
	ChiakiLog log;
	chiaki_log_init(&log, 0, nullptr, nullptr);
	AnyPlayBtHaptics h(&log);
	std::mutex m;
	int reports = 0;
	CHECK(h.StartWithWriter([&](const uint8_t *, size_t) { std::lock_guard<std::mutex> lock(m); reports++; return true; }));
	int16_t burst[2000] = {};
	for(auto &s : burst)
		s = 1000;
	h.Push(burst, 1000, 1.0f);   // 31 звіт за раз
	std::this_thread::sleep_for(std::chrono::milliseconds(200));
	h.Stop();
	std::lock_guard<std::mutex> lock(m);
	CHECK(reports <= 2 + 1 + 3 + 1);   // лишилось ~2 звіти + тихі
}

static void test_writer_failure()
{
	ChiakiLog log;
	chiaki_log_init(&log, 0, nullptr, nullptr);
	AnyPlayBtHaptics h(&log);
	CHECK(h.StartWithWriter([](const uint8_t *, size_t) { return false; }));
	int16_t frame[128] = {};
	h.Push(frame, 64, 1.0f);
	std::this_thread::sleep_for(std::chrono::milliseconds(50));
	CHECK(!h.IsActive());   // джойстик відпав — сесія повертається до вібрації моторами
	// Повторний запуск після того, як потік зупинився сам, не падає
	CHECK(h.StartWithWriter([](const uint8_t *, size_t) { return true; }));
	CHECK(h.IsActive());
	h.Stop();
}

int main()
{
	test_sender_timing();
	test_overflow_trim();
	test_writer_failure();
	test_report_layout();
	test_samples();
	test_no_controller();
	std::printf("%s: %d перевірок, помилок %d\n", failures ? "ПРОВАЛ" : "ОК", checks, failures);
	return failures ? 1 : 0;
}
