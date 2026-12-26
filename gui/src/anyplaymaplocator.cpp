#include "anyplaymaplocator.h"

#include <algorithm>
#include <cmath>
#include <thread>

static inline bool IsWater(int r, int g, int b, const APMapLocatorParams &p)
{
	return b - r > p.water_br && b >= g - p.water_bg;
}

bool AnyPlayMapLocator::SetReference(const uint8_t *rgb, int w, int h, int stride, double units, const double e[4], const APMapLocatorParams &p)
{
	if(!rgb || w < 16 || h < 16 || units <= 0)
		return false;
	for(int i = 0; i < 4; i++)
		ext[i] = e[i];
	fine_u = units;
	fw = w;
	fh = h;
	fine.assign(static_cast<size_t>(w) * h, 1);
	for(int y = 0; y < h; y++)
	{
		const uint8_t *row = rgb + static_cast<size_t>(y) * stride;
		for(int x = 0; x < w; x++)
			fine[static_cast<size_t>(y) * w + x] = IsWater(row[x * 3], row[x * 3 + 1], row[x * 3 + 2], p) ? 1 : -1;
	}
	// грубий рівень: середнє ±1 у квадратах k×k, навколо — океан (+1)
	const int k = std::max(1, static_cast<int>(std::lround(coarse_u / units)));
	cw = (w + k - 1) / k;
	ch = (h + k - 1) / k;
	pw = cw + 2 * pad;
	ph = ch + 2 * pad;
	coarse.assign(static_cast<size_t>(pw) * ph, 1.0f);
	for(int cy = 0; cy < ch; cy++)
		for(int cx = 0; cx < cw; cx++)
		{
			int sum = 0, n = 0;
			for(int y = cy * k; y < std::min(h, (cy + 1) * k); y++)
				for(int x = cx * k; x < std::min(w, (cx + 1) * k); x++)
				{
					sum += fine[static_cast<size_t>(y) * w + x];
					n++;
				}
			coarse[static_cast<size_t>(cy + pad) * pw + cx + pad] = n ? static_cast<float>(sum) / n : 1.0f;
		}
	return true;
}

std::vector<AnyPlayMapLocator::Pt> AnyPlayMapLocator::Points(const uint8_t *rgba, int w, int h, int stride, const APMapLocatorParams &p, int step) const
{
	std::vector<Pt> pts;
	const int x0 = std::max(0, static_cast<int>(p.roi[0] * w)), x1 = std::min(w, static_cast<int>(p.roi[2] * w));
	const int y0 = std::max(0, static_cast<int>(p.roi[1] * h)), y1 = std::min(h, static_cast<int>(p.roi[3] * h));
	for(int y = y0 + step / 2; y < y1; y += step)
	{
		const uint8_t *row = rgba + static_cast<size_t>(y) * stride;
		for(int x = x0 + step / 2; x < x1; x += step)
		{
			const int r = row[x * 4], g = row[x * 4 + 1], b = row[x * 4 + 2];
			if(std::max(r, std::max(g, b)) <= p.dark)
				continue;
			pts.push_back({x, y, IsWater(r, g, b, p) ? 1.0f : -1.0f});
		}
	}
	return pts;
}

double AnyPlayMapLocator::Score(const std::vector<Pt> &pts, int w, int h, double s, double cx, double cy) const
{
	if(pts.empty())
		return -1;
	double sum = 0;
	const double hw = w / 2.0, hh = h / 2.0;
	for(const Pt &q : pts)
	{
		const double wx = cx + (q.x - hw) * s, wy = cy - (q.y - hh) * s;
		const int rx = static_cast<int>(std::floor((wx - ext[0]) / fine_u));
		const int ry = static_cast<int>(std::floor((ext[3] - wy) / fine_u));
		const int rv = (rx >= 0 && ry >= 0 && rx < fw && ry < fh) ? fine[static_cast<size_t>(ry) * fw + rx] : 1;
		sum += q.v * rv;
	}
	return sum / pts.size();
}

APMapFit AnyPlayMapLocator::Coarse(const std::vector<Pt> &pts, int w, int h, const APMapLocatorParams &p) const
{
	APMapFit best;
	if(pts.empty() || coarse.empty())
		return best;
	// не більше ~2500 точок: решта нічого не додає, лише час
	std::vector<Pt> few;
	const size_t every = std::max<size_t>(1, pts.size() / 2500);
	for(size_t i = 0; i < pts.size(); i += every)
		few.push_back(pts[i]);
	const int n = std::max(2, p.scales);
	// 195: масштаби діляться між ядрами процесора (на 4 ядрах ~0,2 с замість ~0,7 с)
	auto run = [&](int from, int step, APMapFit *out) {
		std::vector<float> acc(static_cast<size_t>(cw) * ch);
		std::vector<int> ix(few.size()), iy(few.size());
		for(int si = from; si < n; si += step)
		{
			const double s = p.scale_min * std::pow(p.scale_max / p.scale_min, static_cast<double>(si) / (n - 1));
			bool fits = true;
			for(size_t i = 0; i < few.size(); i++)
			{
				ix[i] = static_cast<int>(std::lround((few[i].x - w / 2.0) * s / coarse_u));
				iy[i] = static_cast<int>(std::lround((few[i].y - h / 2.0) * s / coarse_u));
				if(std::abs(ix[i]) >= pad || std::abs(iy[i]) >= pad)
					fits = false;
			}
			if(!fits)
				continue;   // так далеко віддалено, що кадр більший за всю карту з полями
			std::fill(acc.begin(), acc.end(), 0.0f);
			for(size_t i = 0; i < few.size(); i++)
			{
				const float v = few[i].v;
				for(int cy = 0; cy < ch; cy++)
				{
					const float *src = coarse.data() + static_cast<size_t>(cy + pad + iy[i]) * pw + pad + ix[i];
					float *dst = acc.data() + static_cast<size_t>(cy) * cw;
					for(int cx = 0; cx < cw; cx++)
						dst[cx] += v * src[cx];
				}
			}
			const auto it = std::max_element(acc.begin(), acc.end());
			const double score = *it / few.size();
			if(score > out->score)
			{
				const size_t j = static_cast<size_t>(it - acc.begin());
				out->score = score;
				out->s = s;
				out->cx = ext[0] + (static_cast<double>(j % cw) + 0.5) * coarse_u;
				out->cy = ext[3] - (static_cast<double>(j / cw) + 0.5) * coarse_u;
			}
		}
	};
	const int threads = std::max(1, std::min(n, std::min(6, static_cast<int>(std::thread::hardware_concurrency()))));
	std::vector<APMapFit> part(threads);
	std::vector<std::thread> pool;
	for(int t = 1; t < threads; t++)
		pool.emplace_back(run, t, threads, &part[t]);
	run(0, threads, &part[0]);
	for(std::thread &t : pool)
		t.join();
	for(const APMapFit &f : part)
		if(f.score > best.score)
			best = f;
	return best;
}

APMapFit AnyPlayMapLocator::Refine(const std::vector<Pt> &pts, int w, int h, APMapFit f) const
{
	f.score = Score(pts, w, h, f.s, f.cx, f.cy);
	for(double step : {0.06, 0.03, 0.015, 0.007, 0.0035})
	{
		for(int guard = 0; guard < 60; guard++)
		{
			const APMapFit base = f;
			for(int ds = -1; ds <= 1; ds++)
				for(int dx = -1; dx <= 1; dx++)
					for(int dy = -1; dy <= 1; dy++)
					{
						if(!ds && !dx && !dy)
							continue;
						const double s = base.s * (1 + ds * step);
						const double x = base.cx + dx * step * 300 * base.s;
						const double y = base.cy + dy * step * 300 * base.s;
						const double sc = Score(pts, w, h, s, x, y);
						if(sc > f.score + 1e-4)
						{
							f.score = sc;
							f.s = s;
							f.cx = x;
							f.cy = y;
						}
					}
			if(f.score <= base.score + 1e-4)
				break;
		}
	}
	return f;
}

// 195: не більше n точок, рівномірно по кадру (уточнення з 50 тисяч точок ішло секунди, а точніше не ставало)
static std::vector<AnyPlayMapLocator::Pt> Thin(const std::vector<AnyPlayMapLocator::Pt> &pts, size_t n)
{
	if(pts.size() <= n)
		return pts;
	std::vector<AnyPlayMapLocator::Pt> few;
	few.reserve(n + 1);
	const double every = static_cast<double>(pts.size()) / n;
	for(double i = 0; i < pts.size(); i += every)
		few.push_back(pts[static_cast<size_t>(i)]);
	return few;
}

APMapFit AnyPlayMapLocator::Locate(const uint8_t *rgba, int w, int h, int stride, const APMapLocatorParams &p, const APMapFit *hint) const
{
	APMapFit fit;
	if(!Ready() || !rgba || w < 64 || h < 64)
		return fit;
	const std::vector<Pt> pts = Points(rgba, w, h, stride, p, 12);
	if(pts.size() < 200)
		return fit;   // на кадрі майже нічого світлого: це не карта
	const std::vector<Pt> dense = Thin(Points(rgba, w, h, stride, p, 6), 9000);
	if(hint && hint->s > 0)
	{
		fit = Refine(dense, w, h, *hint);
		if(fit.score >= p.min_score)
		{
			fit.ok = true;
			fit = Checked(fit, dense, p);
			if(fit.ok)
				return fit;
		}
	}
	fit = Coarse(pts, w, h, p);
	if(fit.s <= 0)
		return fit;
	fit = Refine(dense, w, h, fit);
	fit.ok = fit.score >= p.min_score;
	return Checked(fit, dense, p);
}

APMapFit AnyPlayMapLocator::LocateNear(const uint8_t *rgba, int w, int h, int stride, const APMapLocatorParams &p, double cx, double cy, double s_min, double s_max) const
{
	APMapFit best;
	if(!Ready() || !rgba || w < 64 || h < 64 || s_min <= 0 || s_max < s_min)
		return best;
	const std::vector<Pt> all = Points(rgba, w, h, stride, p, 6);
	if(all.size() < 400)
		return best;
	const std::vector<Pt> dense = Thin(all, 9000), few = Thin(all, 1500);
	// грубо: 24 масштаби і зсуви до ±40 точок кадру (центр після наближення трохи пливе), лише 1500 точок
	const int n = 24;
	struct Cand { double score, s, x, y; };
	std::vector<Cand> top;
	for(int i = 0; i < n; i++)
	{
		const double s = s_min * std::pow(s_max / s_min, static_cast<double>(i) / (n - 1));
		Cand c{-2, s, cx, cy};
		for(int dx = -4; dx <= 4; dx++)
			for(int dy = -4; dy <= 4; dy++)
			{
				const double x = cx + dx * 10 * s, y = cy + dy * 10 * s;
				const double sc = Score(few, w, h, s, x, y);
				if(sc > c.score)
					c = {sc, s, x, y};
			}
		top.push_back(c);
	}
	std::sort(top.begin(), top.end(), [](const Cand &a, const Cand &b) { return a.score > b.score; });
	// точно: три найкращі
	for(size_t i = 0; i < std::min<size_t>(3, top.size()); i++)
	{
		APMapFit start;
		start.s = top[i].s;
		start.cx = top[i].x;
		start.cy = top[i].y;
		const APMapFit f = Refine(dense, w, h, start);
		if(f.score > best.score)
			best = f;
	}
	best.ok = best.score >= p.min_score;
	return Checked(best, dense, p);
}

APMapFit AnyPlayMapLocator::Checked(APMapFit f, const std::vector<Pt> &pts, const APMapLocatorParams &p)
{
	size_t water = 0;
	for(const Pt &q : pts)
		water += q.v > 0;
	f.water = pts.empty() ? 0 : static_cast<double>(water) / pts.size();
	if(f.water < p.min_water || f.water > p.max_water)
		f.ok = false;
	return f;
}

bool AnyPlayMapLocator::IsMapScreen(const uint8_t *rgba, int w, int h, int stride, double *why)
{
	if(!rgba || w < 64 || h < 64)
		return false;
	// частка точок прямокутника (частки кадру), що відповідають умові
	auto share = [&](double fx0, double fy0, double fx1, double fy1, auto cond) {
		int n = 0, yes = 0;
		const int x0 = static_cast<int>(fx0 * w), x1 = static_cast<int>(fx1 * w), y0 = static_cast<int>(fy0 * h), y1 = static_cast<int>(fy1 * h);
		for(int y = y0; y < y1; y += 4)
		{
			const uint8_t *row = rgba + static_cast<size_t>(y) * stride;
			for(int x = x0; x < x1; x += 4)
			{
				const int r = row[x * 4], g = row[x * 4 + 1], b = row[x * 4 + 2];
				yes += cond(r, g, b);
				n++;
			}
		}
		return n ? static_cast<double>(yes) / n : 0.0;
	};
	// смуга гри вгорі (вкладки «ДЖЕЙСОН І ЛЮСІЯ  КАРТА  ЖУРНАЛ»): темно-сіра, рівна
	auto bar = [](int r, int g, int b) { const int mx = std::max(r, std::max(g, b)), mn = std::min(r, std::min(g, b)); return mx < 95 && mx - mn < 30; };
	const double top = share(0.02, 0.012, 0.28, 0.075, bar);        // лише ліва частина: праворуч від неї — назви вкладок
	const double side = share(0.012, 0.12, 0.047, 0.55, bar);       // меню ліворуч (значки білі, тому поріг нижчий)
	// сама карта: світла (дороги, суша, вода), майже без темного
	const double light = share(0.2, 0.15, 0.8, 0.85, [](int r, int g, int b) { return (r * 3 + g * 6 + b) / 10 > 100; });
	if(why)
	{
		why[0] = top;
		why[1] = side;
		why[2] = light;
	}
	return top > 0.85 && side > 0.55 && light > 0.75;
}

void AnyPlayMapLocator::ToScreen(const APMapFit &fit, int w, int h, double x, double y, double *px, double *py)
{
	*px = w / 2.0 + (x - fit.cx) / fit.s;
	*py = h / 2.0 - (y - fit.cy) / fit.s;
}
