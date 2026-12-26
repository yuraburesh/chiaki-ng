// AnyPlay 195: тест «Швидкого відгуку» (anyplayqueuedrain.h) на моделі черги показу.
// Запуск: g++ -std=c++17 -Wall -Wextra -I gui/include gui/test/anyplay_queuedrain_test.cpp -o /tmp/qd && /tmp/qd
#include "anyplayqueuedrain.h"

#include <cmath>
#include <cstdio>
#include <random>
#include <vector>

static int failures = 0;
#define CHECK(cond) do { if(!(cond)) { failures++; std::printf("ПОМИЛКА %s:%d: %s\n", __FILE__, __LINE__, #cond); } } while(0)

struct Result { double avg_ms, shown; int skipped; };

// Кадри приходять з частотою fps, екран показує hz, у черзі показу щонайбільше 2 кадри (решта чекає місця)
static Result run(double fps, double hz, double jitter_us, double render_us, bool drain_on, double seconds = 180)
{
	std::mt19937 rnd(1);
	std::normal_distribution<double> jit(0, jitter_us), ren(render_us, render_us * 0.05);
	const double P = 1e6 / fps, V = 1e6 / hz;
	const int n = static_cast<int>(seconds * fps);
	std::vector<double> arr;
	for(int k = 0; k < n; k++)
		arr.push_back(std::max(arr.empty() ? 0.0 : arr.back() + 50, 1000 + k * P + std::fabs(jit(rnd))));
	AnyPlayQueueDrain drain;
	double free_at = 0, last_v = -1, q1 = -1, q2 = -1, sum = 0;
	int shown = 0;
	for(int i = 0; i < n; i++)
	{
		const double t = std::max(free_at, arr[i]);
		while(i + 1 < n && arr[i + 1] <= t)
			i++;
		if(drain_on && drain.shouldSkip(static_cast<int64_t>(t), P, V))
			continue;
		double s = t;
		if(q1 > s)          // обидва місця в черзі зайняті
			s = q1;
		const double u = s + std::max(300.0, ren(rnd));
		drain.notePresented(static_cast<int64_t>(u), static_cast<int64_t>(u - t), V);
		free_at = u;
		double v = (static_cast<int64_t>(u / V) + 1) * V;
		if(v <= last_v)
			v = last_v + V;
		last_v = v;
		q1 = q2;
		q2 = v;
		sum += v - arr[i];
		shown++;
	}
	return { sum / shown / 1000, 100.0 * shown / n, drain.skipped() };
}

int main()
{
	for(double render : { 5000.0, 9000.0 })
	{
		// приставка трохи швидша за екран: без зливу черга повна, зі зливом затримка менша, а пропусків мало
		const Result off = run(60, 59.94, 1000, render, false), on = run(60, 59.94, 1000, render, true);
		std::printf("60/59.94, малювання %.0f мс: %.1f -> %.1f мс, показано %.2f%%, злито %d за 3 хв\n", render / 1000, off.avg_ms, on.avg_ms, on.shown, on.skipped);
		CHECK(on.avg_ms < off.avg_ms - 2);
		CHECK(on.shown > 99.5);
		CHECK(on.skipped > 0 && on.skipped < 30);
	}
	{   // екран швидший за приставку або з високою частотою: втручатись нема чого
		CHECK(run(59.94, 120, 1000, 5000, true).skipped == 0);
		const Result off = run(59.94, 60, 1000, 5000, false), on = run(59.94, 60, 1000, 5000, true);
		CHECK(on.avg_ms <= off.avg_ms + 0.1 && on.shown > 99.5);
	}
	CHECK(run(60, 50, 1000, 5000, true).skipped == 0);        // екран 50 Гц: пропуски не допоможуть
	CHECK(run(60, 60, 1000, 15500, true).shown > 99);         // важка обробка майже на межі: не заважаємо
	{   // сцена раптом стала важчою надовго: лише поодинокі спроби, дедалі рідше
		AnyPlayQueueDrain d;
		int64_t t = 1;
		int skipped = 0;
		for(int i = 0; i < 60 * 60; i++, t += 16667)
		{
			if(d.shouldSkip(t, 16667, 16667)) { skipped++; continue; }
			d.notePresented(t, i < 600 ? 3000 : 14000, 16667);
		}
		CHECK(skipped <= 6);
	}
	std::printf(failures ? "НЕ ПРОЙДЕНО: %d\n" : "Усе гаразд\n", failures);
	return failures ? 1 : 0;
}
