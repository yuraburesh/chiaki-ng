// Тест «Режиму кіно»: рамка мінікарти й коли ховати написи.
// Запуск: g++ -std=c++17 -O2 -Wall -Wextra -I gui/include gui/test/anyplay_cinema_test.cpp gui/src/anyplaycinema.cpp -o /tmp/anyplay_cinema_test && /tmp/anyplay_cinema_test
#include "anyplaycinema.h"

#include <cstdio>
#include <vector>

using M = AnyPlayCinema::Minimap;

static int failed = 0;
static void Check(bool ok, const char *what)
{
	std::printf("%s %s\n", ok ? "ok  " : "FAIL", what);
	failed += !ok;
}

// кадр гри: рівне тло з дрібним візерунком і, якщо треба, рамка мінікарти (координати кадру 960×540)
static std::vector<uint8_t> Frame(int w, int h, int bg, int line, int from_side = 0, int to_side = 4, int dx = 0)
{
	std::vector<uint8_t> f(static_cast<size_t>(w) * h);
	for(int y = 0; y < h; y++)
		for(int x = 0; x < w; x++)
			f[static_cast<size_t>(y) * w + x] = static_cast<uint8_t>(bg + (x * 7 + y * 13) % 3);
	const int box[4] = {16 + dx, 442, 166 + dx, 525};
	auto put = [&](int x, int y) {   // точка 960×540 → квадратик у кадрі
		for(int j = y * h / 540; j < (y + 1) * h / 540; j++)
			for(int i = x * w / 960; i < (x + 1) * w / 960; i++)
				f[static_cast<size_t>(j) * w + i] = static_cast<uint8_t>(line);
	};
	for(int s = from_side; s < to_side; s++)
	{
		if(s % 2 == 0)
			for(int y = box[1]; y <= box[3]; y++) put(box[s], y);
		else
			for(int x = box[0]; x <= box[2]; x++) put(x, box[s]);
	}
	return f;
}

int main()
{
	Check(AnyPlayCinema::FindMinimap(Frame(1920, 1080, 40, 150).data(), 1920, 1080) == M::Yes, "рамка в кадрі 1920x1080");
	Check(AnyPlayCinema::FindMinimap(Frame(960, 540, 40, 60).data(), 960, 540) == M::Yes, "бліда рамка в кадрі 960x540");
	Check(AnyPlayCinema::FindMinimap(Frame(1920, 1080, 40, 150, 0, 4, 2).data(), 1920, 1080) == M::Yes, "рамка зсунута на 2 пікселі");
	Check(AnyPlayCinema::FindMinimap(Frame(1920, 1080, 40, 150, 3, 4).data(), 1920, 1080) == M::Maybe, "видно лише нижню сторону");
	Check(AnyPlayCinema::FindMinimap(Frame(1920, 1080, 40, 40).data(), 1920, 1080) == M::None, "рівне тло без рамки");
	Check(AnyPlayCinema::FindMinimap(Frame(1920, 1080, 200, 150).data(), 1920, 1080) == M::None, "темна рамка (не гри) не рахується");
	Check(AnyPlayCinema::FindMinimap(Frame(320, 180, 40, 150).data(), 320, 180) == M::None, "замалий кадр");

	AnyPlayCinema c;
	int64_t t = 0;
	auto run = [&](int64_t ms, M m, bool prompt, int step = 200) {
		bool a = c.Active();
		for(const int64_t end = t + ms; t < end;)
			a = c.Update(t += step, m, prompt);
		return a;
	};
	Check(!run(20000, M::None, false), "до першої мінікарти (меню приставки, заставка) нічого не ховаємо");
	Check(!run(2000, M::Yes, false), "гра з мінікартою");
	Check(!run(3000, M::None, false), "мінікарта зникла на 3 с: ще не кіносцена");
	Check(!run(400, M::Yes, false), "повернулась");
	Check(!run(3800, M::None, false), "відлік почався наново");
	Check(run(1000, M::None, false), "понад 4 с без мінікарти й підказок: кіносцена");
	Check(run(200, M::Maybe, false), "одна випадкова лінія кіносцену не закінчує");
	Check(run(1000, M::None, false), "кіносцена триває");
	Check(!run(400, M::Maybe, false), "дві поспіль закінчують");
	Check(run(5000, M::None, false), "знову кіносцена");
	Check(!run(200, M::Yes, false), "мінікарта повертає написи одразу");
	Check(!run(60000, M::None, true), "гардероб, пауза, магазин: є підказки гри, написи лишаються");
	Check(!run(60000, M::Maybe, false), "бліда мінікарта в приміщенні: написи лишаються");
	Check(run(5000, M::None, false), "кіносцена");
	Check(!run(200, M::None, true), "підказка гри повертає написи одразу");
	Check(run(5000, M::None, false), "кіносцена");
	t += 10000;
	Check(!run(200, M::None, false), "довга перерва (меню AnyPlay): відлік наново");
	c.Reset();
	Check(!run(20000, M::None, false), "нова гра: спершу треба побачити мінікарту");
	Check(!run(5000, M::None, false, 1500), "нова гра, рідкі кадри");
	run(1500, M::Yes, false, 1500);
	Check(!run(4500, M::None, false, 1500), "рідкі кадри: трьох замало");
	Check(run(3000, M::None, false, 1500), "рідкі кадри: далі кіносцена");
	std::printf(failed ? "%d failed\n" : "all passed\n", failed);
	return failed ? 1 : 0;
}
