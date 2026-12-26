// AnyPlay для iPhone та iPad: тактильний звук DualSense з PS5 → короткий опис для CoreHaptics.
// PS5 шле вібрацію DualSense як звук для двох котушок (3000 Гц, стерео, ~10 мс на пакет). На iOS джойстиком
// керує система, напряму в котушки звук не подати, тож з кожного пакета беремо силу, пік і висоту (частоту),
// а Swift (PadHaptics.swift) грає це через CoreHaptics на DualSense.
#ifndef ANYPLAY_HAPTICS_H
#define ANYPLAY_HAPTICS_H

#include <stddef.h>
#include <stdint.h>

/** Опис пакета: середня й пікова сила лівої і правої котушки (0..32767), перетини нуля (обидва канали) */
typedef struct
{
	uint16_t mean_l, mean_r, peak_l, peak_r;
	uint16_t zero_crossings;
	uint16_t frames;
} AnyPlayHapticsStats;

/** pcm — стерео int16, переміжаний; frames — кадрів на канал */
static inline void anyplay_haptics_measure(const int16_t *pcm, size_t frames, AnyPlayHapticsStats *out)
{
	uint32_t sum_l = 0, sum_r = 0;
	uint16_t peak_l = 0, peak_r = 0, zc = 0;
	int prev_l = 0, prev_r = 0;
	for(size_t i = 0; i < frames; i++)
	{
		const int l = pcm[2 * i], r = pcm[2 * i + 1];
		const uint16_t al = (uint16_t)(l < 0 ? (l == -32768 ? 32767 : -l) : l);
		const uint16_t ar = (uint16_t)(r < 0 ? (r == -32768 ? 32767 : -r) : r);
		sum_l += al;
		sum_r += ar;
		if(al > peak_l) peak_l = al;
		if(ar > peak_r) peak_r = ar;
		if(i > 0)
		{
			if((l < 0) != (prev_l < 0)) zc++;
			if((r < 0) != (prev_r < 0)) zc++;
		}
		prev_l = l;
		prev_r = r;
	}
	out->mean_l = frames ? (uint16_t)(sum_l / frames) : 0;
	out->mean_r = frames ? (uint16_t)(sum_r / frames) : 0;
	out->peak_l = peak_l;
	out->peak_r = peak_r;
	out->zero_crossings = zc;
	out->frames = (uint16_t)frames;
}

#endif
