// AnyPlay «Режим кіно» (196): у кіносцені GTA VI написи AnyPlay (показники, режим, поради) самі ховаються.
//
// Ознака кіносцени — не чорні смуги (вони бувають не завжди), а зникла мінікарта: під час гри її рамка завжди стоїть
// внизу ліворуч. Рамки нема ще в біноклі, гардеробі, магазині, на паузі й великій карті, але там гра показує підказки
// з кнопками. Тож кіносцена — це кілька секунд поспіль без рамки і без жодної підказки з кнопкою.
// Помилка тут недорога: сховані написи повертаються, щойно видно рамку чи підказку гри.
//
// Без Qt: перевіряється тестом gui/test/anyplay_cinema_test.cpp.
#ifndef ANYPLAY_CINEMA_H
#define ANYPLAY_CINEMA_H

#include <cstdint>

class AnyPlayCinema
{
	public:
		// Наскільки чотири сторони рамки мінікарти (ліва, верхня, права, нижня) схожі на тонку світлу лінію, 0..1.
		// lum: яскравість кадру гри w*h (16:9, від 960×540)
		static void MinimapSides(const uint8_t *lum, int w, int h, float out[4]);
		// Рамка: є; схоже, що є (на світлому тлі й на сірій мінікарті в приміщенні видно лише одну сторону); нема
		enum class Minimap { None, Maybe, Yes };
		static Minimap FindMinimap(const float sides[4]);
		static Minimap FindMinimap(const uint8_t *lum, int w, int h);

		// Новий кадр: чи видно мінікарту, чи є підказка гри з кнопкою. Повертає, чи зараз кіносцена
		bool Update(int64_t now_ms, Minimap minimap, bool prompt);
		bool Active() const { return active; }
		void Reset();

	private:
		bool active = false;
		bool seen_map = false;      // рамку в цій грі вже бачили: до того (заставка, меню приставки) нічого не вирішуємо
		int64_t since_ms = -1;      // відколи поспіль нема ні рамки, ні підказок
		int64_t last_ms = -1;
		int frames = 0;             // ... і в скількох кадрах
		int maybe = 0;              // кадрів поспіль зі «схоже, що є»
};

#endif // ANYPLAY_CINEMA_H
