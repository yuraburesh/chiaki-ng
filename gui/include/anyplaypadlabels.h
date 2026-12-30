// AnyPlay «Кнопки свого геймпада» (196): GTA VI на PS5 показує кнопки PlayStation, а в гравця може бути геймпад Xbox чи
// Nintendo. Тут — як та сама кнопка підписана на його геймпаді (порожньо — так само, як у грі, підпис не потрібен).
#ifndef ANYPLAY_PAD_LABELS_H
#define ANYPLAY_PAD_LABELS_H

#include <cstring>

enum class APPadStyle
{
	Same,           // PlayStation або невідомо: підписів не показуємо
	Xbox,
	Nintendo,       // кнопки спрацьовують за написами (A = ✕)
	NintendoPos,    // ... за місцем (нижня кнопка = ✕): налаштування «Кнопки за розташуванням»
	Deck            // Steam Deck та інші кишенькові ПК: A B X Y, а L1, R1, L2, R2 підписані так само, як у грі
};

inline const char *APPadLabel(APPadStyle style, const char *button)
{
	struct Row { const char *button, *xbox, *nintendo, *nintendo_pos, *deck; };
	static const Row rows[] = {
		{"CROSS",   "A",  "A",  "B",  "A"},
		{"MOON",    "B",  "B",  "A",  "B"},
		{"BOX",     "X",  "X",  "Y",  "X"},
		{"PYRAMID", "Y",  "Y",  "X",  "Y"},
		{"L1",      "LB", "L",  "L",  ""},
		{"R1",      "RB", "R",  "R",  ""},
		{"L2",      "LT", "ZL", "ZL", ""},
		{"R2",      "RT", "ZR", "ZR", ""},
		{"L3",      "LS", "",   "",   ""},
		{"R3",      "RS", "",   "",   ""},
	};
	for(const Row &r : rows)
		if(!std::strcmp(r.button, button))
			switch(style)
			{
				case APPadStyle::Xbox: return r.xbox;
				case APPadStyle::Nintendo: return r.nintendo;
				case APPadStyle::NintendoPos: return r.nintendo_pos;
				case APPadStyle::Deck: return r.deck;
				case APPadStyle::Same: return "";
			}
	return "";   // хрестовина й стіки на всіх геймпадах однакові
}

#endif // ANYPLAY_PAD_LABELS_H
