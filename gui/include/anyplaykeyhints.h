// AnyPlay «Підказки клавіш»: гра (GTA VI) показує підказки з кнопками геймпада («ПОДНЯТЬ (L2)(R2)»).
// Тут розпізнаються значки кнопок PS у шматку кадру, щоб поруч показати клавішу клавіатури чи миші.
//
// Без Qt і без відеокарти: на вхід — яскравість пікселів (0..255) шматка кадру, приведеного до висоти кадру 1080
// (значок там має сіре кільце радіусом ~18,5 px). Виклик займає кілька мілісекунд, робиться у фоновому потоці.
#ifndef ANYPLAY_KEY_HINTS_H
#define ANYPLAY_KEY_HINTS_H

#include <cstdint>
#include <string>
#include <vector>

struct APHintGlyph
{
	std::string button;   // CROSS, MOON, BOX, PYRAMID, L1, R1, L2, R2, LSTICK, RSTICK, LSTICK_LR, RSTICK_ROT
	float x = 0, y = 0;   // центр значка (пікселі шматка)
	float r = 0;          // радіус сірого кільця
	float score = 0;      // збіг зі зразком 0..1
	bool weak = false;    // збіг слабший за звичайний: такий значок лише втримує вже показану підказку
};

struct APHintRow
{
	std::vector<APHintGlyph> glyphs;   // зліва направо
	float text_left = 0;   // де починається текст підказки ліворуч від значків (або лівий край значків, якщо тексту нема)
	float y = 0, r = 0;    // середина рядка й радіус значків
	bool weak = false;     // є слабкий значок (див. APHintGlyph::weak)
};

struct APHintUnknown
{
	float x = 0, y = 0, r = 0;
	std::string grid;      // сітка 20×20 ('#' білий), для журналу: так додаються нові зразки
	std::string nearest;   // найближчий зразок
	float score = 0;
};

class AnyPlayKeyHintScanner
{
	public:
		// lum: w*h байтів яскравості, рядок за рядком (stride = w)
		static std::vector<APHintRow> Scan(const uint8_t *lum, int w, int h, std::vector<APHintUnknown> *unknown = nullptr);
		// RGBA8 -> яскравість (той самий розрахунок, що в прототипі)
		static void Luma(const uint8_t *rgba, int w, int h, int stride, std::vector<uint8_t> *out);
};

#endif // ANYPLAY_KEY_HINTS_H
