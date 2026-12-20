// AnyPlay 191: де на екрані карта GTA VI. Програма бачить кадр гри з відкритою картою (пауза → карта) і має зрозуміти,
// яка частина Леоніди на ньому і в якому масштабі, щоб навести курсор гри на місце з нашої карти (gta6map.io).
// Як: вода й суша. На кадрі кожна точка — вода (блакитна) чи суша; та сама маска є з плиток gta6map.io (їхня карта
// має ті самі обриси, що й карта гри). Шукаємо масштаб і зсув, за яких маски збігаються найкраще:
// спершу грубо (усі масштаби й зсуви, рівень 128 одиниць на точку), потім точно (рівень 16, крок за кроком).
// Без Qt, щоб перевіряти окремо (див. gui/test/anyplay_map_locator_test.cpp).
#pragma once

#include <cstdint>
#include <vector>

struct APMapLocatorParams
{
	// вода на кадрі: b - r > water_br і b >= g - water_bg (карта сайту: вода 47,144,176, суша 112,154,132, місто 161,170,177)
	int water_br = 60;
	int water_bg = 10;
	int dark = 40;                 // темніші точки — написи, рамки, легенда гри: не рахуються
	// де на кадрі сама карта (частки ширини й висоти): без смуг гри вгорі й унизу
	double roi[4] = {0.0, 0.09, 1.0, 0.92};
	double scale_min = 4, scale_max = 48;   // одиниць карти на точку кадру висотою 1080
	int scales = 26;
	double min_score = 0.55;       // від -1 до 1: наскільки збігаються вода й суша
};

struct APMapFit
{
	bool ok = false;
	double score = -1;
	double s = 0;                  // одиниць карти на точку кадру
	double cx = 0, cy = 0;         // які координати карти в центрі кадру
};

class AnyPlayMapLocator
{
	public:
		// карта сайту цілком: RGB (3 байти на точку), units одиниць на точку, ext — мін x, мін y, макс x, макс y
		bool SetReference(const uint8_t *rgb, int w, int h, int stride, double units, const double ext[4], const APMapLocatorParams &p);
		bool Ready() const { return !fine.empty(); }
		// rgba — кадр гри; hint — попереднє положення (тоді лише уточнення поруч)
		APMapFit Locate(const uint8_t *rgba, int w, int h, int stride, const APMapLocatorParams &p, const APMapFit *hint = nullptr) const;
		// де на кадрі точка карти (x, y), якщо карта лежить так, як fit
		static void ToScreen(const APMapFit &fit, int w, int h, double x, double y, double *px, double *py);

	private:
		struct Pt { int x, y; float v; };
		std::vector<Pt> Points(const uint8_t *rgba, int w, int h, int stride, const APMapLocatorParams &p, int step) const;
		double Score(const std::vector<Pt> &pts, int w, int h, double s, double cx, double cy) const;
		APMapFit Coarse(const std::vector<Pt> &pts, int w, int h, const APMapLocatorParams &p) const;
		APMapFit Refine(const std::vector<Pt> &pts, int w, int h, APMapFit f) const;
		double ext[4] = {0, 0, 0, 0};
		double fine_u = 16;            // одиниць на точку точного рівня
		int fw = 0, fh = 0;
		std::vector<int8_t> fine;      // +1 вода, -1 суша
		static constexpr double coarse_u = 128;
		static constexpr int pad = 400;
		int cw = 0, ch = 0, pw = 0, ph = 0;
		std::vector<float> coarse;     // від -1 (суша) до 1 (вода), з полями океану pad з усіх боків
};
