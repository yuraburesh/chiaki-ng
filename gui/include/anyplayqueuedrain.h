// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// AnyPlay 195: «Швидкий відгук». Коли приставка шле кадри трохи частіше, ніж їх показує екран (60,00 проти 59,94 Гц),
// у черзі показу поволі накопичується зайвий кадр, і вся гра йде на ~17 мс пізніше, доки гравець не вийде. Видно це
// за тим, що показ кадру надовго став тривалішим за звичайний (програма чекає вільного місця в черзі). Тоді один кадр
// не показуємо: черга коротшає, і затримка вертається до найменшої. Чиста логіка без Qt, щоб її можна було перевірити
// тестом (gui/test/anyplay_queuedrain_test.cpp).
#ifndef CHIAKI_ANYPLAYQUEUEDRAIN_H
#define CHIAKI_ANYPLAYQUEUEDRAIN_H

#include <algorithm>
#include <cstdint>

class AnyPlayQueueDrain
{
public:
	void reset() { *this = AnyPlayQueueDrain(); }

	// Після показу нового кадру: busy_us — від початку малювання до кінця показу
	void notePresented(int64_t now_us, int64_t busy_us, double display_us)
	{
		if(busy_us < 0 || display_us <= 0)
			return;
		if(bucket_start_us_ == 0)
			bucket_start_us_ = now_us;
		if(now_us - bucket_start_us_ >= BUCKET_US)   // «звичайна» тривалість — найменша за останні 5–10 с
		{
			prev_min_us_ = cur_min_us_;
			cur_min_us_ = NONE;
			bucket_start_us_ = now_us;
		}
		cur_min_us_ = std::min(cur_min_us_, busy_us);
		const int64_t base = std::min(cur_min_us_, prev_min_us_);
		if(static_cast<double>(busy_us - base) > display_us * 0.4)
			high_++;
		else
			high_ = std::max(0, high_ - 1);
	}

	// Перед малюванням нового кадру: true — цей кадр пропустити
	bool shouldSkip(int64_t now_us, double stream_us, double display_us)
	{
		if(high_ < HIGH_FRAMES)
			return false;
		// екран повільніший за гру (50 Гц): черга повна завжди, пропуск нічого не дасть
		if(stream_us <= 0 || display_us > stream_us * 1.01)
			return false;
		const int64_t since = now_us - last_skip_us_;
		if(last_skip_us_ != 0)
		{
			if(since < cooldown_us_)
				return false;
			// знову повна невдовзі після пропуску: справа не в черзі (важка сцена), пробуємо дедалі рідше
			if(since < cooldown_us_ * 2)
				cooldown_us_ = std::min<int64_t>(cooldown_us_ * 2, COOLDOWN_MAX_US);
			else
				cooldown_us_ = COOLDOWN_MIN_US;
		}
		last_skip_us_ = now_us;
		high_ = 0;
		skipped_++;
		return true;
	}

	int skipped() const { return skipped_; }

private:
	static constexpr int64_t NONE = INT64_MAX / 4;
	static constexpr int64_t BUCKET_US = 5000000;
	static constexpr int64_t COOLDOWN_MIN_US = 2000000;
	static constexpr int64_t COOLDOWN_MAX_US = 32000000;
	static constexpr int HIGH_FRAMES = 6;

	int64_t bucket_start_us_ = 0, cur_min_us_ = NONE, prev_min_us_ = NONE;
	int64_t last_skip_us_ = 0, cooldown_us_ = COOLDOWN_MIN_US;
	int high_ = 0, skipped_ = 0;
};

#endif
