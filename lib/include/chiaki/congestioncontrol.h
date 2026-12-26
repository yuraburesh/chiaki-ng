// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

#ifndef CHIAKI_CONGESTIONCONTROL_H
#define CHIAKI_CONGESTIONCONTROL_H

#include "takion.h"
#include "thread.h"
#include "packetstats.h"
#include "lossreport.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct chiaki_congestion_control_t
{
	ChiakiTakion *takion;
	ChiakiPacketStats *stats;
	ChiakiThread thread;
	ChiakiBoolPredCond stop_cond;
	double packet_loss;
	double packet_loss_max;
	ChiakiLossReport loss_report; // AnyPlay: when to report more than packet_loss_max
	uint64_t received_total; // what was reported to the console since the start
	uint64_t lost_total;
	double loss_recent[2]; // measured in the two intervals before this one
	uint64_t bursts_ignored; // intervals with a short loss burst the console was not told about
} ChiakiCongestionControl;

/**
 * What to report as lost out of total: the smallest loss of the last three intervals (600 ms).
 * AnyPlay: the console answers any reported loss by lowering the bitrate or resolution and does not raise it again until
 * the next session, so one short burst (Wi-Fi hiccup, busy CPU, a live stream starting) made the picture soft for hours.
 * Real, lasting congestion is still reported, only 0.4 s later.
 */
CHIAKI_EXPORT uint64_t chiaki_congestion_control_smooth_loss(ChiakiCongestionControl *control, uint64_t received, uint64_t lost);

/**
 * How many of the packets of one interval to report as lost: smoothed and clamped to packet_loss_max as usual, but once
 * loss_report has lifted the clamp (heavy, lasting loss on a phone) what was really measured, up to the higher clamp.
 */
CHIAKI_EXPORT uint64_t chiaki_congestion_control_reported_loss(ChiakiCongestionControl *control, uint64_t now_ms, uint64_t received, uint64_t lost);

CHIAKI_EXPORT ChiakiErrorCode chiaki_congestion_control_start(ChiakiCongestionControl *control, ChiakiTakion *takion, ChiakiPacketStats *stats, double packet_loss_max, bool packet_loss_honest);

/**
 * Stop control and join the thread
 */
CHIAKI_EXPORT ChiakiErrorCode chiaki_congestion_control_stop(ChiakiCongestionControl *control);

#ifdef __cplusplus
}
#endif

#endif // CHIAKI_CONGESTIONCONTROL_H
