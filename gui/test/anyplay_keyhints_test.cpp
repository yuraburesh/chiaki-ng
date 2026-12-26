// AnyPlay: тест розпізнавання значків кнопок («Підказки клавіш») без Qt і без кадрів гри: значки малюються зі зразків.
// Запуск: g++ -std=c++17 -O2 -Wall -Wextra -I gui/include gui/test/anyplay_keyhints_test.cpp gui/src/anyplaykeyhints.cpp -o /tmp/anyplay_keyhints_test && /tmp/anyplay_keyhints_test
#include "anyplaykeyhints.h"

#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

struct Template { const char *name; int real; const char *rows; };
static const Template kTemplates[] = {
#include "../src/anyplaykeyhints_templates.inc"
};

static int failures = 0, checks = 0;
#define CHECK(cond, what) do { checks++; if(!(cond)) { failures++; std::printf("ПОМИЛКА %s:%d: %s [%s]\n", __FILE__, __LINE__, #cond, (what).c_str()); } } while(0)

constexpr int W = 960, H = 540;

struct Frame
{
	std::vector<uint8_t> p = std::vector<uint8_t>(W * H);
	explicit Frame(int base)   // тло з плавними переходами й дрібним шумом, як у стиснутому відео
	{
		unsigned seed = 7;
		for(int y = 0; y < H; y++)
			for(int x = 0; x < W; x++)
			{
				seed = seed * 1103515245u + 12345u;
				p[y * W + x] = static_cast<uint8_t>(base + 12 * std::sin(x * 0.02) + 10 * std::cos(y * 0.03) + static_cast<int>((seed >> 16) % 7) - 3);
			}
	}
	void Set(int x, int y, float v) { p[y * W + x] = static_cast<uint8_t>(v); }
};

static const char *Rows(const char *name)
{
	for(const Template &t : kTemplates)
		if(!std::strcmp(t.name, name))
			return t.rows;
	return nullptr;
}

// світла частина значка — за сіткою зразка (4×4 точки на піксель), навколо чорна обвідка завтовшки ~2 px
static void Draw(Frame *f, const char *name, float cx, float cy, float hw, float hh, bool key, int level)
{
	const char *rows = Rows(name);
	for(int y = static_cast<int>(cy - hh - 3); y <= cy + hh + 3; y++)
		for(int x = static_cast<int>(cx - hw - 3); x <= cx + hw + 3; x++)
		{
			float sum = 0;
			const float back = f->p[y * W + x];
			for(int s = 0; s < 16; s++)
			{
				const float dx = x + (s % 4 - 1.5f) / 4 - cx, dy = y + (s / 4 - 1.5f) / 4 - cy;
				const float d = key ? std::max(std::fabs(dx) - hw, std::fabs(dy) - hh) : std::sqrt(dx * dx + dy * dy) - hw;
				if(d > 1.0f) { sum += back; continue; }
				const int i = static_cast<int>((dx / hw + 1) * 10), j = static_cast<int>((dy / hh + 1) * 10);
				const bool lit = d < -1.0f && i >= 0 && j >= 0 && i < 20 && j < 20 && rows[j * 20 + i] == '#';
				sum += lit ? level : 8;
			}
			f->Set(x, y, sum / 16);
		}
}

static void DrawDpad(Frame *f, int cx, int cy, int lit, int lit2 = -1)
{
	static const int dir[4][2] = {{0, -1}, {1, 0}, {0, 1}, {-1, 0}};
	for(int k = 0; k < 4; k++)
		for(int a = 5; a <= 16; a++)
			for(int b = -6; b <= 6; b++)
			{
				const bool edge = a <= 6 || a >= 15 || b <= -5 || b >= 5;
				f->Set(cx + dir[k][0] * a + dir[k][1] * b, cy + dir[k][1] * a + dir[k][0] * b, edge ? 8 : k == lit || k == lit2 ? 246 : 98);
			}
}

static std::string Names(const std::vector<APHintRow> &rows)
{
	std::string s;
	for(const APHintRow &r : rows)
		for(const APHintGlyph &g : r.glyphs)
			s += (s.empty() ? "" : " ") + g.button + (g.weak ? "?" : "");
	return s;
}

static void test_buttons()
{
	struct { const char *tpl, *want; bool key; float hh; } cases[] = {
		{"CROSS", "CROSS", false, 0}, {"MOON#2", "MOON", false, 0}, {"BOX", "BOX", false, 0}, {"PYRAMID", "PYRAMID", false, 0},
		{"L3", "L3", false, 0}, {"R3", "R3", false, 0}, {"RSTICK", "RSTICK", false, 0},
		{"L1_KEY", "L1", true, 12.5f}, {"R1_KEY", "R1", true, 12.5f}, {"L2_KEY", "L2", true, 14.5f}, {"R2_KEY", "R2", true, 14.5f}};
	for(const auto &c : cases)
		for(int base : {40, 120, 190})
			for(int shift = 0; shift < 4; shift++)   // положення не на парному пікселі не має значення
			{
				Frame f(base);
				const float x = 700 + shift * 0.5f + shift, y = 300 + shift * 1.5f;
				Draw(&f, c.tpl, x, y, c.key ? 15.0f : 14.5f, c.key ? c.hh : 14.5f, c.key, 246);
				const auto rows = AnyPlayKeyHintScanner::Scan(f.p.data(), W, H);
				const std::string what = std::string(c.tpl) + " тло " + std::to_string(base) + " зсув " + std::to_string(shift) + " → " + Names(rows);
				CHECK(Names(rows) == c.want, what);
				if(rows.size() == 1)
				{
					CHECK(std::fabs(rows[0].glyphs[0].x - x) < 1.6f && std::fabs(rows[0].glyphs[0].y - y) < 1.6f, what);
					CHECK(!rows[0].dim, what);
					CHECK(rows[0].plain == c.key, what);
				}
			}
}

static void test_dim()   // недоступна дія: значок сірий
{
	for(const char *name : {"CROSS", "BOX", "L3"})
	{
		Frame f(150);
		Draw(&f, name, 700, 300, 14.5f, 14.5f, false, 105);
		const auto rows = AnyPlayKeyHintScanner::Scan(f.p.data(), W, H);
		CHECK(rows.size() == 1 && rows[0].dim, name + (" → " + Names(rows)));
	}
}

static void test_dpad()
{
	const char *names[4] = {"DPAD_UP", "DPAD_RIGHT", "DPAD_DOWN", "DPAD_LEFT"};
	for(int k = 0; k < 4; k++)
		for(int shift = 0; shift < 2; shift++)
		{
			Frame f(170);
			DrawDpad(&f, 500 + shift, 200 + shift, k);
			CHECK(Names(AnyPlayKeyHintScanner::Scan(f.p.data(), W, H)) == names[k], std::string(names[k]));
		}
	for(int base : {0, 60, 170})   // дві білі пелюстки навпроти (бінокль)
		for(int k = 0; k < 2; k++)
		{
			Frame f(base);
			DrawDpad(&f, 500, 200, k, k + 2);
			CHECK(Names(AnyPlayKeyHintScanner::Scan(f.p.data(), W, H)) == (k ? "DPAD_LR" : "DPAD_UD"), std::string("пара пелюсток, тло ") + std::to_string(base));
		}
	{
		Frame f(170);   // дві білі поруч: такої кнопки нема
		DrawDpad(&f, 500, 200, 0, 1);
		CHECK(AnyPlayKeyHintScanner::Scan(f.p.data(), W, H).empty(), std::string("дві сусідні пелюстки"));
	}
	Frame f(170);   // жодна пелюстка не біла: натискати нічого
	DrawDpad(&f, 500, 200, -1);
	CHECK(AnyPlayKeyHintScanner::Scan(f.p.data(), W, H).empty(), std::string("хрестовина без білої пелюстки"));
}

static void test_roi_and_empty()
{
	Frame f(120);
	CHECK(AnyPlayKeyHintScanner::Scan(f.p.data(), W, H).empty(), std::string("порожній кадр"));
	Draw(&f, "BOX", 700, 300, 14.5f, 14.5f, false, 246);
	Draw(&f, "L1_KEY", 200, 100, 15, 12.5f, true, 246);
	const std::vector<APHintRect> roi{{660, 270, 740, 330}};
	CHECK(Names(AnyPlayKeyHintScanner::Scan(f.p.data(), W, H, nullptr, &roi)) == "BOX", std::string("лише навколо підказки"));
	CHECK(Names(AnyPlayKeyHintScanner::Scan(f.p.data(), W, H)) == "L1 BOX", std::string("увесь кадр"));
}

int main()
{
	test_buttons();
	test_dim();
	test_dpad();
	test_roi_and_empty();
	std::printf("перевірок %d, помилок %d\n", checks, failures);
	return failures ? 1 : 0;
}
