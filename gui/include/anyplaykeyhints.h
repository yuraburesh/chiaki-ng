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
	std::string button;   // CROSS, MOON, BOX, PYRAMID, L1, R1, L2, R2, L3, R3, DPAD_UP/RIGHT/DOWN/LEFT, DPAD_UD, DPAD_LR, LSTICK, RSTICK, LSTICK_LR, RSTICK_ROT
	float x = 0, y = 0;   // центр значка (пікселі шматка)
	float r = 0;          // радіус сірого кільця
	float score = 0;      // збіг зі зразком 0..1
	int level = 255;      // яскравість світлої частини значка
	bool plain = false;   // L1/R1/L2/R2 без кільця: звичайна дія, а не «тисни курки» міні-гри (автоматика транспорту)
	bool dim = false;     // гра показує кнопку сірою: дія зараз недоступна («ПРОЛОЖИТЬ МАРШРУТ (✕)», «ПОДСЕЧЬ (R2)»)
	bool weak = false;    // збіг слабший за звичайний: такий значок лише втримує вже показану підказку
};

struct APHintRow
{
	std::vector<APHintGlyph> glyphs;   // зліва направо
	float text_left = 0;   // де починається текст підказки ліворуч від значків (або лівий край значків, якщо тексту нема)
	float y = 0, r = 0;    // середина рядка й радіус значків
	bool plain = false;    // є значок без кільця (див. APHintGlyph::plain)
	bool dim = false;      // дія зараз недоступна (див. APHintGlyph::dim)
	bool weak = false;     // є слабкий значок (див. APHintGlyph::weak)
};

// 24.12: де шукати (пікселі знімка). Між повними переглядами кадру програма дивиться лише навколо вже
// знайдених підказок — так кадр можна перевіряти ~10 разів на секунду без зайвої роботи процесора
struct APHintRect
{
	float x0 = 0, y0 = 0, x1 = 0, y1 = 0;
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
		// roi: лише ці місця (nullptr — увесь кадр)
		static std::vector<APHintRow> Scan(const uint8_t *lum, int w, int h, std::vector<APHintUnknown> *unknown = nullptr,
			const std::vector<APHintRect> *roi = nullptr);
		// RGBA8 -> яскравість (той самий розрахунок, що в прототипі)
		static void Luma(const uint8_t *rgba, int w, int h, int stride, std::vector<uint8_t> *out);
};

#endif // ANYPLAY_KEY_HINTS_H
