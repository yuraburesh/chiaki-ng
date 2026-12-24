// AnyPlay «Підказки клавіш»: розпізнавання значків кнопок PS (див. anyplaykeyhints.h).
//
// 1. Кільце. Значок GTA VI — сіре кільце з тонкою чорною обвідкою з обох боків. Для кожної точки (через одну)
//    перевіряються 24 напрямки: на відстані R яскравість сіра (60..215) і на 20+ світліша, ніж трохи ззовні й трохи
//    всередині. Щоб не перебирати все, напрямки йдуть урозкид і перевірка кидається після 7 невдач.
// 2. Уточнення центру й радіуса з точністю до півпікселя.
// 3. Символ усередині: сітка 20×20 білих пікселів порівнюється зі зразками (anyplaykeyhints_templates.inc)
//    з невеликими зсувами. Приймається, лише якщо збіг ≥ 0,88 і другий зразок гірший щонайменше на 0,03: краще не показати
//    підказку, ніж показати неправильну клавішу.
// 4. Значки в один рядок групуються, ліворуч від них шукається білий текст підказки — туди стане клавіша.
#include "anyplaykeyhints.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr int kGrid = 20;
constexpr int kAngles = 24;
constexpr int kNeed = 18;          // скільки з 24 напрямків мають збігтися
constexpr float kInner = 0.80f;    // сітка символу — квадрат зі стороною 2 * 0,8 радіуса кільця
constexpr float kAccept = 0.88f;
constexpr float kMargin = 0.03f;
// слабкий збіг (кадр стиснутий, значок на пів дороги в анімації): сам підказку не показує, лише втримує її від блимання
constexpr float kWeakAccept = 0.80f;
constexpr float kWeakMargin = 0.02f;

struct Template { const char *name; int real; const char *rows; };
const Template kTemplates[] = {
#include "anyplaykeyhints_templates.inc"
};
constexpr int kTemplateCount = sizeof(kTemplates) / sizeof(kTemplates[0]);

struct Image
{
	const uint8_t *p;
	int w, h;
	inline int at(int x, int y) const { return p[y * w + x]; }
	float bil(float x, float y) const
	{
		if(x < 0 || y < 0 || x >= w - 1 || y >= h - 1)
			return 0.0f;
		const int x0 = static_cast<int>(x), y0 = static_cast<int>(y);
		const float fx = x - x0, fy = y - y0;
		const uint8_t *q = p + y0 * w + x0;
		return q[0] * (1 - fx) * (1 - fy) + q[1] * fx * (1 - fy) + q[w] * (1 - fx) * fy + q[w + 1] * fx * fy;
	}
};

struct RingTable
{
	int radius;
	int margin;
	int off[kAngles][11];  // зсуви індексу пікселя: r-5 … r+5
};

RingTable MakeTable(int R, int w)
{
	RingTable t;
	t.radius = R;
	t.margin = R + 7;
	for(int k = 0; k < kAngles; k++)
	{
		const double a = 2 * kPi * k / kAngles;
		const double c = std::cos(a), s = std::sin(a);
		for(int i = 0; i < 11; i++)
		{
			const double r = R - 5 + i;
			t.off[k][i] = static_cast<int>(std::lround(s * r)) * w + static_cast<int>(std::lround(c * r));
		}
	}
	return t;
}

// порядок напрямків урозкид: невдала точка відкидається після кількох перевірок
const int kOrder[kAngles] = {0, 12, 6, 18, 3, 15, 9, 21, 1, 13, 7, 19, 4, 16, 10, 22, 2, 14, 8, 20, 5, 17, 11, 23};

// вид A (підказки внизу праворуч): сіре кільце з чорною обвідкою з обох боків
int RingScore(const uint8_t *c, const RingTable &t)
{
	int ok = 0, bad = 0;
	int peaks[kAngles];
	for(int n = 0; n < kAngles; n++)
	{
		const int *o = t.off[kOrder[n]];
		int pk = c[o[3]];
		for(int i = 4; i <= 7; i++) pk = std::max(pk, static_cast<int>(c[o[i]]));
		const int ou = std::min(std::min(c[o[8]], c[o[9]]), c[o[10]]);
		const int in = std::min(std::min(c[o[0]], c[o[1]]), c[o[2]]);
		peaks[n] = pk;
		if(pk >= 60 && pk <= 215 && pk - ou >= 20 && pk - in >= 20)
			ok++;
		else if(++bad > kAngles - kNeed || (n < 4 && bad > 1) || (n < 8 && bad > 3))
			return 0;   // швидка відмова: більшість точок кадру відпадає на 2–3 напрямках
	}
	// сірий однаковий по колу (розкид < 26)
	double sum = 0, sq = 0;
	for(int v : peaks) { sum += v; sq += static_cast<double>(v) * v; }
	const double mean = sum / kAngles;
	const double var = sq / kAngles - mean * mean;
	return var < 26.0 * 26.0 ? ok : 0;
}

// вид B (більшість підказок GTA VI: внизу праворуч і біля предметів): світлий круг у тонкій чорній обвідці, усередині чорний символ
int DiscScore(const uint8_t *c, const RingTable &t, int *level)
{
	int ok = 0, bad = 0;
	int inner[kAngles];
	for(int n = 0; n < kAngles; n++)
	{
		const int *o = t.off[kOrder[n]];
		const int v = std::min(std::min(c[o[4]], c[o[5]]), c[o[6]]);
		const int in = std::max(c[o[1]], c[o[2]]);
		const int ou = std::max(std::max(c[o[7]], c[o[8]]), c[o[9]]);
		inner[n] = in;
		// зовні — світліше (видно обвідку) або теж темно (темне тло, обвідка зливається з ним)
		if(v <= 90 && in - v >= 35 && (ou - v >= 15 || ou <= 100))
			ok++;
		else if(++bad > kAngles - kNeed || (n < 4 && bad > 1) || (n < 8 && bad > 3))
			return 0;   // швидка відмова: більшість точок кадру відпадає на 2–3 напрямках
	}
	double sum = 0, sq = 0;
	for(int v : inner) { sum += v; sq += static_cast<double>(v) * v; }
	const double mean = sum / kAngles;
	const double var = sq / kAngles - mean * mean;
	*level = static_cast<int>(mean);
	return var < 24.0 * 24.0 ? ok : 0;
}

// style 0 — вид A (сіре кільце, r — радіус кільця), 1 — вид B (світлий круг, r — радіус чорної обвідки)
struct Candidate { int score; float x, y, r; int style; int level; };

float RingFit(const Image &img, float x, float y, float r, float sign, int angles)
{
	struct Trig { float c[32], s[32]; Trig() { for(int k = 0; k < 32; k++) { c[k] = std::cos(2 * kPi * k / 32); s[k] = std::sin(2 * kPi * k / 32); } } };
	static const Trig trig;
	const int step = 32 / angles;   // 16 або 32 напрямки
	float s = 0;
	for(int k = 0; k < 32; k += step)
	{
		const float cs = trig.c[k], sn = trig.s[k];
		s += img.bil(x + cs * r, y + sn * r)
		     - 0.5f * (img.bil(x + cs * (r + 2.5f), y + sn * (r + 2.5f)) + img.bil(x + cs * (r - 2.5f), y + sn * (r - 2.5f)));
	}
	return s * sign;
}

// уточнення центру й радіуса: спершу крок 1 px, потім 0,5 px
void Refine(const Image &img, Candidate *c)
{
	const float sign = c->style == 0 ? 1.0f : -1.0f;   // A: світлий хребет, B: темна обвідка
	float best = -1e9f, bx = c->x, by = c->y, br = c->r;
	for(int dx = -2; dx <= 2; dx++)
		for(int dy = -2; dy <= 2; dy++)
			for(int dr = -3; dr <= 3; dr++)
			{
				const float s = RingFit(img, c->x + dx, c->y + dy, c->r + dr, sign, 16);
				if(s > best) { best = s; bx = c->x + dx; by = c->y + dy; br = c->r + dr; }
			}
	const float cx = bx, cy = by, cr = br;
	best = -1e9f;
	for(int dx = -1; dx <= 1; dx++)
		for(int dy = -1; dy <= 1; dy++)
			for(int dr = -1; dr <= 1; dr++)
			{
				const float x = cx + dx * 0.5f, y = cy + dy * 0.5f, r = cr + dr * 0.5f;
				const float s = RingFit(img, x, y, r, sign, 32);
				if(s > best) { best = s; bx = x; by = y; br = r; }
			}
	c->x = bx; c->y = by; c->r = br;
}

// напівсторона сітки символу і поріг білого для кожного виду
float GridHalf(const Candidate &c) { return c.style == 0 ? c.r * kInner : c.r; }
float WhiteLevel(const Candidate &c) { return c.style == 0 ? 160.0f : std::max(40.0f, c.level * 0.6f); }

void Patch(const Image &img, float cx, float cy, float half, float thr, uint8_t out[kGrid * kGrid])
{
	for(int j = 0; j < kGrid; j++)
		for(int i = 0; i < kGrid; i++)
		{
			const float u = (i + 0.5f) / kGrid * 2 - 1, v = (j + 0.5f) / kGrid * 2 - 1;
			out[j * kGrid + i] = img.bil(cx + u * half, cy + v * half) >= thr ? 1 : 0;
		}
}

struct Masks
{
	bool inside[kGrid * kGrid];
	int count = 0;
	uint8_t tpl[kTemplateCount][kGrid * kGrid];
	bool face[kTemplateCount];   // ✕ ○ □ △ і стіки — бувають у виді B
	bool faint[kTemplateCount];  // «тримай» (L2_HOLD…): символ ледь сірий на білому — сітка за вищим порогом
	Masks()
	{
		for(int j = 0; j < kGrid; j++)
			for(int i = 0; i < kGrid; i++)
			{
				const float u = (i + 0.5f) / kGrid * 2 - 1, v = (j + 0.5f) / kGrid * 2 - 1;
				inside[j * kGrid + i] = u * u + v * v <= 0.75f * 0.75f;
				count += inside[j * kGrid + i] ? 1 : 0;
			}
		for(int t = 0; t < kTemplateCount; t++)
		{
			for(int n = 0; n < kGrid * kGrid; n++)
				tpl[t][n] = kTemplates[t].rows[n] == '#' ? 1 : 0;
			const std::string name = kTemplates[t].name;
			const auto ends = [&](const char *suf) { const std::string x(suf); return name.size() > x.size() && name.compare(name.size() - x.size(), x.size(), x) == 0; };
			faint[t] = ends("_HOLD");
			face[t] = name == "CROSS" || name == "MOON" || name == "BOX" || name == "PYRAMID" ||
			          name == "LSTICK" || name == "RSTICK" || faint[t] || ends("_ROT");
		}
	}
};

const Masks &GetMasks()
{
	static const Masks m;
	return m;
}

// найкращий зразок: індекс, збіг, відрив від другого; grid — сітка, що дала найкращий збіг (для журналу)
void Classify(const Image &img, const Candidate &c, int *index, float *score, float *margin, std::string *grid)
{
	const Masks &m = GetMasks();
	float best[kTemplateCount] = {};
	uint8_t p[kGrid * kGrid];
	float top = -1;
	const float half = GridHalf(c);
	// вид B: звичайний поріг (чорний символ) і високий (ледь сірий символ значків «тримай» на риболовлі)
	const int passes = c.style == 1 ? 2 : 1;
	for(int pass = 0; pass < passes; pass++)
	for(int dx = -1; dx <= 1; dx++)
		for(int dy = -1; dy <= 1; dy++)
			for(int dr = -1; dr <= 1; dr++)
			{
				const float thr = pass == 0 ? WhiteLevel(c) : std::max(40.0f, c.level * 0.9f);
				Patch(img, c.x + dx, c.y + dy, half * (1.0f + dr * 0.04f), thr, p);
				for(int t = 0; t < kTemplateCount; t++)
				{
					if(c.style == 1 && !m.face[t])
						continue;
					if(m.faint[t] != (pass == 1))
						continue;
					int same = 0;
					for(int n = 0; n < kGrid * kGrid; n++)
						same += (m.inside[n] && p[n] == m.tpl[t][n]) ? 1 : 0;
					const float s = static_cast<float>(same) / m.count;
					if(s > best[t])
						best[t] = s;
					if(s > top && grid)
					{
						top = s;
						grid->assign(kGrid * kGrid, '.');
						for(int n = 0; n < kGrid * kGrid; n++)
							if(p[n]) (*grid)[n] = '#';
					}
				}
			}
	int b = 0;
	for(int t = 1; t < kTemplateCount; t++)
		if(best[t] > best[b]) b = t;
	float second = 0;
	for(int t = 0; t < kTemplateCount; t++)
		if(t != b) second = std::max(second, best[t]);
	*index = b;
	*score = best[b];
	*margin = best[b] - second;
}

// ліворуч від значків шукаємо білий текст підказки (білі літери з чорною обвідкою) у смузі рядка.
// Стовпчик — текст, якщо в ньому є білі точки з темною поруч (обвідка літери): світле небо чи стіна текстом не стануть.
float TextLeft(const Image &img, float x_start, float y, float r)
{
	const int y0 = std::max(0, static_cast<int>(y - 0.45f * r));
	const int y1 = std::min(img.h - 1, static_cast<int>(y + 0.45f * r));
	const int gap_max = static_cast<int>(1.3f * r);
	const int limit = std::max(4, static_cast<int>(x_start - 30 * r));
	int last = -1, gap = 0;
	for(int x = std::min(static_cast<int>(x_start), img.w - 5); x >= limit; x--)
	{
		int bright = 0;
		for(int yy = y0; yy <= y1 && bright < 2; yy++)
		{
			if(img.at(x, yy) < 190)
				continue;
			int dark = 255;
			for(int d = 2; d <= 4; d++)
				dark = std::min({dark, img.at(x - d, yy), img.at(x + d, yy)});
			bright += dark <= 80 ? 1 : 0;
		}
		if(bright >= 2) { last = x; gap = 0; }
		else if(++gap > gap_max) break;
	}
	return last >= 0 ? static_cast<float>(last) : x_start;
}

} // namespace

void AnyPlayKeyHintScanner::Luma(const uint8_t *rgba, int w, int h, int stride, std::vector<uint8_t> *out)
{
	out->resize(static_cast<size_t>(w) * h);
	uint8_t *o = out->data();
	for(int y = 0; y < h; y++)
	{
		const uint8_t *p = rgba + static_cast<size_t>(y) * stride;
		for(int x = 0; x < w; x++, p += 4)
			*o++ = static_cast<uint8_t>((p[0] * 77 + p[1] * 150 + p[2] * 29) >> 8);
	}
}

std::vector<APHintRow> AnyPlayKeyHintScanner::Scan(const uint8_t *lum, int w, int h, std::vector<APHintUnknown> *unknown,
	const std::vector<APHintRect> *roi)
{
	std::vector<APHintRow> rows;
	if(!lum || w < 64 || h < 64)
		return rows;
	const Image img{lum, w, h};
	std::vector<Candidate> found;
	auto scan_rect = [&](const RingTable &t, int R, int style, int x0, int y0, int x1, int y1) {
		x0 = std::max(x0, t.margin) & ~1;   // парні точки, як у повному перегляді: ті самі кандидати
		y0 = std::max(y0, t.margin) & ~1;
		x1 = std::min(x1, w - t.margin);
		y1 = std::min(y1, h - t.margin);
		for(int y = y0; y < y1; y += 2)
		{
			const uint8_t *row = lum + y * w;
			for(int x = x0; x < x1; x += 2)
			{
				int level = 0;
				const int s = style == 0 ? RingScore(row + x, t) : DiscScore(row + x, t, &level);
				if(s >= kNeed)
					found.push_back({s, static_cast<float>(x), static_cast<float>(y), static_cast<float>(R), style, level});
			}
		}
	};
	auto scan = [&](int R, int style, int x_from) {
		const RingTable t = MakeTable(R, w);
		if(!roi)
		{
			scan_rect(t, R, style, x_from, 0, w, h);
			return;
		}
		for(const APHintRect &r : *roi)
			scan_rect(t, R, style, std::max(x_from, static_cast<int>(r.x0)), static_cast<int>(r.y0),
				static_cast<int>(std::ceil(r.x1)), static_cast<int>(std::ceil(r.y1)));
	};
	// вид A гра ставить у правий нижній кут: шукаємо лише в правій половині (удвічі швидше)
	for(int R : {16, 18, 20, 22})
		scan(R, 0, w / 2);
	for(int R : {13, 15, 17})
		scan(R, 1, 0);
	std::stable_sort(found.begin(), found.end(), [](const Candidate &a, const Candidate &b) { return a.score > b.score; });
	std::vector<Candidate> kept;
	for(const Candidate &c : found)
	{
		bool near = false;
		for(const Candidate &k : kept)
		{
			const float d = std::max(c.r, k.r) * 0.8f;   // різні види не глушать один одного: кращий обереться після розпізнавання
			near |= c.style == k.style && (c.x - k.x) * (c.x - k.x) + (c.y - k.y) * (c.y - k.y) <= d * d;
		}
		if(!near)
			kept.push_back(c);
		if(kept.size() >= 32)   // стільки значків на екрані не буває: далі — шум
			break;
	}

	std::vector<APHintGlyph> glyphs;
	for(Candidate c : kept)
	{
		Refine(img, &c);
		int index = 0;
		float score = 0, margin = 0;
		std::string grid;
		Classify(img, c, &index, &score, &margin, unknown ? &grid : nullptr);
		const float outer = c.style == 0 ? c.r + 2.5f : c.r + 1.0f;   // зовнішній край значка
		const bool strong = score >= kAccept && margin >= kMargin;
		// значки «тримай» розпізнаються за ледь сірим символом: слабкий збіг з ними — це просто білий круг, не значок
		if(strong || (score >= kWeakAccept && margin >= kWeakMargin && !GetMasks().faint[index]))
		{
			APHintGlyph g;
			g.button = kTemplates[index].name;
			if(g.button == "L2_HOLD")
				g.button = "L2";            // «тримай L2» для клавіш і автоматики те саме, що L2
			else if(g.button == "LSTICK_HOLD")
				g.button = "LSTICK_LR";     // ‹L›: лівий стік вліво-вправо (виважувати рибу)
			g.x = c.x; g.y = c.y; g.r = outer; g.score = score; g.weak = !strong;
			// той самий значок, знайдений обома видами, — лишаємо кращий
			bool dup = false;
			for(APHintGlyph &o : glyphs)
				if(std::fabs(o.x - g.x) < o.r && std::fabs(o.y - g.y) < o.r)
				{
					dup = true;
					if(g.weak < o.weak || (g.weak == o.weak && g.score > o.score)) o = g;
				}
			if(!dup)
				glyphs.push_back(g);
		}
		if(!strong && unknown && score >= 0.7f)
		{
			APHintUnknown u;
			u.x = c.x; u.y = c.y; u.r = outer;
			u.grid = grid;
			u.nearest = kTemplates[index].name;
			u.score = score;
			unknown->push_back(u);
		}
	}

	if(unknown)   // невідомий лише там, де нічого не розпізнали
		unknown->erase(std::remove_if(unknown->begin(), unknown->end(), [&](const APHintUnknown &u) {
			for(const APHintGlyph &g : glyphs)
				if(!g.weak && std::fabs(g.x - u.x) < g.r && std::fabs(g.y - u.y) < g.r)
					return true;
			return false;
		}), unknown->end());

	// рядки: значки на одній висоті поруч один з одним
	std::sort(glyphs.begin(), glyphs.end(), [](const APHintGlyph &a, const APHintGlyph &b) { return a.x < b.x; });
	std::vector<bool> used(glyphs.size(), false);
	for(size_t i = 0; i < glyphs.size(); i++)
	{
		if(used[i])
			continue;
		APHintRow row;
		row.glyphs.push_back(glyphs[i]);
		used[i] = true;
		for(size_t j = i + 1; j < glyphs.size(); j++)
		{
			const APHintGlyph &last = row.glyphs.back();
			if(!used[j] && std::fabs(glyphs[j].y - last.y) < 0.4f * last.r && glyphs[j].x - last.x < 2.8f * last.r)
			{
				row.glyphs.push_back(glyphs[j]);
				used[j] = true;
			}
		}
		float ys = 0, rs = 0;
		for(const APHintGlyph &g : row.glyphs) { ys += g.y; rs += g.r; row.weak = row.weak || g.weak; }
		row.y = ys / row.glyphs.size();
		row.r = rs / row.glyphs.size();
		const float left = row.glyphs.front().x - row.glyphs.front().r * 1.15f;
		row.text_left = TextLeft(img, std::max(0.0f, left), row.y, row.r);
		rows.push_back(row);
	}
	std::sort(rows.begin(), rows.end(), [](const APHintRow &a, const APHintRow &b) { return a.y < b.y; });
	return rows;
}
