// AnyPlay «Підказки клавіш»: розпізнавання значків кнопок PS (див. anyplaykeyhints.h).
//
// 1. Кільце. Значок GTA VI — сіре кільце з тонкою чорною обвідкою з обох боків. Для кожної точки (через одну)
//    перевіряються 24 напрямки: на відстані R яскравість сіра (60..215) і на 20+ світліша, ніж трохи ззовні й трохи
//    всередині. Щоб не перебирати все, напрямки йдуть урозкид і перевірка кидається після 7 невдач.
// 2. Уточнення центру й радіуса з точністю до півпікселя.
// 3. Символ усередині: сітка 20×20 білих пікселів порівнюється зі зразками (anyplaykeyhints_templates.inc)
//    з невеликими зсувами. Приймається, лише якщо збіг ≥ 0,88 і другий зразок гірший щонайменше на 0,03: краще не показати
//    підказку, ніж показати неправильну клавішу.
//    L1/R1/L2/R2 без кільця — біла «клавіша» з пласким верхом (L1, R1) чи низом (L2, R2): шукається за рамкою (вид C).
//    Хрестовина — чотири пелюстки, потрібна біла, решта сірі: видно й без зразка (вид D).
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
		const int in = std::max(std::max(c[o[1]], c[o[2]]), c[o[3]]);   // 26.12: кути квадрата □ стоять рівно на 45° і гасили весь значок
		const int ou = std::max(std::max(c[o[7]], c[o[8]]), c[o[9]]);
		inner[n] = in;
		// зовні — світліше (видно обвідку) або теж темно (темне тло, обвідка зливається з ним)
		if(v <= 90 && in - v >= 35 && (ou - v >= 15 || ou <= 100))
			ok++;
		else if(++bad > kAngles - kNeed || (n < 4 && bad > 1) || (n < 8 && bad > 3))
			return 0;   // швидка відмова: більшість точок кадру відпадає на 2–3 напрямках
	}
	// світле однакове по колу. 26.12: кути △ і стрілки стіка сягають краю круга, і від пів пікселя зсуву значок то
	// впізнавався, то ні (мерехтіння). Тому 6 найтемніших напрямків не рахуємо
	std::sort(inner, inner + kAngles);
	double sum = 0, sq = 0;
	for(int n = 6; n < kAngles; n++) { sum += inner[n]; sq += static_cast<double>(inner[n]) * inner[n]; }
	const double mean = sum / (kAngles - 6);
	const double var = sq / (kAngles - 6) - mean * mean;
	*level = static_cast<int>(mean);
	return var < 24.0 * 24.0 ? ok : 0;
}

// style 0 — вид A (сіре кільце, r — радіус кільця), 1 — вид B (світлий круг, r — радіус чорної обвідки),
// 2 — вид C (біла клавіша L1/R1/L2/R2 в чорній обвідці, r × ry — напівширина й напіввисота обвідки)
struct Candidate { int score; float x, y, r; int style; int level; float ry = 0; };

// вид C, 26.12.2026 (меню карти «L1 … R1», риболовля «ПОДСЕЧЬ (R2)»). Точки обвідки спільні для обох форм: заокруглені
// кути (знизу в L1/R1, згори в L2/R2) не чіпаємо, їх відрізнить зразок
struct BadgePoint { int dx, dy, nx, ny; };   // точка обвідки відносно центру і напрям назовні
constexpr int kBadgePoints = 16;
constexpr int kBadgeNeed = 15;

struct BadgeTable
{
	int hw, hh, margin;
	int off[kBadgePoints][8];   // зсуви від обвідки: -4, -3, -2 (біле), -1, 0, +1 (обвідка), +2, +3 (зовні)
};

BadgeTable MakeBadgeTable(int hw, int hh, int w)
{
	static const int step[8] = {-4, -3, -2, -1, 0, 1, 2, 3};
	const BadgePoint pts[kBadgePoints] = {
		{0, -hh, 0, -1}, {0, hh, 0, 1}, {-hw, 0, -1, 0}, {hw, 0, 1, 0},
		{-7, -hh, 0, -1}, {7, hh, 0, 1}, {-hw, -4, -1, 0}, {hw, 4, 1, 0},
		{7, -hh, 0, -1}, {-7, hh, 0, 1}, {-hw, 4, -1, 0}, {hw, -4, 1, 0},
		{-4, -hh, 0, -1}, {4, hh, 0, 1}, {4, -hh, 0, -1}, {-4, hh, 0, 1}};
	BadgeTable t;
	t.hw = hw; t.hh = hh; t.margin = std::max(hw, hh) + 6;
	for(int k = 0; k < kBadgePoints; k++)
		for(int i = 0; i < 8; i++)
			t.off[k][i] = (pts[k].dy + pts[k].ny * step[i]) * w + pts[k].dx + pts[k].nx * step[i];
	return t;
}

int BadgeScore(const uint8_t *c, const BadgeTable &t, int *level)
{
	int ok = 0, bad = 0;
	int inner[kBadgePoints];
	for(int n = 0; n < kBadgePoints; n++)
	{
		const int *o = t.off[n];
		const int v = std::min(std::min(c[o[3]], c[o[4]]), c[o[5]]);
		const int in = std::max(std::max(c[o[0]], c[o[1]]), c[o[2]]);
		const int ou = std::max(c[o[6]], c[o[7]]);
		inner[n] = in;
		if(v <= 90 && in - v >= 35 && (ou - v >= 15 || ou <= 100))
			ok++;
		else if(++bad > kBadgePoints - kBadgeNeed)
			return 0;
	}
	double sum = 0, sq = 0;
	for(int v : inner) { sum += v; sq += static_cast<double>(v) * v; }
	const double mean = sum / kBadgePoints;
	*level = static_cast<int>(mean);
	return sq / kBadgePoints - mean * mean < 24.0 * 24.0 ? ok : 0;
}

float BadgeFit(const Image &img, float x, float y, float hw, float hh)
{
	float s = 0;
	for(int k = -2; k <= 2; k++)
	{
		const float a = k * 3.5f, b = k * 2.0f;
		for(int sign : {-1, 1})
		{
			s += img.bil(x + a, y + sign * (hh - 2.5f)) + 0.5f * img.bil(x + a, y + sign * (hh + 2.5f)) - 1.5f * img.bil(x + a, y + sign * hh);
			s += img.bil(x + sign * (hw - 2.5f), y + b) + 0.5f * img.bil(x + sign * (hw + 2.5f), y + b) - 1.5f * img.bil(x + sign * hw, y + b);
		}
	}
	return s;
}

void RefineBadge(const Image &img, Candidate *c)
{
	const Candidate at = *c;
	float best = -1e9f;
	for(int dx = -4; dx <= 4; dx++)
		for(int dy = -4; dy <= 4; dy++)
			for(int dw = -1; dw <= 1; dw++)
				for(int dh = -2; dh <= 2; dh++)
				{
					const float x = at.x + dx * 0.5f, y = at.y + dy * 0.5f, hw = at.r + dw * 0.5f, hh = at.ry + dh * 0.5f;
					const float s = BadgeFit(img, x, y, hw, hh);
					if(s > best) { best = s; c->x = x; c->y = y; c->r = hw; c->ry = hh; }
				}
}

// вид D, 26.12.2026: хрестовина. Чотири пелюстки в чорній обвідці на відстані ~10 px від центру; та, яку треба
// натиснути, біла, решта однаково сірі. Дві білі навпроти (бінокль «ИЗМЕНИТЬ МАСШТАБ») — DPAD_UD або DPAD_LR.
// Повертає назву кнопки або nullptr
struct DpadTable
{
	int margin = 20;
	int fill[4][3], side[4][6], end[4][3];
};

DpadTable MakeDpadTable(int w)
{
	static const int dir[4][2] = {{0, -1}, {1, 0}, {0, 1}, {-1, 0}};
	DpadTable t;
	for(int k = 0; k < 4; k++)
	{
		const int dx = dir[k][0], dy = dir[k][1];
		auto at = [&](int along, int across) { return (dy * along + dx * across) * w + dx * along + dy * across; };
		for(int i = 0; i < 3; i++)
		{
			t.fill[k][i] = at(10, (i - 1) * 2);
			t.end[k][i] = at(14 + i, 0);
			t.side[k][i] = at(10, -4 - i);
			t.side[k][3 + i] = at(10, 4 + i);
		}
	}
	return t;
}

const char *DpadButton(const uint8_t *c, const DpadTable &t)
{
	int level[4];
	for(int k = 0; k < 4; k++)
	{
		const int a = c[t.fill[k][0]], b = c[t.fill[k][1]], d = c[t.fill[k][2]];
		const int lo = std::min(std::min(a, b), d), hi = std::max(std::max(a, b), d);
		if(lo < 60 || hi - lo > 40)
			return nullptr;
		const int need = std::min(70, lo - 35);
		if(std::min(std::min(c[t.end[k][0]], c[t.end[k][1]]), c[t.end[k][2]]) > need
		   || std::min(std::min(c[t.side[k][0]], c[t.side[k][1]]), c[t.side[k][2]]) > need
		   || std::min(std::min(c[t.side[k][3]], c[t.side[k][4]]), c[t.side[k][5]]) > need)
			return nullptr;
		level[k] = (a + b + d) / 3;
	}
	int lit = 0, lit_lo = 255, lo = 255, hi = 0;
	for(int k = 0; k < 4; k++)
	{
		if(level[k] >= 170) { lit |= 1 << k; lit_lo = std::min(lit_lo, level[k]); }
		else { lo = std::min(lo, level[k]); hi = std::max(hi, level[k]); }
	}
	if(!lit || hi > 150 || hi - lo > 35 || lit_lo - hi < 60)
		return nullptr;
	switch(lit)
	{
		case 1: return "DPAD_UP";
		case 2: return "DPAD_RIGHT";
		case 4: return "DPAD_DOWN";
		case 8: return "DPAD_LEFT";
		case 5: return "DPAD_UD";
		case 10: return "DPAD_LR";
		default: return nullptr;
	}
}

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
float GridHalfY(const Candidate &c) { return c.style == 2 ? c.ry : GridHalf(c); }
float WhiteLevel(const Candidate &c) { return c.style == 0 ? 160.0f : std::max(40.0f, c.level * 0.6f); }

void Patch(const Image &img, float cx, float cy, float half, float half_y, float thr, uint8_t out[kGrid * kGrid])
{
	for(int j = 0; j < kGrid; j++)
		for(int i = 0; i < kGrid; i++)
		{
			const float u = (i + 0.5f) / kGrid * 2 - 1, v = (j + 0.5f) / kGrid * 2 - 1;
			out[j * kGrid + i] = img.bil(cx + u * half, cy + v * half_y) >= thr ? 1 : 0;
		}
}

struct Masks
{
	bool inside[kGrid * kGrid];
	int count = 0;
	uint8_t tpl[kTemplateCount][kGrid * kGrid];
	bool style[3][kTemplateCount];   // у якому виді буває зразок: A, B (✕ ○ □ △, стіки, L3/R3), C (*_KEY)
	std::string button[kTemplateCount];   // назва кнопки без позначки варіанта («MOON#2», «L1_KEY»)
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
			const bool key = ends("_KEY"), disc = ends("#2") || name == "L3" || name == "R3";
			style[0][t] = !key && !disc;
			style[1][t] = name == "CROSS" || name == "MOON" || name == "BOX" || name == "PYRAMID" ||
			          name == "LSTICK" || name == "RSTICK" || faint[t] || ends("_ROT") || disc;
			style[2][t] = key;
			button[t] = key ? name.substr(0, name.size() - 4) : name.substr(0, name.find('#'));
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
	const float half = GridHalf(c), half_y = GridHalfY(c);
	const int cells = c.style == 2 ? kGrid * kGrid : m.count;   // клавіша L1/R1 прямокутна: порівнюється вся сітка
	// вид B: звичайний поріг (чорний символ) і високий (ледь сірий символ значків «тримай» на риболовлі)
	const int passes = c.style == 1 ? 2 : 1;
	// спершу одна спроба без зсувів: далекий від усіх зразків кружок (фара, болт, літера) далі не перевіряємо
	float first = 0;
	for(int pass = 0; pass < passes; pass++)
	{
		Patch(img, c.x, c.y, half, half_y, pass == 0 ? WhiteLevel(c) : std::max(40.0f, c.level * 0.9f), p);
		for(int t = 0; t < kTemplateCount; t++)
		{
			if(!m.style[c.style][t] || m.faint[t] != (pass == 1))
				continue;
			int same = 0;
			for(int n = 0; n < kGrid * kGrid; n++)
				same += ((c.style == 2 || m.inside[n]) && p[n] == m.tpl[t][n]) ? 1 : 0;
			first = std::max(first, static_cast<float>(same) / cells);
		}
	}
	if(first < 0.62f)
	{
		*index = 0;
		*score = *margin = 0;
		return;
	}
	for(int pass = 0; pass < passes; pass++)
	for(int dx = -1; dx <= 1; dx++)
		for(int dy = -1; dy <= 1; dy++)
			for(int dr = -1; dr <= 1; dr++)
			{
				const float thr = pass == 0 ? WhiteLevel(c) : std::max(40.0f, c.level * 0.9f);
				Patch(img, c.x + dx, c.y + dy, half * (1.0f + dr * 0.04f), half_y * (1.0f + dr * 0.04f), thr, p);
				for(int t = 0; t < kTemplateCount; t++)
				{
					if(!m.style[c.style][t])
						continue;
					if(m.faint[t] != (pass == 1))
						continue;
					int same = 0;
					for(int n = 0; n < kGrid * kGrid; n++)
						same += ((c.style == 2 || m.inside[n]) && p[n] == m.tpl[t][n]) ? 1 : 0;
					const float s = static_cast<float>(same) / cells;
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
		if(m.button[t] != m.button[b]) second = std::max(second, best[t]);   // два зразки однієї кнопки не сперечаються
	*index = b;
	*score = best[b];
	*margin = best[b] - second;
}

// ліворуч від значків шукаємо білий текст підказки (білі літери з чорною обвідкою) у смузі рядка.
// Стовпчик — текст, якщо в ньому є білі точки з темною поруч (обвідка літери): світле небо чи стіна текстом не стануть.
// level — яскравість самого значка: сіра (недоступна) підказка має такий самий сірий текст, а не білий
float TextLeft(const Image &img, float x_start, float y, float r, int level)
{
	const bool dim = level < 165;
	const int lo = dim ? std::max(45, level * 7 / 10) : 190, hi = dim ? level * 13 / 10 : 255;
	const int edge = dim ? level * 45 / 100 : 80;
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
			const int v = img.at(x, yy);
			if(v < lo || v > hi)
				continue;
			int dark = 255;
			for(int d = 2; d <= 4; d++)
				dark = std::min({dark, img.at(x - d, yy), img.at(x + d, yy)});
			bright += dark <= edge ? 1 : 0;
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
	const std::vector<APHintRect> whole{{0, 0, static_cast<float>(w), static_cast<float>(h)}};
	const std::vector<APHintRect> &areas = roi ? *roi : whole;
	std::vector<Candidate> badges;
	for(const auto &size : {std::pair<int, int>{15, 12}, std::pair<int, int>{15, 14}})
	{
		const BadgeTable t = MakeBadgeTable(size.first, size.second, w);
		for(const APHintRect &a : areas)
			for(int y = std::max(static_cast<int>(a.y0), t.margin); y < std::min(static_cast<int>(std::ceil(a.y1)), h - t.margin); y += 2)
				for(int x = std::max(static_cast<int>(a.x0), t.margin) & ~1; x < std::min(static_cast<int>(std::ceil(a.x1)), w - t.margin); x += 2)
				{
					int level = 0;
					const int s = BadgeScore(lum + y * w + x, t, &level);
					if(s)
						badges.push_back({s, static_cast<float>(x), static_cast<float>(y), static_cast<float>(t.hw), 2, level, static_cast<float>(t.hh)});
				}
	}
	std::stable_sort(found.begin(), found.end(), [](const Candidate &a, const Candidate &b) { return a.score > b.score; });
	std::vector<Candidate> kept;
	for(const Candidate &c : found)
	{
		bool near = false;
		for(const Candidate &k : kept)
		{
			const float d = std::max(c.r, k.r) * 0.8f;   // різні види не глушать один одного: кращий обереться після розпізнавання
			near |= c.style == k.style && c.style != 2 && (c.x - k.x) * (c.x - k.x) + (c.y - k.y) * (c.y - k.y) <= d * d;
		}
		if(!near)
			kept.push_back(c);
		if(kept.size() >= 32)   // стільки значків на екрані не буває: далі — шум
			break;
	}

	// клавіші L1/R1/L2/R2: сусідні точки — той самий значок; обидві форми перевіряє розпізнавання
	std::stable_sort(badges.begin(), badges.end(), [](const Candidate &a, const Candidate &b) { return a.score > b.score; });
	const size_t discs = kept.size();
	for(const Candidate &c : badges)
	{
		bool near = false;
		for(size_t i = discs; i < kept.size(); i++)
			near |= c.ry == kept[i].ry && std::fabs(c.x - kept[i].x) < 12 && std::fabs(c.y - kept[i].y) < 10;
		if(!near)
			kept.push_back(c);
		if(kept.size() >= discs + 16)
			break;
	}

	std::vector<APHintGlyph> glyphs;
	for(Candidate c : kept)
	{
		if(c.style == 2)
			RefineBadge(img, &c);
		else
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
			g.button = GetMasks().button[index];
			if(g.button == "L2_HOLD")
				g.button = "L2";            // «тримай L2» для клавіш і автоматики те саме, що L2
			else if(g.button == "LSTICK_HOLD")
				g.button = "LSTICK_LR";     // ‹L›: лівий стік вліво-вправо (виважувати рибу)
			g.x = c.x; g.y = c.y; g.r = outer; g.score = score; g.weak = !strong;
			g.level = c.style == 0 ? 255 : c.level;
			g.dim = g.level < 165;
			g.plain = c.style == 2;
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
			u.nearest = GetMasks().button[index];
			u.score = score;
			unknown->push_back(u);
		}
	}

	const DpadTable dpad = MakeDpadTable(w);
	for(const APHintRect &a : areas)
		for(int y = std::max(static_cast<int>(a.y0), dpad.margin); y < std::min(static_cast<int>(std::ceil(a.y1)), h - dpad.margin); y += 2)
			for(int x = std::max(static_cast<int>(a.x0), dpad.margin); x < std::min(static_cast<int>(std::ceil(a.x1)), w - dpad.margin); x += 2)
			{
				const uint8_t *c = lum + y * w + x;
				if(c[dpad.fill[0][1]] < 60 || c[dpad.end[0][1]] > 70)   // майже всі точки кадру відпадають тут
					continue;
				const char *name = DpadButton(c, dpad);
				if(!name)
					continue;
				bool dup = false;
				for(const APHintGlyph &o : glyphs)
					dup |= std::fabs(o.x - x) < 20 && std::fabs(o.y - y) < 20;
				if(dup)
					continue;
				APHintGlyph g;
				g.button = name;
				g.x = static_cast<float>(x); g.y = static_cast<float>(y); g.r = 16.0f; g.score = 1.0f;
				glyphs.push_back(g);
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
		for(const APHintGlyph &g : row.glyphs) { ys += g.y; rs += g.r; row.weak = row.weak || g.weak; row.dim = row.dim || g.dim; row.plain = row.plain || g.plain; }
		row.y = ys / row.glyphs.size();
		row.r = rs / row.glyphs.size();
		const float left = row.glyphs.front().x - row.glyphs.front().r * 1.15f;
		row.text_left = TextLeft(img, std::max(0.0f, left), row.y, row.r, row.dim ? row.glyphs.front().level : 255);
		rows.push_back(row);
	}
	std::sort(rows.begin(), rows.end(), [](const APHintRow &a, const APHintRow &b) { return a.y < b.y; });
	return rows;
}
