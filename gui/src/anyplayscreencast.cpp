// AnyPlay 192: див. anyplayscreencast.h
#include "anyplayscreencast.h"
#include "anyplaylivemedia.h"

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/opt.h>
}

#include <algorithm>
#include <chrono>
#include <cstring>

#if defined(_WIN32)
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#elif defined(__APPLE__)
#include <pthread.h>
#include <sys/qos.h>
#endif

namespace anyplaylive {

namespace {

// 194: на третій 30 к/с замість 25: гра малюється 60 разів на секунду, і з 25 виходило лише 20 (журнал Остапа)
// сходинки якості: на першій добре читається текст меню; нижче — коли комп'ютер чи інтернет клієнта не встигає
struct Level { int w, h, fps, kbps; };
const Level kLevels[] = { { 1920, 1080, 30, 5500 }, { 1600, 900, 30, 3800 }, { 1280, 720, 30, 2800 }, { 960, 540, 20, 1200 } };
const int kLevelCount = static_cast<int>(sizeof(kLevels) / sizeof(kLevels[0]));
const int kSoftLevel = 2;        // програмний кодувальник навантажує процесор: не вище цієї сходинки
const int kGiveUpFrames = 45;    // стільки кадрів без жодного пакета — кодувальник не працює, беремо наступний

struct Option { const char *key, *value; };
struct Candidate
{
	const char *name;
	bool nv12;
	bool hardware;
	Option options[8];
};

const Candidate kCandidates[] = {
#if defined(__APPLE__)
	{ "h264_videotoolbox", true, true, { { "realtime", "1" }, { "allow_sw", "0" }, { "profile", "baseline" } } },
#else
	{ "h264_nvenc", true, true, { { "preset", "p3" }, { "tune", "ull" }, { "rc", "cbr" }, { "zerolatency", "1" }, { "delay", "0" },
		{ "forced-idr", "1" }, { "profile", "baseline" } } },
#if defined(_WIN32)
	{ "h264_amf", true, true, { { "usage", "ultralowlatency" }, { "quality", "speed" }, { "rc", "cbr" }, { "forced_idr", "1" },
		{ "profile", "constrained_baseline" } } },
	{ "h264_qsv", true, true, { { "preset", "veryfast" }, { "async_depth", "1" }, { "forced_idr", "1" }, { "profile", "baseline" } } },
	{ "h264_mf", true, true, { { "hw_encoding", "1" }, { "rate_control", "ld_vbr" }, { "scenario", "live_streaming" } } },
#endif
#endif
	{ "libx264", false, false, { { "preset", "superfast" }, { "tune", "zerolatency" }, { "profile", "baseline" }, { "forced-idr", "1" } } },
	{ "libopenh264", false, false, { { "allow_skip_frames", "1" } } },
};
const int kCandidateCount = static_cast<int>(sizeof(kCandidates) / sizeof(kCandidates[0]));

// що спрацювало минулого разу в цьому запуску програми: наступний перегляд починається без перебору
std::atomic<int> g_good_candidate{ 0 };

void appendLength(std::vector<uint8_t> &out, const NalView &v)
{
	const uint32_t n = static_cast<uint32_t>(v.size);
	const uint8_t len[4] = { uint8_t(n >> 24), uint8_t(n >> 16), uint8_t(n >> 8), uint8_t(n) };
	out.insert(out.end(), len, len + 4);
	out.insert(out.end(), v.data, v.data + v.size);
}

} // namespace

void rgbaToYuv420(const uint8_t *rgba, int w, int h, uint8_t *y, int yStride, uint8_t *u, uint8_t *v, int uvStride, int uvStep)
{
	for(int row = 0; row < h; row++)
	{
		const uint8_t *in = rgba + static_cast<size_t>(row) * w * 4;
		uint8_t *out = y + static_cast<ptrdiff_t>(row) * yStride;
		for(int x = 0; x < w; x++)
			out[x] = static_cast<uint8_t>(((47 * in[4 * x] + 157 * in[4 * x + 1] + 16 * in[4 * x + 2] + 128) >> 8) + 16);
	}
	for(int row = 0; row + 1 < h; row += 2)
	{
		const uint8_t *a = rgba + static_cast<size_t>(row) * w * 4, *b = a + static_cast<size_t>(w) * 4;
		uint8_t *uo = u + static_cast<ptrdiff_t>(row / 2) * uvStride, *vo = v + static_cast<ptrdiff_t>(row / 2) * uvStride;
		for(int x = 0; x < w / 2; x++)
		{
			const int i = 8 * x;
			const int r = a[i] + a[i + 4] + b[i] + b[i + 4], g = a[i + 1] + a[i + 5] + b[i + 1] + b[i + 5],
				bl = a[i + 2] + a[i + 6] + b[i + 2] + b[i + 6];
			uo[x * uvStep] = static_cast<uint8_t>(((-26 * r - 86 * g + 112 * bl + 512) >> 10) + 128);
			vo[x * uvStep] = static_cast<uint8_t>(((112 * r - 102 * g - 10 * bl + 512) >> 10) + 128);
		}
	}
}

struct ScreenCaster::Encoder
{
	AVCodecContext *ctx = nullptr;
	AVFrame *frame = nullptr;
	AVPacket *pkt = nullptr;
	int in = 0, out = 0;
	~Encoder()
	{
		av_packet_free(&pkt);
		av_frame_free(&frame);
		avcodec_free_context(&ctx);
	}
};

ScreenCaster::ScreenCaster() = default;

ScreenCaster::~ScreenCaster()
{
	stop();
}

void ScreenCaster::start(Out out)
{
	stop();
	out_ = std::move(out);
	quit_ = false;
	has_next_ = false;
	candidate_ = g_good_candidate.load();
	opened_level_ = -1;
	first_us_ = 0;
	frames_out.store(0);
	failed.store(false);
	want_key_.store(true);
	running_.store(true);
	thread_ = std::thread([this]() { run(); });
}

void ScreenCaster::stop()
{
	running_.store(false);
	{
		std::lock_guard<std::mutex> lock(mutex_);
		quit_ = true;
	}
	cv_.notify_all();
	if(thread_.joinable())
		thread_.join();
}

void ScreenCaster::setWeak(bool weak)
{
	if(weak && level_.load() < kSoftLevel)
		level_.store(kSoftLevel);
}

void ScreenCaster::lower(const char *why)
{
	const int l = level_.load();
	if(l + 1 >= kLevelCount)
		return;
	level_.store(l + 1);
	logf("screen: lower quality to %dx%d %d kbps (%s)", kLevels[l + 1].w, kLevels[l + 1].h, kLevels[l + 1].kbps, why);
}

std::string ScreenCaster::encoderName() const
{
	std::lock_guard<std::mutex> lock(mutex_);
	return encoder_name_;
}

bool ScreenCaster::due(int64_t us, int *maxW, int *maxH)
{
	if(!running_.load(std::memory_order_relaxed) || failed.load(std::memory_order_relaxed))
		return false;
	const Level &l = kLevels[level_.load(std::memory_order_relaxed)];
	// трохи раніше за рівний крок: гра малюється 60 разів на секунду, і без запасу частина кадрів випадала б
	if(last_due_us_ && us - last_due_us_ < 1000000 / l.fps - 5000)
		return false;
	last_due_us_ = us;
	*maxW = l.w;
	*maxH = l.h;
	return true;
}

std::vector<uint8_t> ScreenCaster::takeBuffer(size_t bytes)
{
	std::vector<uint8_t> b;
	{
		std::lock_guard<std::mutex> lock(mutex_);
		b.swap(spare_);
	}
	b.resize(bytes);
	return b;
}

void ScreenCaster::push(std::vector<uint8_t> &&rgba, int w, int h, int64_t us)
{
	{
		std::lock_guard<std::mutex> lock(mutex_);
		if(has_next_)
			spare_ = std::move(next_);
		next_ = std::move(rgba);
		next_w_ = w;
		next_h_ = h;
		next_us_ = us;
		has_next_ = true;
	}
	cv_.notify_one();
}

void ScreenCaster::run()
{
	// гра важливіша: стискання нижчим пріоритетом
#if defined(_WIN32)
	SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
#elif defined(__APPLE__)
	pthread_set_qos_class_self_np(QOS_CLASS_UTILITY, 0);
#endif
	std::vector<uint8_t> cur;
	int w = 0, h = 0;
	int64_t us = 0;
	while(true)
	{
		bool fresh = false;
		{
			std::unique_lock<std::mutex> lock(mutex_);
			// новий глядач просить ключовий кадр, а картинка стоїть: за 0,2 с стискаємо останню ще раз
			cv_.wait_for(lock, std::chrono::milliseconds(200), [this]() { return quit_ || has_next_; });
			if(quit_)
				break;
			if(has_next_)
			{
				if(!cur.empty())
					spare_ = std::move(cur);
				cur = std::move(next_);
				next_.clear();
				w = next_w_;
				h = next_h_;
				us = next_us_;
				has_next_ = false;
				fresh = true;
			}
		}
		if(cur.empty() || (!fresh && !want_key_.load()))
			continue;
		if(!fresh)
			us = nowUs();
		if(!encode(cur, w, h, us, fresh))
		{
			failed.store(true);
			logf("screen: no working H.264 encoder, snapshots only");
			break;
		}
	}
	enc_.reset();
}

bool ScreenCaster::openEncoder(int w, int h)
{
	enc_.reset();
	params_.clear();
	last_pts_ = -1;
	for(; candidate_ < kCandidateCount; candidate_++)
	{
		const Candidate &c = kCandidates[candidate_];
		const AVCodec *codec = avcodec_find_encoder_by_name(c.name);
		if(!codec)
			continue;
		if(!c.hardware && level_.load() < kSoftLevel)
			level_.store(kSoftLevel);   // наступні кадри прийдуть уже менші
		const Level &l = kLevels[level_.load()];
		auto e = std::make_unique<Encoder>();
		e->ctx = avcodec_alloc_context3(codec);
		e->frame = av_frame_alloc();
		e->pkt = av_packet_alloc();
		if(!e->ctx || !e->frame || !e->pkt)
			return false;
		AVCodecContext *x = e->ctx;
		x->width = w;
		x->height = h;
		x->pix_fmt = c.nv12 ? AV_PIX_FMT_NV12 : AV_PIX_FMT_YUV420P;
		x->time_base = AVRational{ 1, 1000 };
		x->framerate = AVRational{ l.fps, 1 };
		x->gop_size = l.fps * 3;        // 194: ключовий кадр щонайменше раз на 3 с: після втрати картинка не стоїть до 10 с, якщо прохання глядача загубилось
		x->max_b_frames = 0;
		x->bit_rate = l.kbps * 1000LL;
		x->rc_max_rate = l.kbps * 1000LL;
		x->rc_buffer_size = l.kbps * 500;   // пів секунди: ключовий кадр не забиває канал клієнта
		x->flags |= AV_CODEC_FLAG_LOW_DELAY;
		x->color_range = AVCOL_RANGE_MPEG;
		x->colorspace = AVCOL_SPC_BT709;
		x->color_primaries = AVCOL_PRI_BT709;
		x->color_trc = AVCOL_TRC_BT709;
		x->thread_count = c.hardware ? 1 : 2;
		if(!std::strcmp(c.name, "h264_mf"))
			x->profile = 66;            // baseline: у цього кодувальника немає параметра profile
		AVDictionary *opts = nullptr;
		for(const Option &o : c.options)
			if(o.key)
				av_dict_set(&opts, o.key, o.value, 0);
		int r = avcodec_open2(x, codec, &opts);
		av_dict_free(&opts);
		if(r >= 0)
		{
			e->frame->format = x->pix_fmt;
			e->frame->width = w;
			e->frame->height = h;
			e->frame->color_range = x->color_range;
			e->frame->colorspace = x->colorspace;
			e->frame->color_primaries = x->color_primaries;
			e->frame->color_trc = x->color_trc;
			r = av_frame_get_buffer(e->frame, 0);
		}
		if(r < 0)
		{
			char err[128] = {};
			av_strerror(r, err, sizeof(err));
			logf("screen: %s is not available: %s", c.name, err);
			continue;
		}
		logf("screen: %s %dx%d, %d fps, %d kbps", c.name, w, h, l.fps, l.kbps);
		{
			std::lock_guard<std::mutex> lock(mutex_);
			encoder_name_ = c.name;
		}
		opened_level_ = level_.load();
		enc_ = std::move(e);
		want_key_.store(true);
		return true;
	}
	return false;
}

bool ScreenCaster::encode(const std::vector<uint8_t> &rgba, int w, int h, int64_t us, bool fresh)
{
	w &= ~1;
	h &= ~1;
	if(w < 64 || h < 64 || rgba.size() < static_cast<size_t>(w) * h * 4)
		return true;
	// кодувальник відмовив — одразу пробуємо наступні з тим самим кадром
	for(int attempt = 0; attempt < kCandidateCount + 1; attempt++)
	{
		if(!enc_ || enc_->ctx->width != w || enc_->ctx->height != h || (fresh && opened_level_ != level_.load()))
			if(!openEncoder(w, h))
				return false;
		Encoder &e = *enc_;
		AVCodecContext *x = e.ctx;
		int r = av_frame_make_writable(e.frame);
		if(r >= 0)
		{
			AVFrame *f = e.frame;
			if(x->pix_fmt == AV_PIX_FMT_NV12)
				rgbaToYuv420(rgba.data(), w, h, f->data[0], f->linesize[0], f->data[1], f->data[1] + 1, f->linesize[1], 2);
			else
				rgbaToYuv420(rgba.data(), w, h, f->data[0], f->linesize[0], f->data[1], f->data[2], f->linesize[1], 1);
			if(!first_us_)
				first_us_ = us;
			int64_t pts = (us - first_us_) / 1000;
			if(pts <= last_pts_)
				pts = last_pts_ + 1;
			last_pts_ = pts;
			f->pts = pts;
			f->pict_type = want_key_.exchange(false) || e.in == 0 ? AV_PICTURE_TYPE_I : AV_PICTURE_TYPE_NONE;
			r = avcodec_send_frame(x, f);
			if(r >= 0)
				e.in++;
		}
		while(r >= 0)
		{
			r = avcodec_receive_packet(x, e.pkt);
			if(r < 0)
				break;
			e.out++;
			g_good_candidate.store(candidate_);
			const auto nals = splitAnnexB(e.pkt->data, static_cast<size_t>(e.pkt->size), Codec::H264);
			bool key = false, slice = false;
			std::vector<uint8_t> params;
			for(const NalView &v : nals)
			{
				key = key || isKeyNal(Codec::H264, v.type);
				slice = slice || isSliceNal(Codec::H264, v.type);
				if(isParameterSet(Codec::H264, v.type))
					appendLength(params, v);
			}
			if(!params.empty())
				params_ = std::move(params);
			else if(params_.empty() && x->extradata_size > 0)
				for(const NalView &v : splitAnnexB(x->extradata, static_cast<size_t>(x->extradata_size), Codec::H264))
					if(isParameterSet(Codec::H264, v.type))
						appendLength(params_, v);
			if(slice)
			{
				au_.clear();
				if(key)
					au_ = params_;
				for(const NalView &v : nals)
					if(isSliceNal(Codec::H264, v.type))
						appendLength(au_, v);
				const int64_t cap = e.pkt->pts != AV_NOPTS_VALUE ? first_us_ + e.pkt->pts * 1000 : us;
				frames_out.fetch_add(1, std::memory_order_relaxed);
				bytes_out.fetch_add(static_cast<int64_t>(au_.size()), std::memory_order_relaxed);
				if(out_)
					out_(au_, cap);
			}
			av_packet_unref(e.pkt);
		}
		if((r == AVERROR(EAGAIN) || r >= 0) && !(e.out == 0 && e.in >= kGiveUpFrames))
			return true;
		char err[128] = {};
		av_strerror(r, err, sizeof(err));
		logf("screen: %s stopped after %d frames: %s", kCandidates[candidate_].name, e.out, err);
		// працював і зупинився (сон, зміна відеокарти) — ще раз той самий; не працював — наступний
		if(e.out < 30)
			candidate_++;
		enc_.reset();
	}
	return false;
}

} // namespace anyplaylive
