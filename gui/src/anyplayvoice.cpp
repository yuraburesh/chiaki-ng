#include "anyplayvoice.h"

#include <algorithm>
#include <cmath>
#include <utility>

#if CHIAKI_GUI_ENABLE_SPEEX
#include <speex/speex_echo.h>
#include <speex/speex_preprocess.h>
#endif

namespace anyplayvoice
{

namespace
{
const float kTargetDb = -16.0f;    // гучність голосу в ефірі, як у дзвінках (до 195 було −20, глядачам тихо)
const float kMaxGainDb = 32.0f;    // тихий мікрофон ноутбука підсилюємо щонайбільше на стільки
const float kMinGainDb = -8.0f;
const float kPeak = 29000.0f;      // вище обмежувач не пускає
const float kShut = 0.003f;        // −50 дБ: гравець мовчить
const float kOver = 6.0f;          // запас приглушення залишку колонок, дБ
const float kNear = 5.0f;          // на стільки гучніше за залишок — це вже гравець
const float kPace = 0.6f;
const float kPi = 3.14159265358979f;
const int kTail = kRate / 4;       // відлуння кімнати й затримка колонок разом до 250 мс

float rmsDb(const int16_t *pcm, int n)
{
	double s = 0;
	for(int i = 0; i < n; i++)
		s += static_cast<double>(pcm[i]) * pcm[i];
	return static_cast<float>(10.0 * std::log10(s / n / (32768.0 * 32768.0) + 1e-10));
}
}

// ───────────────────────────── що грають колонки ─────────────────────────────

void FarTrack::push(const int16_t *pcm, size_t frames, int channels)
{
	if(!pcm || channels < 1)
		return;
	std::lock_guard<std::mutex> lock(mutex_);
	const int64_t cap = static_cast<int64_t>(buf_.size());
	for(size_t i = 0; i < frames; i++)
	{
		int v = pcm[i * channels];
		if(channels > 1)
			v = (v + pcm[i * channels + 1]) / 2;
		buf_[static_cast<size_t>(written_++ % cap)] = static_cast<int16_t>(v);
	}
}

void FarTrack::pop(int16_t *out, size_t frames, size_t ahead, size_t lag)
{
	std::lock_guard<std::mutex> lock(mutex_);
	const int64_t cap = static_cast<int64_t>(buf_.size());
	const int64_t played = written_ - static_cast<int64_t>(ahead);
	const int64_t err = played - static_cast<int64_t>(lag) - (read_ + static_cast<int64_t>(frames));
	// пристрій забирає звук шматками, тож похибка гойдається навколо нуля. Поправляємо, лише коли всі останні 8 замірів
	// по один бік: трохи (годинники розходяться) — на кілька семплів, багато (черга спорожніла чи її скинули) — одразу
	errs_[err_n_++ % 8] = static_cast<int>((std::max)(static_cast<int64_t>(-kRate), (std::min)(static_cast<int64_t>(kRate), err)));
	int lo = errs_[0], hi = errs_[0];
	for(int i = 1; i < 8; i++)
	{
		lo = (std::min)(lo, errs_[i]);
		hi = (std::max)(hi, errs_[i]);
	}
	int move = 0;
	if(err_n_ < 8 || lo > kFrame / 2 || hi < -kFrame / 2)
		move = err_n_ < 8 ? static_cast<int>(err) : (lo + hi) / 2;
	else if(lo > 0)
		move = lo;
	else if(hi < 0)
		move = hi;
	if(move)
	{
		read_ += move;
		for(int &e : errs_)
			e -= move;
	}
	for(size_t i = 0; i < frames; i++)
	{
		const int64_t at = read_ + static_cast<int64_t>(i);
		out[i] = at >= 0 && at < written_ && at > written_ - cap ? buf_[static_cast<size_t>(at % cap)] : static_cast<int16_t>(0);
	}
	read_ += static_cast<int64_t>(frames);
}

void FarTrack::clear()
{
	std::lock_guard<std::mutex> lock(mutex_);
	written_ = read_ = 0;
	err_n_ = 0;
}

// ───────────────────────────── залишок гри в мікрофоні ─────────────────────────────

namespace
{
// звичайне швидке перетворення Фур'є на 1024 точки, на місці
void fft(float *re, float *im, bool inverse)
{
	const int n = Residual::kN;
	for(int i = 1, j = 0; i < n; i++)
	{
		int bit = n >> 1;
		for(; j & bit; bit >>= 1)
			j ^= bit;
		j ^= bit;
		if(i < j)
		{
			std::swap(re[i], re[j]);
			std::swap(im[i], im[j]);
		}
	}
	static const std::vector<float> table = [] {
		std::vector<float> t(Residual::kN);
		for(int i = 0; i < Residual::kN / 2; i++)
		{
			t[i * 2] = std::cos(2.0f * kPi * i / Residual::kN);
			t[i * 2 + 1] = -std::sin(2.0f * kPi * i / Residual::kN);
		}
		return t;
	}();
	for(int len = 2; len <= n; len <<= 1)
	{
		const int step = n / len, half = len / 2;
		for(int i = 0; i < n; i += len)
		{
			for(int k = 0; k < half; k++)
			{
				const float wr = table[k * step * 2], wi = inverse ? -table[k * step * 2 + 1] : table[k * step * 2 + 1];
				const int a = i + k, b = a + half;
				const float xr = re[b] * wr - im[b] * wi, xi = re[b] * wi + im[b] * wr;
				re[b] = re[a] - xr;
				im[b] = im[a] - xi;
				re[a] += xr;
				im[a] += xi;
			}
		}
	}
}

float toDb(float power) { return 10.0f * std::log10(power + 1e-10f); }
float toPower(float db) { return std::pow(10.0f, db / 10.0f); }
}

Residual::Residual()
{
	for(int i = 0; i < kHop * 2; i++)
		window_[i] = std::sin(kPi * (i + 0.5f) / (kHop * 2));
	// смуги: унизу вузькі, вгорі ширші, як чує вухо
	for(int k = 0; k <= kN / 2; k++)
	{
		const float hz = static_cast<float>(k) * kRate / kN;
		const float bark = 13.0f * std::atan(0.00076f * hz) + 3.5f * std::atan((hz / 7500.0f) * (hz / 7500.0f));
		band_of_[k] = (std::min)(kBands - 1, static_cast<int>(bark));
	}
	reset();
}

void Residual::reset()
{
	std::fill(mic_, mic_ + kHop, 0.0f);
	std::fill(ola_, ola_ + kHop, 0.0f);
	std::fill(gain_, gain_ + kBands, 0.0f);
	for(Ref &r : ref_)
	{
		r = Ref();
		for(int i = 0; i <= kLags; i++)
		{
			r.env[i] = -100.0f;
			std::fill(r.hist[i], r.hist[i] + kBands, -100.0f);
		}
		std::fill(r.leak, r.leak + kBands, 0.0f);   // спершу вважаємо, що чути все: краще приглушити зайве, ніж пустити гру
		std::fill(r.tail, r.tail + kBands, -100.0f);
		for(int i = 0; i < kLags; i++)
		{
			r.mx[i] = r.my[i] = -60.0f;
			r.xx[i] = r.xy[i] = 0.0f;
			r.yy[i] = 1.0f;
		}
	}
	near_db_ = 0;
	far_db_ = -100;
}

void Residual::spectrum(const float *prev, const float *cur, float *re, float *im) const
{
	for(int i = 0; i < kHop; i++)
	{
		re[i] = prev[i] * window_[i];
		re[i + kHop] = cur[i] * window_[i + kHop];
	}
	std::fill(re + kHop * 2, re + kN, 0.0f);
	std::fill(im, im + kN, 0.0f);
	fft(re, im, false);
}

void Residual::bands(const float *re, const float *im, float *out_db) const
{
	float p[kBands] = {};
	for(int k = 1; k < kN / 2; k++)
		p[band_of_[k]] += re[k] * re[k] + im[k] * im[k];
	for(int b = 0; b < kBands; b++)
		out_db[b] = toDb(p[b] / (kN * kHop));
}

void Residual::track(Ref &r, const float *x, const float *mic_db, float mic_env, float *pred)
{
	float re[kN], im[kN], db[kBands];
	spectrum(r.in, x, re, im);
	std::copy(x, x + kHop, r.in);
	bands(re, im, db);
	// спотворення колонок розливаються по всіх смугах: кожна отримує трохи від загальної гучності
	float all = 0, voice = 0;
	for(int b = 0; b < kBands; b++)
	{
		all += toPower(db[b]);
		if(b >= 3 && b < 18)
			voice += toPower(db[b]);
	}
	r.head = (r.head + 1) % (kLags + 1);
	for(int b = 0; b < kBands; b++)
		r.hist[r.head][b] = toDb(toPower(db[b]) + all * 0.004f);
	r.env[r.head] = toDb(voice);

	// затримка від черги до мікрофона: де гучність мікрофона найточніше повторює гучність колонок
	const float a = 0.004f;
	int best = r.lag;
	float best_c = -1;
	for(int l = 0; l < kLags; l++)
	{
		const float xv = (std::max)(-70.0f, r.env[(r.head - l + kLags + 1) % (kLags + 1)]), yv = (std::max)(-80.0f, mic_env);
		r.mx[l] += (xv - r.mx[l]) * a;
		r.my[l] += (yv - r.my[l]) * a;
		const float dx = xv - r.mx[l], dy = yv - r.my[l];
		r.xx[l] += (dx * dx - r.xx[l]) * a;
		r.yy[l] += (dy * dy - r.yy[l]) * a;
		r.xy[l] += (dx * dy - r.xy[l]) * a;
		const float c = r.xy[l] / std::sqrt((r.xx[l] + 1.0f) * (r.yy[l] + 1.0f)) + (l == r.lag ? 0.03f : 0.0f);
		if(c > best_c)
		{
			best_c = c;
			best = l;
		}
	}
	if(best_c > 0.4f && r.xx[best] > 12.0f)   // колонки мовчать — порівнювати нема з чим
		r.lag = best;
	r.corr = best_c;

	for(int b = 0; b < kBands; b++)
	{
		float p = -100.0f;
		for(int l = (std::max)(0, r.lag - 1); l <= (std::min)(kLags - 1, r.lag + 1); l++)
			p = (std::max)(p, r.hist[(r.head - l + kLags + 1) % (kLags + 1)][b]);
		r.tail[b] = (std::max)(p, r.tail[b] - 1.3f);
		pred[b] = r.tail[b];
	}
}

void Residual::hop(float *mic, const float *far_voice, const float *far_game, bool talking)
{
	float re[kN], im[kN], e[kBands], pv[kBands], pg[kBands];
	spectrum(mic_, mic, re, im);
	std::copy(mic, mic + kHop, mic_);
	bands(re, im, e);
	float voice = 0;
	for(int b = 3; b < 18; b++)
		voice += toPower(e[b]);
	const float env = toDb(voice);
	track(ref_[0], far_voice, e, env, pv);
	track(ref_[1], far_game, e, env, pg);

	float res[kBands], heard = 0, expected = 0;
	for(int b = 0; b < kBands; b++)
	{
		const float rv = pv[b] + ref_[0].leak[b], rg = pg[b] + ref_[1].leak[b];
		res[b] = toDb(toPower(rv) + toPower(rg));
		if(b >= 2 && b < 18)
		{
			// голос живе в цих смугах; одну надто гучну смугу (гудок, бас) не беремо за голос
			heard += (std::max)(-3.0f, (std::min)(15.0f, e[b] - res[b]));
			expected += 1.0f;
		}
	}
	const float over = expected > 0 ? heard / expected : 0;
	near_db_ += (over - near_db_) * (over > near_db_ ? 0.6f : 0.35f);
	float far = 0;
	for(int b = 3; b < 18; b++)
		far += toPower(res[b]);
	far_db_ = toDb(far);

	// вчимось: рівень, нижче якого лежить близько третини замірів, і є залишок. Гравець говорить зі складами й паузами,
	// тож між ними видно саму гру; коли він говорить, угору йдемо вдесятеро повільніше
	for(int b = 0; b < kBands; b++)
	{
		const float gv = pv[b] + ref_[0].leak[b], gg = pg[b] + ref_[1].leak[b];
		Ref &r = gv > gg ? ref_[0] : ref_[1];
		const float p = gv > gg ? pv[b] : pg[b];
		if(p < -75.0f)
			continue;
		const float d = e[b] - p - r.leak[b];
		// мікрофон слово в слово повторює колонки (corr) — отже, це гра стала гучнішою, а не гравець заговорив
		const float sure = (std::max)(0.0f, (std::min)(1.0f, (r.corr - 0.45f) / 0.25f));
		const bool near = near_db_ > kNear;
		const float up = near ? 0.01f + 0.14f * sure : d > 6.0f ? 0.05f + 0.10f * sure : 0.18f;
		r.leak[b] += (d > 0 ? up : (near ? -0.03f - 0.10f * sure : -0.16f)) * r.pace;
		if(b == 8)
			r.pace = (std::max)(kPace, r.pace - 0.0015f);
		r.leak[b] = (std::max)(-70.0f, (std::min)(12.0f, r.leak[b]));
	}

	float g[kBands];
	for(int b = 0; b < kBands; b++)
	{
		const float over_db = talking ? 0.0f : kOver;   // під час слів бережемо голос: рештку гри він і так перекриває
		const float x = toPower(res[b] + over_db - e[b]);
		const float want = std::sqrt((std::max)(0.0001f, 1.0f - x));
		gain_[b] += (want - gain_[b]) * (want > gain_[b] ? 0.7f : 0.5f);
		g[b] = gain_[b];
	}
	for(int k = 0; k <= kN / 2; k++)
	{
		const int b = band_of_[k];
		re[k] *= g[b];
		im[k] *= g[b];
		if(k > 0 && k < kN / 2)
		{
			re[kN - k] = re[k];
			im[kN - k] = -im[k];
		}
	}
	fft(re, im, true);
	for(int i = 0; i < kHop; i++)
	{
		mic[i] = ola_[i] + re[i] / kN * window_[i];
		ola_[i] = re[i + kHop] / kN * window_[i + kHop];
	}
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
	duck_ = 0.0f;
	near_run_ = talk_hold_ = 0;
	std::fill(&delay_[0][0], &delay_[0][0] + 2 * kFrame, static_cast<int16_t>(0));
	residual_.reset();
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

void Processor::setGameClock(std::function<size_t()> ahead)
{
	std::lock_guard<std::mutex> lock(clock_mutex_);
	game_ahead_ = std::move(ahead);
	game_.clear();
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
	voices_.pop(far_voice, kFrame, 0, kFrame);
	{
		std::lock_guard<std::mutex> lock(clock_mutex_);
		game_.pop(far_game, kFrame, game_ahead_ ? game_ahead_() : 0, 0);
	}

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
#endif

	// залишок гри й голосів глядачів, якого вирізання не взяло
	int near = 0;
	for(int part = 0; part < 2; part++)
	{
		float m[Residual::kHop], fv[Residual::kHop], fg[Residual::kHop];
		int16_t *at = pcm + part * Residual::kHop;
		for(int i = 0; i < Residual::kHop; i++)
		{
			m[i] = at[i] / 32768.0f;
			fv[i] = far_voice[part * Residual::kHop + i] / 32768.0f;
			fg[i] = far_game[part * Residual::kHop + i] / 32768.0f;
		}
		residual_.hop(m, fv, fg, talk_hold_ > 0);
		for(int i = 0; i < Residual::kHop; i++)
			at[i] = static_cast<int16_t>((std::max)(-32000.0f, (std::min)(32000.0f, m[i] * 32768.0f)));
		if(residual_.nearDb() > (talk_hold_ ? kNear * 0.5f : residual_.learning() ? kNear + 4.0f : kNear))
			near++;
	}

#if CHIAKI_GUI_ENABLE_SPEEX
	if(pre_)
		speex_preprocess_run(static_cast<SpeexPreprocessState *>(pre_), pcm);   // шум кімнати; після Residual, бо інакше той вчився б на вже прибраному
#endif

	// чи говорить гравець: гучніше за тишу кімнати й за те, що лишилось від колонок, і не одним клацанням клавіші
	const float db = rmsDb(pcm, kFrame);
	if(db < floor_db_)
		floor_db_ = (std::max)(-90.0f, floor_db_ + (db - floor_db_) * 0.2f);
	else
		floor_db_ = (std::min)(-50.0f, floor_db_ + 0.02f);
	const bool speech = near > 0 && db > floor_db_ + 9.0f && db > -64.0f && db > speech_db_ - (talk_hold_ ? 18.0f : 14.0f);
	near_run_ = speech ? near_run_ + 1 : 0;
	if(near_run_ >= 2)
		talk_hold_ = 25;   // 500 мс: паузи між словами не рвемо
	else if(talk_hold_ > 0)
		talk_hold_--;
	if(near_run_ >= 2)
	{
		// голос стрибає між складами: угору швидко, вниз поволі, щоб рівень тримався за гучні склади
		const float k = db > speech_db_ ? (learned_ ? 0.08f : 0.3f) : 0.012f;
		speech_db_ += (db - speech_db_) * k;
		if(db > speech_db_ - 6.0f)
			learned_ = true;
	}
	else if(learned_ && !talk_hold_ && speech_db_ > -34.0f)
		speech_db_ -= 0.004f;   // хтось крикнув: за кілька секунд знов готові до звичайного голосу
	const float want = (std::max)(kMinGainDb, (std::min)(kMaxGainDb, kTargetDb - speech_db_));
	gain_db_ += (std::max)(-0.5f, (std::min)(0.2f, want - gain_db_));   // угору до 10 дБ/с, вниз до 25 дБ/с

	// поки гравець мовчить, в ефір іде тиша
	const float duck = talk_hold_ ? 1.0f : kShut;
	duck_ += (duck - duck_) * (duck < duck_ ? 0.35f : 0.8f);

	// віддаємо кадр, що був 40 мс тому: на початок слова ворота вже відчинені
	int16_t now[kFrame];
	std::copy(pcm, pcm + kFrame, now);
	std::copy(delay_[0], delay_[0] + kFrame, pcm);
	std::copy(delay_[1], delay_[1] + kFrame, delay_[0]);
	std::copy(now, now + kFrame, delay_[1]);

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
