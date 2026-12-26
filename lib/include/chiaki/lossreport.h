// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

/**
 * AnyPlay: how much of the measured packet loss the console is told about.
 *
 * Normally the reported loss is clamped to a few percent (packet_loss_max): short bursts on Wi-Fi would otherwise make
 * the PS5 lower the resolution for the rest of the session. On a mobile connection that really loses 40-50% of the
 * packets the same clamp is harmful: the console hears "5%", keeps sending more than the network can carry and adds
 * little FEC, so hardly any frame arrives complete.
 *
 * So the clamp is lifted only while the loss is both high and lasting, and comes back after a calm period.
 *
 * Pure logic without locking or I/O, so it can be unit tested.
 */

#ifndef CHIAKI_LOSSREPORT_H
#define CHIAKI_LOSSREPORT_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CHIAKI_LOSS_REPORT_ENTER 0.08       // smoothed loss above this ...
#define CHIAKI_LOSS_REPORT_ENTER_MS 2000    // ... for this long: report what is really lost
#define CHIAKI_LOSS_REPORT_LEAVE 0.02       // smoothed loss below this ...
#define CHIAKI_LOSS_REPORT_LEAVE_MS 10000   // ... for this long: back to the usual clamp
#define CHIAKI_LOSS_REPORT_MAX 0.30         // never report more than this
#define CHIAKI_LOSS_REPORT_SMOOTHING 0.2    // weight of the newest of the 200 ms intervals

typedef struct chiaki_loss_report_t
{
	bool enabled;
	bool lifted;        // the clamp is lifted
	double smoothed;
	uint64_t since_ms;  // when the condition for the next change started to hold, 0 = it does not
} ChiakiLossReport;

static inline void chiaki_loss_report_init(ChiakiLossReport *r, bool enabled)
{
	r->enabled = enabled;
	r->lifted = false;
	r->smoothed = 0.0;
	r->since_ms = 0;
}

/**
 * @param loss measured in the last interval, 0..1
 * @param usual_max the usual clamp
 * @return the clamp to use for this interval
 */
static inline double chiaki_loss_report_max(ChiakiLossReport *r, uint64_t now_ms, double loss, double usual_max)
{
	if(!r->enabled)
		return usual_max;
	if(!now_ms)
		now_ms = 1;
	r->smoothed += (loss - r->smoothed) * CHIAKI_LOSS_REPORT_SMOOTHING;
	const bool change = r->lifted ? r->smoothed < CHIAKI_LOSS_REPORT_LEAVE : r->smoothed > CHIAKI_LOSS_REPORT_ENTER;
	if(!change)
		r->since_ms = 0;
	else if(!r->since_ms)
		r->since_ms = now_ms;
	else if(now_ms - r->since_ms >= (uint64_t)(r->lifted ? CHIAKI_LOSS_REPORT_LEAVE_MS : CHIAKI_LOSS_REPORT_ENTER_MS))
	{
		r->lifted = !r->lifted;
		r->since_ms = 0;
	}
	return r->lifted && usual_max < CHIAKI_LOSS_REPORT_MAX ? CHIAKI_LOSS_REPORT_MAX : usual_max;
}

#ifdef __cplusplus
}
#endif

#endif // CHIAKI_LOSSREPORT_H
