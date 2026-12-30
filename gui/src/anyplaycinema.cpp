// AnyPlay «Режим кіно», див. anyplaycinema.h. Пошук рамки той самий, що на сервері (gamesight.py в anyplay-bot)
#include "anyplaycinema.h"

#include <algorithm>

namespace {
constexpr int W = 960, H = 540;                           // рамка описана для кадру 960×540
constexpr int X0 = 16, Y0 = 442, X1 = 166, Y1 = 525;      // рамка мінікарти: ліворуч, верх, праворуч, низ
constexpr int Corner = 14;                                // заокруглення й значки на кутах не рахуємо
constexpr int Shift = 2;                                  // рамка може стояти на піксель-два інакше
constexpr int Ridge = 4;                                  // наскільки лінія світліша за сусідів з обох боків
// Заміри на кадрах гри (26–29.12): у кіносценах, біноклі, затемненні кожна сторона 0–0,13, на великій карті до 0,38;
// мінікарта надворі 0,5–1 на трьох-чотирьох сторонах, на світлому чи сірому тлі хоч одна сторона 0,85–0,96
constexpr float SideOk = 0.5f;

constexpr int64_t HoldMs = 4000;      // стільки поспіль без рамки й підказок
constexpr int MinFrames = 4;          // ... і щонайменше в стількох кадрах
constexpr int64_t GapMs = 6000;       // довша перерва між кадрами (меню, пауза відео): відлік наново

// Шматок кадру з рамкою, зменшений до масштабу 960×540
struct Patch
{
	static constexpr int PX0 = X0 - Shift - 4, PY0 = Y0 - Shift - 4;
	static constexpr int PW = X1 + Shift + 5 - PX0, PH = Y1 + Shift + 5 - PY0;
	int v[PH][PW];
	Patch(const uint8_t *lum, int w, int h)
	{
		for(int y = 0; y < PH; y++)
		{
			const int a = std::min((PY0 + y) * h / H, h - 1), b = std::min(std::max(a + 1, (PY0 + y + 1) * h / H), h);
			for(int x = 0; x < PW; x++)
			{
				const int c = std::min((PX0 + x) * w / W, w - 1), d = std::min(std::max(c + 1, (PX0 + x + 1) * w / W), w);
				int sum = 0;
				for(int j = a; j < b; j++)
					for(int i = c; i < d; i++)
						sum += lum[static_cast<size_t>(j) * w + i];
				v[y][x] = sum / ((b - a) * (d - c));
			}
		}
	}
	int At(int x, int y) const { return v[y - PY0][x - PX0]; }
};

float Side(const Patch &p, int line, int a, int b, bool vertical)
{
	int best = 0;
	for(int c = line - Shift; c <= line + Shift; c++)
	{
		int n = 0;
		for(int i = a; i < b; i++)
		{
			const int m = vertical ? p.At(c, i) : p.At(i, c);
			const int l = vertical ? p.At(c - 3, i) : p.At(i, c - 3);
			const int r = vertical ? p.At(c + 3, i) : p.At(i, c + 3);
			n += m - l >= Ridge && m - r >= Ridge;
		}
		best = std::max(best, n);
	}
	return static_cast<float>(best) / (b - a);
}
} // namespace

void AnyPlayCinema::MinimapSides(const uint8_t *lum, int w, int h, float out[4])
{
	out[0] = out[1] = out[2] = out[3] = 0;
	if(!lum || w < W / 2 || h < H / 2)
		return;
	const Patch p(lum, w, h);
	out[0] = Side(p, X0, Y0 + Corner, Y1 - Corner, true);
	out[1] = Side(p, Y0, X0 + Corner, X1 - Corner, false);
	out[2] = Side(p, X1, Y0 + Corner, Y1 - Corner, true);
	out[3] = Side(p, Y1, X0 + Corner, X1 - Corner, false);
}

AnyPlayCinema::Minimap AnyPlayCinema::FindMinimap(const float sides[4])
{
	const auto n = std::count_if(sides, sides + 4, [](float s) { return s >= SideOk; });
	return n >= 3 ? Minimap::Yes : n >= 1 ? Minimap::Maybe : Minimap::None;
}

AnyPlayCinema::Minimap AnyPlayCinema::FindMinimap(const uint8_t *lum, int w, int h)
{
	float s[4];
	MinimapSides(lum, w, h, s);
	return FindMinimap(s);
}

void AnyPlayCinema::Reset()
{
	*this = AnyPlayCinema();
}

bool AnyPlayCinema::Update(int64_t now_ms, Minimap minimap, bool prompt)
{
	const bool gap = last_ms >= 0 && now_ms - last_ms > GapMs;
	last_ms = now_ms;
	seen_map = seen_map || minimap == Minimap::Yes;
	maybe = minimap == Minimap::Maybe ? maybe + 1 : 0;
	// одна сторона, схожа на рамку, кіносцену не починає, а розпочату закінчує лише двома кадрами поспіль
	// (у кіносцені це може бути випадкова лінія: дверна рама, дріт)
	const bool map = minimap == Minimap::Yes || (minimap == Minimap::Maybe && (!active || maybe >= 2));
	if(map || prompt || !seen_map || gap)
	{
		active = false;
		since_ms = -1;
		frames = 0;
		return active;
	}
	if(since_ms < 0)
		since_ms = now_ms;
	frames++;
	if(now_ms - since_ms >= HoldMs && frames >= MinFrames)
		active = true;
	return active;
}
