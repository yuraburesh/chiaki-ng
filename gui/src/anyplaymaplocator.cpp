#include "anyplaymaplocator.h"

#include <algorithm>
#include <cmath>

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
	std::vector<float> acc(static_cast<size_t>(cw) * ch);
	std::vector<int> ix(few.size()), iy(few.size());
	const int n = std::max(2, p.scales);
	for(int si = 0; si < n; si++)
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
		if(score > best.score)
		{
			const size_t j = static_cast<size_t>(it - acc.begin());
			best.score = score;
			best.s = s;
			best.cx = ext[0] + (static_cast<double>(j % cw) + 0.5) * coarse_u;
			best.cy = ext[3] - (static_cast<double>(j / cw) + 0.5) * coarse_u;
		}
	}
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

APMapFit AnyPlayMapLocator::Locate(const uint8_t *rgba, int w, int h, int stride, const APMapLocatorParams &p, const APMapFit *hint) const
{
	APMapFit fit;
	if(!Ready() || !rgba || w < 64 || h < 64)
		return fit;
	const std::vector<Pt> pts = Points(rgba, w, h, stride, p, 12);
	if(pts.size() < 200)
		return fit;   // на кадрі майже нічого світлого: це не карта
	const std::vector<Pt> dense = Points(rgba, w, h, stride, p, 6);
	if(hint && hint->s > 0)
	{
		fit = Refine(dense, w, h, *hint);
		if(fit.score >= p.min_score)
		{
			fit.ok = true;
			return fit;
		}
	}
	fit = Coarse(pts, w, h, p);
	if(fit.s <= 0)
		return fit;
	fit = Refine(dense, w, h, fit);
	fit.ok = fit.score >= p.min_score;
	return fit;
}

void AnyPlayMapLocator::ToScreen(const APMapFit &fit, int w, int h, double x, double y, double *px, double *py)
{
	*px = w / 2.0 + (x - fit.cx) / fit.s;
	*py = h / 2.0 - (y - fit.cy) / fit.s;
}
