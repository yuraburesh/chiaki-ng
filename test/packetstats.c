// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

// AnyPlay: what is reported to the console as packet loss. A false report makes the PS5 lower the picture quality,
// and it stays low until the next session, so a clean connection has to be reported as clean for hours.

#include <munit.h>

#include <chiaki/packetstats.h>
#include <chiaki/frameprocessor.h>
#include <chiaki/qualitywatch.h>
#include <chiaki/congestioncontrol.h>

#include <string.h>

#include "test_log.h"

#define AUDIO_PER_INTERVAL 20 // 10 ms per audio packet, 200 ms between reports

static MunitResult test_clean_for_hours(const MunitParameter params[], void *user)
{
	ChiakiPacketStats stats;
	munit_assert_int(chiaki_packet_stats_init(&stats), ==, CHIAKI_ERR_SUCCESS);
	uint32_t seq = 1;
	uint64_t received, lost;
	for(int interval = 0; interval < 24 * 3600 * 5; interval++) // a day: the sequence number wraps 131 times
	{
		for(int i = 0; i < AUDIO_PER_INTERVAL; i++)
			chiaki_packet_stats_push_seq(&stats, (ChiakiSeqNum16)seq++);
		chiaki_packet_stats_push_generation(&stats, 240, 0);
		chiaki_packet_stats_get(&stats, true, &received, &lost);
		munit_assert_uint64(received, ==, 260);
		munit_assert_uint64(lost, ==, 0);
	}
	chiaki_packet_stats_fini(&stats);
	return MUNIT_OK;
}

static MunitResult test_real_loss(const MunitParameter params[], void *user)
{
	ChiakiPacketStats stats;
	munit_assert_int(chiaki_packet_stats_init(&stats), ==, CHIAKI_ERR_SUCCESS);
	uint64_t received, lost;
	// 65530..65535, 0..13 without 65533 and 5: real losses are still reported, across the wrap too
	for(uint32_t seq = 65530; seq < 65550; seq++)
		if(seq != 65533 && seq != 65541)
			chiaki_packet_stats_push_seq(&stats, (ChiakiSeqNum16)seq);
	chiaki_packet_stats_push_generation(&stats, 97, 3);
	chiaki_packet_stats_get(&stats, true, &received, &lost);
	munit_assert_uint64(received, ==, 18 + 97);
	munit_assert_uint64(lost, ==, 2 + 3);
	chiaki_packet_stats_fini(&stats);
	return MUNIT_OK;
}

// a short burst must not reach the console, lasting congestion must
static MunitResult test_burst_not_reported(const MunitParameter params[], void *user)
{
	ChiakiCongestionControl control;
	memset(&control, 0, sizeof(control));
	munit_assert_uint64(chiaki_congestion_control_smooth_loss(&control, 260, 0), ==, 0);
	munit_assert_uint64(chiaki_congestion_control_smooth_loss(&control, 160, 100), ==, 0);
	munit_assert_uint64(chiaki_congestion_control_smooth_loss(&control, 200, 60), ==, 0);
	munit_assert_uint64(control.bursts_ignored, ==, 2);
	munit_assert_uint64(chiaki_congestion_control_smooth_loss(&control, 0, 0), ==, 0);
	munit_assert_uint64(chiaki_congestion_control_smooth_loss(&control, 234, 26), ==, 26);
	munit_assert_uint64(chiaki_congestion_control_smooth_loss(&control, 130, 130), ==, 26);
	munit_assert_uint64(chiaki_congestion_control_smooth_loss(&control, 260, 0), ==, 0);
	munit_assert_uint64(control.bursts_ignored, ==, 2);
	return MUNIT_OK;
}

// computers: lasting loss stays under the usual clamp; phones: heavy, lasting loss is reported as it is, even when it comes
// in bursts, and short bursts are still kept from the console
static MunitResult test_reported_loss(const MunitParameter params[], void *user)
{
	ChiakiCongestionControl pc;
	memset(&pc, 0, sizeof(pc));
	pc.packet_loss_max = 0.05;
	chiaki_loss_report_init(&pc.loss_report, false);
	ChiakiCongestionControl phone = pc;
	chiaki_loss_report_init(&phone.loss_report, true);

	uint64_t now = 1000;
	munit_assert_uint64(chiaki_congestion_control_reported_loss(&pc, now, 100, 100), ==, 0);
	munit_assert_uint64(chiaki_congestion_control_reported_loss(&phone, now, 100, 100), ==, 0);
	for(int i = 0; i < 30; i++)
	{
		now += 200;
		const uint64_t lost = i % 3 ? 100 : 20; // 10% to 50%, in bursts
		munit_assert_uint64(chiaki_congestion_control_reported_loss(&pc, now, 200 - lost, lost), <=, 10);
		const uint64_t told = chiaki_congestion_control_reported_loss(&phone, now, 200 - lost, lost);
		if(i > 15)
			munit_assert_uint64(told, ==, lost > 60 ? 60 : lost);
	}
	munit_assert_false(pc.loss_report.lifted);
	munit_assert_true(phone.loss_report.lifted);
	for(int i = 0; i < 100; i++)
		munit_assert_uint64(chiaki_congestion_control_reported_loss(&phone, now += 200, 200, 0), ==, 0);
	munit_assert_false(phone.loss_report.lifted);
	munit_assert_uint64(chiaki_congestion_control_reported_loss(&phone, now += 200, 100, 100), ==, 0);
	munit_assert_uint64(chiaki_congestion_control_reported_loss(&phone, now += 200, 0, 0), ==, 0);
	return MUNIT_OK;
}

static MunitResult test_late_packet(const MunitParameter params[], void *user)
{
	ChiakiPacketStats stats;
	munit_assert_int(chiaki_packet_stats_init(&stats), ==, CHIAKI_ERR_SUCCESS);
	uint64_t received, lost;
	for(ChiakiSeqNum16 seq = 100; seq < 120; seq++)
		if(seq != 118)
			chiaki_packet_stats_push_seq(&stats, seq);
	chiaki_packet_stats_get(&stats, true, &received, &lost);
	munit_assert_uint64(lost, ==, 1);
	// 118 comes right after the report: the next interval has one more than expected, not 20 lost
	chiaki_packet_stats_push_seq(&stats, 118);
	for(ChiakiSeqNum16 seq = 120; seq < 140; seq++)
		chiaki_packet_stats_push_seq(&stats, seq);
	chiaki_packet_stats_get(&stats, true, &received, &lost);
	munit_assert_uint64(received, ==, 21);
	munit_assert_uint64(lost, ==, 0);
	// silence is not a loss
	chiaki_packet_stats_get(&stats, true, &received, &lost);
	munit_assert_uint64(received, ==, 0);
	munit_assert_uint64(lost, ==, 0);
	chiaki_packet_stats_fini(&stats);
	return MUNIT_OK;
}

static void put_frame(ChiakiFrameProcessor *fp, unsigned int source, unsigned int fec, unsigned int skip)
{
	uint8_t data[0x20] = { 0 };
	ChiakiTakionAVPacket packet = { 0 };
	packet.is_video = true;
	packet.units_in_frame_total = source + fec;
	packet.units_in_frame_fec = fec;
	packet.data = data;
	packet.data_size = sizeof(data);
	munit_assert_int(chiaki_frame_processor_alloc_frame(fp, &packet), ==, CHIAKI_ERR_SUCCESS);
	for(unsigned int i = 0; i < source + fec - skip; i++)
	{
		packet.unit_index = i;
		munit_assert_int(chiaki_frame_processor_put_unit(fp, &packet), ==, CHIAKI_ERR_SUCCESS);
	}
}

static MunitResult test_frame_without_fec(const MunitParameter params[], void *user)
{
	ChiakiPacketStats stats;
	munit_assert_int(chiaki_packet_stats_init(&stats), ==, CHIAKI_ERR_SUCCESS);
	ChiakiFrameProcessor fp;
	chiaki_frame_processor_init(&fp, get_test_log());
	uint64_t received, lost;
	const struct { unsigned int source, fec, skip; } frames[] = { { 4, 0, 0 }, { 4, 1, 0 }, { 4, 2, 1 }, { 4, 0, 1 } };
	for(size_t i = 0; i < sizeof(frames) / sizeof(frames[0]); i++)
	{
		put_frame(&fp, frames[i].source, frames[i].fec, frames[i].skip);
		chiaki_frame_processor_report_packet_stats(&fp, &stats);
		chiaki_packet_stats_get(&stats, true, &received, &lost);
		munit_assert_uint64(received, ==, frames[i].source + frames[i].fec - frames[i].skip);
		munit_assert_uint64(lost, ==, frames[i].skip);
	}
	chiaki_frame_processor_fini(&fp);
	chiaki_packet_stats_fini(&stats);
	return MUNIT_OK;
}

static ChiakiQualityDrop watch(ChiakiQualityWatch *w, uint64_t *now, unsigned int seconds, unsigned int width, double bitrate)
{
	ChiakiQualityDrop drop = CHIAKI_QUALITY_DROP_NONE;
	bool minute_done;
	for(unsigned int i = 0; i < seconds; i++)
	{
		*now += 1000;
		drop = chiaki_quality_watch_update(w, *now, width, bitrate, &minute_done);
	}
	return drop;
}

static MunitResult test_quality_watch(const MunitParameter params[], void *user)
{
	ChiakiQualityWatch w;
	uint64_t now = 5000;
	chiaki_quality_watch_init(&w);
	munit_assert_int(watch(&w, &now, 3600, 1920, 14), ==, CHIAKI_QUALITY_DROP_NONE);
	// a short dip and a short pause are not a drop
	munit_assert_int(watch(&w, &now, 10, 1280, 6), ==, CHIAKI_QUALITY_DROP_NONE);
	munit_assert_int(watch(&w, &now, 120, 1920, 1), ==, CHIAKI_QUALITY_DROP_NONE);
	munit_assert_int(watch(&w, &now, 600, 1920, 12), ==, CHIAKI_QUALITY_DROP_NONE);
	// smaller resolution that stays
	munit_assert_int(watch(&w, &now, 30, 960, 4), ==, CHIAKI_QUALITY_DROP_RESOLUTION);
	munit_assert_int(watch(&w, &now, 5, 1920, 12), ==, CHIAKI_QUALITY_DROP_NONE);
	// same resolution, but the bitrate stays low
	munit_assert_int(watch(&w, &now, 600, 1920, 5), ==, CHIAKI_QUALITY_DROP_BITRATE);
	munit_assert_int(watch(&w, &now, 120, 1920, 13), ==, CHIAKI_QUALITY_DROP_NONE);
	return MUNIT_OK;
}

MunitTest tests_packetstats[] = {
	{ "/clean_for_hours", test_clean_for_hours, NULL, NULL, MUNIT_TEST_OPTION_NONE, NULL },
	{ "/real_loss", test_real_loss, NULL, NULL, MUNIT_TEST_OPTION_NONE, NULL },
	{ "/late_packet", test_late_packet, NULL, NULL, MUNIT_TEST_OPTION_NONE, NULL },
	{ "/burst_not_reported", test_burst_not_reported, NULL, NULL, MUNIT_TEST_OPTION_NONE, NULL },
	{ "/reported_loss", test_reported_loss, NULL, NULL, MUNIT_TEST_OPTION_NONE, NULL },
	{ "/frame_without_fec", test_frame_without_fec, NULL, NULL, MUNIT_TEST_OPTION_NONE, NULL },
	{ "/quality_watch", test_quality_watch, NULL, NULL, MUNIT_TEST_OPTION_NONE, NULL },
	{ NULL, NULL, NULL, NULL, MUNIT_TEST_OPTION_NONE, NULL }
};
