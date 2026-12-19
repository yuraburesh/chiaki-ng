// AnyPlay 188: запис гри у файл (див. anyplayrecorder.h)
#include "anyplayrecorder.h"

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/audio_fifo.h>
#include <libavutil/channel_layout.h>
#include <libavutil/opt.h>
}

#include <algorithm>
#include <cstring>

namespace anyplaylive {

namespace {
constexpr size_t kQueueMax = 64u * 1024u * 1024u;   // диск не встигає довше ~30 с — старі кадри до ключового відкидаємо
constexpr int kAudioRate = 48000;

std::string averr(int e)
{
	char buf[AV_ERROR_MAX_STRING_SIZE] = {};
	av_strerror(e, buf, sizeof(buf));
	return buf;
}
}

struct Recorder::Impl
{
	std::string path;
	StreamHeader header;
	AVFormatContext *fmt = nullptr;
	AVStream *vst = nullptr, *ast = nullptr;
	AVCodecContext *dec = nullptr, *enc = nullptr;
	AVAudioFifo *fifo = nullptr;
	AVFrame *frame = nullptr;
	AVPacket *pkt = nullptr;
	bool opened = false;
	int64_t t0 = -1;                 // час першого ключового кадру (мкс): нуль файлу
	int64_t last_vpts = -1;
	int64_t audio_next = -1;         // pts наступного кадру AAC (у 1/48000)
	std::vector<uint8_t> pending_header;   // свіжий заголовок (зміна роздільності): перед наступним ключовим кадром

	~Impl() { close(); }

	bool openAudio(std::string *err)
	{
		const AVCodec *d = avcodec_find_decoder(AV_CODEC_ID_OPUS);
		const AVCodec *e = avcodec_find_encoder(AV_CODEC_ID_AAC);
		if(!d || !e)
		{
			*err = "no opus decoder or aac encoder";
			return false;
		}
		dec = avcodec_alloc_context3(d);
		enc = avcodec_alloc_context3(e);
		if(!dec || !enc)
			return false;
		dec->sample_rate = kAudioRate;
		av_channel_layout_default(&dec->ch_layout, 2);
		dec->request_sample_fmt = AV_SAMPLE_FMT_FLTP;
		int r = avcodec_open2(dec, d, nullptr);
		if(r < 0)
		{
			*err = "opus decoder: " + averr(r);
			return false;
		}
		enc->sample_rate = kAudioRate;
		av_channel_layout_default(&enc->ch_layout, 2);
		enc->sample_fmt = AV_SAMPLE_FMT_FLTP;
		enc->bit_rate = 160000;
		enc->time_base = AVRational{ 1, kAudioRate };
		if(fmt->oformat->flags & AVFMT_GLOBALHEADER)
			enc->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
		r = avcodec_open2(enc, e, nullptr);
		if(r < 0)
		{
			*err = "aac encoder: " + averr(r);
			return false;
		}
		ast = avformat_new_stream(fmt, nullptr);
		avcodec_parameters_from_context(ast->codecpar, enc);
		ast->time_base = enc->time_base;
		fifo = av_audio_fifo_alloc(AV_SAMPLE_FMT_FLTP, 2, 4096);
		return fifo != nullptr;
	}

	// розміри кадру з SPS (парсер libavcodec): без них MP4 показує 0×0 у деяких програвачах
	void probeSize(AVCodecParameters *par, const std::vector<uint8_t> &annexB)
	{
		const AVCodec *c = avcodec_find_decoder(par->codec_id);
		AVCodecParserContext *p = av_parser_init(par->codec_id);
		AVCodecContext *ctx = c ? avcodec_alloc_context3(c) : nullptr;
		if(p && ctx)
		{
			uint8_t *out = nullptr;
			int out_size = 0;
			av_parser_parse2(p, ctx, &out, &out_size, annexB.data(), static_cast<int>(annexB.size()), AV_NOPTS_VALUE, AV_NOPTS_VALUE, 0);
			if(ctx->width > 0 && ctx->height > 0)
			{
				par->width = ctx->width;
				par->height = ctx->height;
			}
		}
		if(p)
			av_parser_close(p);
		if(ctx)
			avcodec_free_context(&ctx);
	}

	bool open(std::string *err)
	{
		int r = avformat_alloc_output_context2(&fmt, nullptr, "mp4", path.c_str());
		if(r < 0 || !fmt)
		{
			*err = "mp4: " + averr(r);
			return false;
		}
		vst = avformat_new_stream(fmt, nullptr);
		AVCodecParameters *par = vst->codecpar;
		par->codec_type = AVMEDIA_TYPE_VIDEO;
		par->codec_id = header.codec == Codec::H265 ? AV_CODEC_ID_HEVC : AV_CODEC_ID_H264;
		if(header.codec == Codec::H265)
			par->codec_tag = MKTAG('h', 'v', 'c', '1');   // так HEVC відкриває QuickTime
		par->extradata = static_cast<uint8_t *>(av_mallocz(header.annexB.size() + AV_INPUT_BUFFER_PADDING_SIZE));
		memcpy(par->extradata, header.annexB.data(), header.annexB.size());
		par->extradata_size = static_cast<int>(header.annexB.size());
		probeSize(par, header.annexB);
		if(par->width <= 0)
		{
			par->width = 1280;
			par->height = 720;
		}
		vst->time_base = AVRational{ 1, 90000 };
		if(!openAudio(err))
			return false;
		r = avio_open(&fmt->pb, path.c_str(), AVIO_FLAG_WRITE);
		if(r < 0)
		{
			*err = "file: " + averr(r);
			return false;
		}
		AVDictionary *opt = nullptr;
		av_dict_set(&opt, "movflags", "frag_keyframe+empty_moov+default_base_moof", 0);
		r = avformat_write_header(fmt, &opt);
		av_dict_free(&opt);
		if(r < 0)
		{
			*err = "header: " + averr(r);
			return false;
		}
		frame = av_frame_alloc();
		pkt = av_packet_alloc();
		opened = true;
		logf("record: %s %dx%d -> %s", codecName(header.codec), par->width, par->height, path.c_str());
		return true;
	}

	int64_t writeVideo(const std::vector<uint8_t> &au, int64_t us, bool key)
	{
		if(t0 < 0)
			t0 = us;
		int64_t pts = av_rescale_q(us - t0, AVRational{ 1, 1000000 }, vst->time_base);
		if(pts <= last_vpts)
			pts = last_vpts + 1;
		last_vpts = pts;
		AVPacket *p = av_packet_alloc();
		std::vector<uint8_t> buf;
		if(key && !pending_header.empty())
		{
			buf = pending_header;
			buf.insert(buf.end(), au.begin(), au.end());
			pending_header.clear();
		}
		const std::vector<uint8_t> &src = buf.empty() ? au : buf;
		av_new_packet(p, static_cast<int>(src.size()));
		memcpy(p->data, src.data(), src.size());
		p->pts = p->dts = pts;
		p->stream_index = vst->index;
		if(key)
			p->flags |= AV_PKT_FLAG_KEY;
		const int64_t n = p->size;
		const int r = av_interleaved_write_frame(fmt, p);
		av_packet_free(&p);
		return r < 0 ? -1 : n;
	}

	void encodeAudio(bool flush)
	{
		while(av_audio_fifo_size(fifo) >= enc->frame_size || (flush && av_audio_fifo_size(fifo) > 0))
		{
			const int n = std::min(av_audio_fifo_size(fifo), enc->frame_size);
			AVFrame *f = av_frame_alloc();
			f->nb_samples = n;
			f->format = AV_SAMPLE_FMT_FLTP;
			f->sample_rate = kAudioRate;
			av_channel_layout_default(&f->ch_layout, 2);
			if(av_frame_get_buffer(f, 0) < 0)
			{
				av_frame_free(&f);
				return;
			}
			av_audio_fifo_read(fifo, reinterpret_cast<void **>(f->data), n);
			f->pts = audio_next;
			audio_next += n;
			avcodec_send_frame(enc, f);
			av_frame_free(&f);
			drainEncoder();
		}
		if(flush)
		{
			avcodec_send_frame(enc, nullptr);
			drainEncoder();
		}
	}

	void drainEncoder()
	{
		while(avcodec_receive_packet(enc, pkt) == 0)
		{
			av_packet_rescale_ts(pkt, enc->time_base, ast->time_base);
			pkt->stream_index = ast->index;
			av_interleaved_write_frame(fmt, pkt);
		}
	}

	void writeAudio(const std::vector<uint8_t> &opus, int64_t us)
	{
		if(t0 < 0 || us < t0)
			return;   // звук до першого кадру відео не пишемо
		if(audio_next < 0)
			audio_next = av_rescale(us - t0, kAudioRate, 1000000);
		AVPacket *p = av_packet_alloc();
		if(av_new_packet(p, static_cast<int>(opus.size())) < 0)
		{
			av_packet_free(&p);
			return;
		}
		memcpy(p->data, opus.data(), opus.size());
		if(avcodec_send_packet(dec, p) == 0)
		{
			while(avcodec_receive_frame(dec, frame) == 0)
			{
				av_audio_fifo_write(fifo, reinterpret_cast<void **>(frame->extended_data), frame->nb_samples);
				av_frame_unref(frame);
			}
		}
		av_packet_free(&p);
		encodeAudio(false);
	}

	void close()
	{
		if(opened)
		{
			if(enc && fifo)
				encodeAudio(true);
			av_write_trailer(fmt);
			opened = false;
		}
		if(fmt)
		{
			if(fmt->pb)
				avio_closep(&fmt->pb);
			avformat_free_context(fmt);
			fmt = nullptr;
		}
		if(dec)
			avcodec_free_context(&dec);
		if(enc)
			avcodec_free_context(&enc);
		if(fifo)
		{
			av_audio_fifo_free(fifo);
			fifo = nullptr;
		}
		if(frame)
			av_frame_free(&frame);
		if(pkt)
			av_packet_free(&pkt);
	}
};

Recorder::Recorder() = default;

Recorder::~Recorder()
{
	stop();
}

std::string Recorder::error() const
{
	std::lock_guard<std::mutex> lock(err_mutex_);
	return error_;
}

bool Recorder::start(const std::string &path, const StreamHeader &header, std::string *err)
{
	stop();
	impl_ = new Impl();
	impl_->path = path;
	impl_->header = header;
	{
		std::lock_guard<std::mutex> lock(mutex_);
		queue_.clear();
		queued_bytes_ = 0;
		quit_ = false;
	}
	bytes.store(0);
	duration_us.store(0);
	last_push_us.store(0);
	waiting_key.store(true);
	if(header.valid())
	{
		std::string e;
		if(!impl_->open(&e))
		{
			if(err)
				*err = e;
			delete impl_;
			impl_ = nullptr;
			return false;
		}
	}
	running_.store(true);
	thread_ = std::thread([this]() { run(); });
	return true;
}

void Recorder::stop()
{
	{
		std::lock_guard<std::mutex> lock(mutex_);
		quit_ = true;
	}
	cv_.notify_all();
	if(thread_.joinable())
		thread_.join();
	running_.store(false);
	if(impl_)
	{
		impl_->close();
		delete impl_;
		impl_ = nullptr;
	}
}

void Recorder::pushVideo(const uint8_t *data, size_t size, int64_t us)
{
	if(!running_.load(std::memory_order_relaxed) || !data || !size)
		return;
	last_push_us.store(us);
	Item it;
	it.kind = 0;
	it.data.assign(data, data + size);
	it.us = us;
	{
		std::lock_guard<std::mutex> lock(mutex_);
		if(queued_bytes_ > kQueueMax)
			return;
		queued_bytes_ += size;
		queue_.push_back(std::move(it));
	}
	cv_.notify_one();
}

void Recorder::pushHeader(const StreamHeader &h)
{
	if(!running_.load(std::memory_order_relaxed) || !h.valid())
		return;
	Item it;
	it.kind = 2;
	it.data = h.annexB;
	it.samples = static_cast<uint32_t>(h.codec);
	{
		std::lock_guard<std::mutex> lock(mutex_);
		queue_.push_back(std::move(it));
	}
	cv_.notify_one();
}

void Recorder::pushAudio(const uint8_t *data, size_t size, uint32_t samples, int64_t us)
{
	if(!running_.load(std::memory_order_relaxed) || !data || !size)
		return;
	Item it;
	it.kind = 1;
	it.data.assign(data, data + size);
	it.us = us;
	it.samples = samples;
	{
		std::lock_guard<std::mutex> lock(mutex_);
		if(queued_bytes_ > kQueueMax)
			return;
		queued_bytes_ += size;
		queue_.push_back(std::move(it));
	}
	cv_.notify_one();
}

void Recorder::run()
{
	for(;;)
	{
		Item it;
		{
			std::unique_lock<std::mutex> lock(mutex_);
			cv_.wait(lock, [this]() { return quit_ || !queue_.empty(); });
			if(queue_.empty())
				return;   // quit_ і черга порожня: усе дописано
			it = std::move(queue_.front());
			queue_.pop_front();
			queued_bytes_ -= std::min(queued_bytes_, it.data.size());
		}
		if(!impl_)
			continue;
		if(it.kind == 2)
		{
			StreamHeader h;
			h.codec = static_cast<Codec>(it.samples);
			h.annexB = std::move(it.data);
			if(!impl_->opened)
			{
				impl_->header = h;
				std::string e;
				if(!impl_->open(&e))
				{
					std::lock_guard<std::mutex> lock(err_mutex_);
					error_ = e;
					logf("record: %s", e.c_str());
				}
			}
			else if(h.codec == impl_->header.codec)
				impl_->pending_header = h.annexB;   // нова роздільність: заголовок перед наступним ключовим кадром
			continue;
		}
		if(!impl_->opened)
			continue;
		if(it.kind == 0)
		{
			bool key = false;
			for(const NalView &n : splitAnnexB(it.data.data(), it.data.size(), impl_->header.codec))
				if(isKeyNal(impl_->header.codec, n.type))
					key = true;
			if(waiting_key.load())
			{
				if(!key)
					continue;
				waiting_key.store(false);
			}
			const int64_t n = impl_->writeVideo(it.data, it.us, key);
			if(n > 0)
				bytes.fetch_add(n);
			duration_us.store(it.us - impl_->t0);
		}
		else
			impl_->writeAudio(it.data, it.us);
	}
}

} // namespace anyplaylive
