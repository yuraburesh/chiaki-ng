// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

/**
 * AnyPlay: has the console lowered the picture quality during the session and left it there?
 *
 * The PS5 adapts the stream to the packet loss we report ("adaptiveStreamMode": "resize"): it lowers the bitrate
 * and switches to a smaller resolution. Nothing in the protocol raises it back on request, only a new session does.
 * The menu uses this to know when picking a quality has to reconnect to have any effect.
 *
 * Compared with the best this session has had, so no assumption about the network or the game is needed:
 *  - resolution: smaller than the largest one used, for CHIAKI_QUALITY_DROP_SIZE_MS
 *  - bitrate: every one of the last CHIAKI_QUALITY_WINDOW minutes below half of the best minute. A long pause on a
 *    still screen looks the same, so this one is only a hint and is never shown as a fact.
 *
 * Pure logic without locking or I/O, so it can be unit tested.
 */

#ifndef CHIAKI_QUALITYWATCH_H
#define CHIAKI_QUALITYWATCH_H

#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CHIAKI_QUALITY_DROP_SIZE_MS 20000
#define CHIAKI_QUALITY_MINUTE_MS 60000
#define CHIAKI_QUALITY_WINDOW 5

typedef enum
{
	CHIAKI_QUALITY_DROP_NONE = 0,
	CHIAKI_QUALITY_DROP_BITRATE = 1,
	CHIAKI_QUALITY_DROP_RESOLUTION = 2
} ChiakiQualityDrop;

typedef struct chiaki_quality_watch_t
{
	unsigned int width_best;
	uint64_t small_since_ms;   // 0 = the resolution is the best one
	uint64_t minute_start_ms;  // 0 = not started
	double minute_sum;
	unsigned int minute_n;
	double minutes[CHIAKI_QUALITY_WINDOW]; // averages of the last full minutes, a ring
	unsigned int minutes_n;    // full minutes so far
	double minute_best;
} ChiakiQualityWatch;

static inline void chiaki_quality_watch_init(ChiakiQualityWatch *w)
{
	memset(w, 0, sizeof(*w));
}

/**
 * @param width current width of the video, 0 if unknown
 * @param bitrate measured since the last call, in any unit
 * @param minute_done set to true when a minute has just been completed (time for a line in the log)
 */
static inline ChiakiQualityDrop chiaki_quality_watch_update(ChiakiQualityWatch *w, uint64_t now_ms, unsigned int width, double bitrate, bool *minute_done)
{
	*minute_done = false;
	if(!now_ms)
		now_ms = 1;

	if(width >= w->width_best)
	{
		w->width_best = width;
		w->small_since_ms = 0;
	}
	else if(width && !w->small_since_ms)
		w->small_since_ms = now_ms;

	if(!w->minute_start_ms)
		w->minute_start_ms = now_ms;
	w->minute_sum += bitrate;
	w->minute_n++;
	if(now_ms - w->minute_start_ms >= CHIAKI_QUALITY_MINUTE_MS)
	{
		const double avg = w->minute_sum / w->minute_n;
		w->minutes[w->minutes_n % CHIAKI_QUALITY_WINDOW] = avg;
		w->minutes_n++;
		if(avg > w->minute_best)
			w->minute_best = avg;
		w->minute_start_ms = now_ms;
		w->minute_sum = 0;
		w->minute_n = 0;
		*minute_done = true;
	}

	if(w->small_since_ms && now_ms - w->small_since_ms >= CHIAKI_QUALITY_DROP_SIZE_MS)
		return CHIAKI_QUALITY_DROP_RESOLUTION;

	if(w->minutes_n > CHIAKI_QUALITY_WINDOW)
	{
		for(unsigned int i = 0; i < CHIAKI_QUALITY_WINDOW; i++)
			if(w->minutes[i] >= w->minute_best * 0.5)
				return CHIAKI_QUALITY_DROP_NONE;
		return CHIAKI_QUALITY_DROP_BITRATE;
	}
	return CHIAKI_QUALITY_DROP_NONE;
}

#ifdef __cplusplus
}
#endif

#endif // CHIAKI_QUALITYWATCH_H
