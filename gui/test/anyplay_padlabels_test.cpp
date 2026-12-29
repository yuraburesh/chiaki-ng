// Тест підписів «Кнопки свого геймпада».
// Запуск: g++ -std=c++17 -Wall -Wextra -I gui/include gui/test/anyplay_padlabels_test.cpp -o /tmp/anyplay_padlabels_test && /tmp/anyplay_padlabels_test
#include "anyplaypadlabels.h"

#include <cstdio>
#include <string>

int main()
{
	struct Case { APPadStyle style; const char *button, *label; };
	const Case cases[] = {
		{APPadStyle::Xbox, "PYRAMID", "Y"}, {APPadStyle::Xbox, "BOX", "X"}, {APPadStyle::Xbox, "CROSS", "A"}, {APPadStyle::Xbox, "MOON", "B"},
		{APPadStyle::Xbox, "L1", "LB"}, {APPadStyle::Xbox, "R2", "RT"}, {APPadStyle::Xbox, "R3", "RS"},
		{APPadStyle::Nintendo, "CROSS", "A"}, {APPadStyle::NintendoPos, "CROSS", "B"}, {APPadStyle::NintendoPos, "PYRAMID", "X"},
		{APPadStyle::Nintendo, "L2", "ZL"}, {APPadStyle::Nintendo, "L3", ""},
		{APPadStyle::Deck, "PYRAMID", "Y"}, {APPadStyle::Deck, "L2", ""},
		{APPadStyle::Same, "PYRAMID", ""}, {APPadStyle::Xbox, "DPAD_UP", ""}, {APPadStyle::Xbox, "RSTICK", ""}, {APPadStyle::Xbox, "", ""},
	};
	int failed = 0;
	for(const Case &c : cases)
		if(std::string(APPadLabel(c.style, c.button)) != c.label)
		{
			std::printf("FAIL %d %s: %s, треба %s\n", static_cast<int>(c.style), c.button, APPadLabel(c.style, c.button), c.label);
			failed++;
		}
	std::printf(failed ? "%d failed\n" : "all passed\n", failed);
	return failed ? 1 : 0;
}
