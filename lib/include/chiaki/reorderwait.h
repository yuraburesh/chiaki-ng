// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

/**
 * AnyPlay: how long to wait for a missing video packet before going on without it.
 *
 * 16 ms (about a frame) is right for Wi-Fi. Mobile networks deliver whole runs of packets 20-50 ms after newer ones
 * (log from a train: 18 packets in a row thrown away as late), and dropping them breaks frames that have arrived in
 * full. So when packets do come late, the wait grows to just cover them, and shrinks back when they stop.
 * On a connection without late packets nothing changes and no delay is added.
 *
 * Pure logic without locking or I/O, so it can be unit tested.
 */

#ifndef CHIAKI_REORDERWAIT_H
#define CHIAKI_REORDERWAIT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CHIAKI_REORDER_WAIT_MIN_US 16000
#define CHIAKI_REORDER_WAIT_MAX_US 50000
#define CHIAKI_REORDER_WAIT_MARGIN_US 4000
#define CHIAKI_REORDER_WAIT_LATE_MAX_US 100000 // later than this after the skip: waiting could not have helped
#define CHIAKI_REORDER_WAIT_CALM_US 5000000    // no late packets for this long: shrink a step

typedef struct chiaki_reorder_wait_t
{
	int64_t wait_us;
	int64_t skipped_at_us; // when missing packets were last given up on, 0 = never
	int64_t skipped_wait_us; // how long they had been waited for
	int64_t calm_since_us;
} ChiakiReorderWait;

static inline void chiaki_reorder_wait_init(ChiakiReorderWait *w)
{
	w->wait_us = CHIAKI_REORDER_WAIT_MIN_US;
	w->skipped_at_us = 0;
	w->skipped_wait_us = 0;
	w->calm_since_us = 0;
}

/** Missing packets were given up on after waiting for them */
static inline void chiaki_reorder_wait_skipped(ChiakiReorderWait *w, int64_t now_us)
{
	w->skipped_at_us = now_us;
	w->skipped_wait_us = w->wait_us;
}

/** A packet arrived after it had been given up on */
static inline void chiaki_reorder_wait_late(ChiakiReorderWait *w, int64_t now_us)
{
	if(!w->skipped_at_us)
		return;
	const int64_t late = now_us - w->skipped_at_us;
	if(late < 0 || late > CHIAKI_REORDER_WAIT_LATE_MAX_US)
		return;
	w->calm_since_us = now_us;
	// counted from the wait at the time of the skip, so a run of late packets does not add up
	int64_t want = w->skipped_wait_us + late + CHIAKI_REORDER_WAIT_MARGIN_US;
	if(want > CHIAKI_REORDER_WAIT_MAX_US)
		want = CHIAKI_REORDER_WAIT_MAX_US;
	if(want > w->wait_us)
		w->wait_us = want;
}

/** @return the wait to use now, in microseconds */
static inline int64_t chiaki_reorder_wait_get(ChiakiReorderWait *w, int64_t now_us)
{
	if(w->wait_us > CHIAKI_REORDER_WAIT_MIN_US && now_us - w->calm_since_us >= CHIAKI_REORDER_WAIT_CALM_US)
	{
		w->calm_since_us = now_us;
		w->wait_us = CHIAKI_REORDER_WAIT_MIN_US + (w->wait_us - CHIAKI_REORDER_WAIT_MIN_US) / 2;
		if(w->wait_us < CHIAKI_REORDER_WAIT_MIN_US + 1000)
			w->wait_us = CHIAKI_REORDER_WAIT_MIN_US;
	}
	return w->wait_us;
}

#ifdef __cplusplus
}
#endif

#endif // CHIAKI_REORDERWAIT_H
