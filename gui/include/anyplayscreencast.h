// AnyPlay 192: живе відео всього вікна гри (картинка гри разом з меню AnyPlay) для власника сервісу в CRM.
// Вікно вже вміє малювати зменшену копію себе на відеокарті (qmlmainwindow.cpp); тут її кадри стискаються в H.264
// апаратним кодувальником відеокарти (немає — програмним, легшим) і віддаються треком «screen» у ту саму кімнату.
// Працює лише поки власник дивиться саме «Гра й меню». Уся робота — у власному потоці з низьким пріоритетом.
#pragma once

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace anyplaylive {

class ScreenCaster
{
public:
	// au — кадр H.264 з 4-байтовими довжинами NAL, перед ключовим уже є SPS/PPS
	using Out = std::function<void(const std::vector<uint8_t> &au, int64_t captureUs)>;

	ScreenCaster();
	~ScreenCaster();
	void start(Out out);
	void stop();
	void requestKey() { want_key_.store(true); cv_.notify_one(); }
	void setWeak(bool weak);     // комп'ютер не встигає малювати гру: одразу менший розмір і рідші кадри
	void lower(const char *why); // інтернет клієнта не встигає: на сходинку менша якість (назад не піднімаємо)

	// потік малювання: чи час знімати наступний кадр і якого розміру (не більше)
	bool due(int64_t us, int *maxW, int *maxH);
	// буфер під RGBA (w*h*4); після заповнення — push. Старий ще не стиснутий кадр замінюється новим
	std::vector<uint8_t> takeBuffer(size_t bytes);
	void push(std::vector<uint8_t> &&rgba, int w, int h, int64_t us);

	// показники
	std::atomic<int> frames_out{0};
	std::atomic<int64_t> bytes_out{0};
	std::atomic<bool> failed{false};     // жоден кодувальник не працює: лишаються знімки
	std::string encoderName() const;

private:
	struct Encoder;
	void run();
	bool encode(const std::vector<uint8_t> &rgba, int w, int h, int64_t us, bool fresh);
	bool openEncoder(int w, int h);

	Out out_;
	mutable std::mutex mutex_;
	std::condition_variable cv_;
	std::vector<uint8_t> next_, spare_;
	int next_w_ = 0, next_h_ = 0;
	int64_t next_us_ = 0;
	bool has_next_ = false, quit_ = false;
	std::string encoder_name_;
	std::thread thread_;
	std::atomic<bool> running_{false};
	std::atomic<bool> want_key_{true};
	std::atomic<int> level_{0};
	int64_t last_due_us_ = 0;            // лише потік малювання
	// лише власний потік
	std::unique_ptr<Encoder> enc_;
	int candidate_ = 0;                  // який кодувальник зі списку пробуємо
	int opened_level_ = -1;
	int64_t first_us_ = 0, last_pts_ = -1;
	std::vector<uint8_t> params_, au_;   // SPS/PPS з довжинами; кадр на відправлення
};

// RGBA → YUV 4:2:0, BT.709, обмежений діапазон; uv — або NV12 (vStep: V поруч з U), або окремі площини U і V
void rgbaToYuv420(const uint8_t *rgba, int w, int h, uint8_t *y, int yStride, uint8_t *u, uint8_t *v, int uvStride, int uvStep);

} // namespace anyplaylive
