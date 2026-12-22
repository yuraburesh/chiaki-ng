#include "anyplayvoice.h"

#include <algorithm>
#include <cmath>

#if CHIAKI_GUI_ENABLE_SPEEX
#include <speex/speex_echo.h>
#include <speex/speex_preprocess.h>
#endif

namespace anyplayvoice
{

namespace
{
const float kTargetDb = -20.0f;    // звичний рівень голосу в ефірі
const float kMaxGainDb = 26.0f;    // тихий мікрофон ноутбука підсилюємо щонайбільше на стільки
const float kMinGainDb = -8.0f;
const float kPeak = 29000.0f;      // вище обмежувач не пускає
const float kDuck = 0.03f;         // −30 дБ: глядач говорить, гравець мовчить
const float kIdle = 0.25f;         // −12 дБ: ніхто не говорить
// навчання «скільки відлуння лишається»: без вирізання (старі Mac без бібліотеки) запас більший
#if CHIAKI_GUI_ENABLE_SPEEX
const float kMargin = 7.0f, kRise = 0.08f, kFall = 0.16f;
#else
const float kMargin = 9.0f, kRise = 0.30f, kFall = 0.06f;
#endif
const int kTail = kRate / 4;       // відлуння кімнати й затримка колонок разом до 250 мс
const size_t kLag = kFrame;        // запас черги на старті (20 мс)
const size_t kLagMax = kFrame * 6; // більше — черга відстала, вирівнюємо

float rmsDb(const int16_t *pcm, int n)
{
	double s = 0;
	for(int i = 0; i < n; i++)
		s += static_cast<double>(pcm[i]) * pcm[i];
	return static_cast<float>(10.0 * std::log10(s / n / (32768.0 * 32768.0) + 1e-10));
}
}

// ───────────────────────────── черга колонок ─────────────────────────────

void FarRing::push(const int16_t *pcm, size_t frames, int channels)
{
	if(!pcm || channels < 1)
		return;
	std::lock_guard<std::mutex> lock(mutex_);
	const size_t cap = buf_.size();
	for(size_t i = 0; i < frames; i++)
	{
		int v = pcm[i * channels];
		if(channels > 1)
			v = (v + pcm[i * channels + 1]) / 2;
		buf_[(read_ + fill_) % cap] = static_cast<int16_t>(v);
		if(fill_ < cap)
			fill_++;
		else
			read_ = (read_ + 1) % cap;
	}
	// мікрофон не встигає забирати (або щойно ввімкнувся): лишаємо найновіше
	if(fill_ > kLagMax)
	{
		const size_t drop = fill_ - (kLag + kFrame);
		read_ = (read_ + drop) % cap;
		fill_ -= drop;
	}
}

void FarRing::pop(int16_t *out, size_t frames)
{
	std::lock_guard<std::mutex> lock(mutex_);
	if(!primed_ && fill_ >= frames + kLag)
		primed_ = true;
	if(!primed_ || fill_ < frames)
	{
		// колонки мовчать: далі чекаємо новий запас, як це робить і сама звукова карта
		std::fill(out, out + frames, static_cast<int16_t>(0));
		primed_ = false;
		return;
	}
	const size_t cap = buf_.size();
	for(size_t i = 0; i < frames; i++)
		out[i] = buf_[(read_ + i) % cap];
	read_ = (read_ + frames) % cap;
	fill_ -= frames;
}

void FarRing::clear()
{
	std::lock_guard<std::mutex> lock(mutex_);
	read_ = fill_ = 0;
	primed_ = false;
}

// ───────────────────────────── обробка ─────────────────────────────

bool Processor::hasEchoCancel()
{
#if CHIAKI_GUI_ENABLE_SPEEX
	return true;
#else
	return false;
#endif
}

void Processor::open()
{
	close();
	voices_.clear();
	game_.clear();
	pending_.clear();
	last_gain_ = 0.0f;
	duck_ = 1.0f;
	far_hold_ = near_hold_ = talk_hold_ = 0;
	far_env_db_ = -100.0f;
	residual_db_ = 0.0f;
	game_env_db_ = -100.0f;
	game_residual_db_ = 0.0f;
#if CHIAKI_GUI_ENABLE_SPEEX
	int rate = kRate;
	// дві «колонки»: голоси глядачів і гра. Вони йдуть різними шляхами з різною затримкою, тому й вирізаємо їх окремо
	SpeexEchoState *echo = speex_echo_state_init_mc(kFrame, kTail, 1, 2);
	SpeexPreprocessState *pre = speex_preprocess_state_init(kFrame, kRate);
	if(echo)
		speex_echo_ctl(echo, SPEEX_ECHO_SET_SAMPLING_RATE, &rate);
	if(pre)
	{
		int on = 1, off = 0, noise = -18, quiet = -50, active = -24;
		speex_preprocess_ctl(pre, SPEEX_PREPROCESS_SET_DENOISE, &on);
		speex_preprocess_ctl(pre, SPEEX_PREPROCESS_SET_NOISE_SUPPRESS, &noise);
		speex_preprocess_ctl(pre, SPEEX_PREPROCESS_SET_AGC, &off);
		speex_preprocess_ctl(pre, SPEEX_PREPROCESS_SET_DEREVERB, &off);
		if(echo)
		{
			speex_preprocess_ctl(pre, SPEEX_PREPROCESS_SET_ECHO_STATE, echo);
			speex_preprocess_ctl(pre, SPEEX_PREPROCESS_SET_ECHO_SUPPRESS, &quiet);
			speex_preprocess_ctl(pre, SPEEX_PREPROCESS_SET_ECHO_SUPPRESS_ACTIVE, &active);
		}
	}
	echo_ = echo;
	pre_ = pre;
#endif
	open_.store(true);
}

void Processor::close()
{
	open_.store(false);
#if CHIAKI_GUI_ENABLE_SPEEX
	if(pre_)
		speex_preprocess_state_destroy(static_cast<SpeexPreprocessState *>(pre_));
	if(echo_)
		speex_echo_state_destroy(static_cast<SpeexEchoState *>(echo_));
#endif
	pre_ = echo_ = nullptr;
}

void Processor::process(const int16_t *pcm, size_t frames, const std::function<void(const int16_t *, size_t)> &out)
{
	pending_.insert(pending_.end(), pcm, pcm + frames);
	size_t pos = 0;
	while(pending_.size() - pos >= static_cast<size_t>(kFrame))
	{
		frame(pending_.data() + pos);
		if(out)
			out(pending_.data() + pos, kFrame);
		pos += kFrame;
	}
	if(pos)
		pending_.erase(pending_.begin(), pending_.begin() + static_cast<long>(pos));
}

void Processor::frame(int16_t *pcm)
{
	int16_t far_voice[kFrame], far_game[kFrame];
	voices_.pop(far_voice, kFrame);
	game_.pop(far_game, kFrame);
	// глядач говорить зараз (і ще 300 мс, доки його голос долетить від колонок)
	const float far_db = rmsDb(far_voice, kFrame);
	far_env_db_ = (std::max)(far_db, far_env_db_ - 0.7f);
	if(far_db > -50.0f)
		far_hold_ = 15;
	else if(far_hold_ > 0)
		far_hold_--;
	const bool far = far_hold_ > 0;

#if CHIAKI_GUI_ENABLE_SPEEX
	if(echo_)
	{
		int16_t both[kFrame * 2], clean[kFrame];
		for(int i = 0; i < kFrame; i++)
		{
			both[i * 2] = far_voice[i];
			both[i * 2 + 1] = far_game[i];
		}
		speex_echo_cancellation(static_cast<SpeexEchoState *>(echo_), pcm, both, clean);
		std::copy(clean, clean + kFrame, pcm);
	}
	if(pre_)
		speex_preprocess_run(static_cast<SpeexPreprocessState *>(pre_), pcm);
#endif

	// рівень тиші й голосу: вчимось лише тоді, коли глядачі мовчать, інакше виміряли б їх
	const float db = rmsDb(pcm, kFrame);
	if(db < floor_db_)
		floor_db_ = (std::max)(-90.0f, floor_db_ + (db - floor_db_) * 0.2f);
	else
		floor_db_ = (std::min)(-45.0f, floor_db_ + 0.02f);
	bool speech = db > floor_db_ + 10.0f && db > -62.0f;
	// гра з колонок: те саме навчання, що й для голосів нижче. Гучніше за її залишок — гравець, решта — гра
	const float game_db = rmsDb(far_game, kFrame);
	game_env_db_ = (std::max)(game_db, game_env_db_ - 0.7f);
	if(game_env_db_ > -58.0f && !far)
	{
		const float r = db - game_env_db_;
		const bool above = r > game_residual_db_ + kMargin;
		game_residual_db_ += r > game_residual_db_ ? (above ? kRise * 0.25f : kRise) : -kFall;
		game_residual_db_ = (std::max)(-60.0f, (std::min)(6.0f, game_residual_db_));
		speech = speech && above;
	}
	if(speech && !far)
	{
		// голос стрибає між складами: угору швидко, вниз поволі, щоб рівень тримався за гучні склади
		const float k = db > speech_db_ ? (learned_ ? 0.08f : 0.3f) : 0.012f;
		speech_db_ += (db - speech_db_) * k;
		if(db > speech_db_ - 6.0f)
			learned_ = true;
	}
	const float want = (std::max)(kMinGainDb, (std::min)(kMaxGainDb, kTargetDb - speech_db_));
	gain_db_ += (std::max)(-0.5f, (std::min)(0.15f, want - gain_db_));   // угору до 7 дБ/с, вниз до 25 дБ/с

	// Глядач говорить. Скільки його голосу лишається в мікрофоні після вирізання, вчимось на ходу (residual_db_): перші
	// секунди багато, далі майже нічого. Усе, що не гучніше за цей залишок, — відлуння, його глушимо; гравця, який
	// заговорив разом із глядачем, пропускаємо.
	float duck = 1.0f;
	if(far)
	{
		const float r = db - far_env_db_;
		const bool near = r > residual_db_ + kMargin && db > speech_db_ - 12.0f;
		near_hold_ = near ? 12 : (std::max)(0, near_hold_ - 1);
		residual_db_ += r > residual_db_ ? (near ? kRise * 0.25f : kRise) : -kFall;
		residual_db_ = (std::max)(-60.0f, (std::min)(6.0f, residual_db_));
		if(!near_hold_)
			duck = kDuck;
	}
	else
	{
		near_hold_ = 0;
		// гравець мовчить: гру з колонок і шум кімнати робимо тихішими
		talk_hold_ = speech && db > speech_db_ - 13.0f ? 20 : (std::max)(0, talk_hold_ - 1);
		if(!talk_hold_)
			duck = kIdle;
	}
	duck_ += (duck - duck_) * (duck < duck_ ? 0.45f : 0.7f);

	float gain = std::pow(10.0f, gain_db_ / 20.0f) * duck_ * user_gain_.load();
	int peak = 1;
	for(int i = 0; i < kFrame; i++)
		peak = (std::max)(peak, std::abs(static_cast<int>(pcm[i])));
	gain = (std::min)(gain, kPeak / peak);
	// гучність міняємо плавно в межах кадру; вниз — за перші 2 мс, щоб крик не хрипів
	const float from = last_gain_, to = gain;
	const int ramp = to < from ? kFrame / 10 : kFrame;
	for(int i = 0; i < kFrame; i++)
	{
		const float g = i < ramp ? from + (to - from) * i / ramp : to;
		pcm[i] = static_cast<int16_t>((std::max)(-32000.0f, (std::min)(32000.0f, pcm[i] * g)));
	}
	last_gain_ = to;
	shown_gain_db_.store(gain_db_, std::memory_order_relaxed);
	shown_speech_db_.store(speech_db_, std::memory_order_relaxed);
}

Processor &processor()
{
	static Processor *p = new Processor;   // навмисно не знищуємо: звукові потоки можуть пережити вихід
	return *p;
}

}
