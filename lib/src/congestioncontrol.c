// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL

#include <chiaki/congestioncontrol.h>
#include <chiaki/time.h>

#define CONGESTION_CONTROL_INTERVAL_MS 200

CHIAKI_EXPORT uint64_t chiaki_congestion_control_smooth_loss(ChiakiCongestionControl *control, uint64_t received, uint64_t lost)
{
	const uint64_t total = received + lost;
	if(!total)
		return 0; // nothing arrived at all: says nothing about the network, keep the history
	const double now = (double)lost / (double)total;
	double least = now;
	for(int i = 0; i < 2; i++)
		if(control->loss_recent[i] < least)
			least = control->loss_recent[i];
	control->loss_recent[0] = control->loss_recent[1];
	control->loss_recent[1] = now;
	if(lost && least <= 0.0)
		control->bursts_ignored++;
	return (uint64_t)((double)total * least + 0.5);
}

CHIAKI_EXPORT uint64_t chiaki_congestion_control_reported_loss(ChiakiCongestionControl *control, uint64_t now_ms, uint64_t received, uint64_t lost)
{
	const uint64_t total = received + lost;
	const double measured = total > 0 ? (double)lost / (double)total : 0;
	const double loss_max = chiaki_loss_report_max(&control->loss_report, now_ms, measured, control->packet_loss_max);
	const uint64_t smooth = chiaki_congestion_control_smooth_loss(control, received, lost); // always, it keeps the history
	uint64_t report = control->loss_report.lifted ? lost : smooth;
	if(total > 0 && (double)report / (double)total > loss_max)
		report = (uint64_t)((double)total * loss_max);
	return report;
}

static void *congestion_control_thread_func(void *user)
{
	ChiakiCongestionControl *control = user;
	chiaki_thread_set_affinity(CHIAKI_THREAD_NAME_CONGESTION);

	ChiakiErrorCode err = chiaki_bool_pred_cond_lock(&control->stop_cond);
	if(err != CHIAKI_ERR_SUCCESS)
		return NULL;

	while(true)
	{
		err = chiaki_bool_pred_cond_timedwait(&control->stop_cond, CONGESTION_CONTROL_INTERVAL_MS);
		if(err != CHIAKI_ERR_TIMEOUT)
			break;

		uint64_t received;
		uint64_t lost;
		chiaki_packet_stats_get(control->stats, true, &received, &lost);
		ChiakiTakionCongestionPacket packet = { 0 };
		uint64_t total = received + lost;
		control->packet_loss = total > 0 ? (double)lost / total : 0;
		const bool was_lifted = control->loss_report.lifted;
		const uint64_t measured = lost;
		lost = chiaki_congestion_control_reported_loss(control, chiaki_time_now_monotonic_ms(), received, lost);
		received = total - lost;
		if(control->loss_report.lifted != was_lifted)
			CHIAKI_LOGI(control->takion->log, "[anyplay-net] loss %.0f%%: %s", control->loss_report.smoothed * 100.0,
				control->loss_report.lifted ? "reporting it to the console as it is" : "back to the usual clamp");
		if(lost < measured)
			CHIAKI_LOGD(control->takion->log, "Reported packet loss: measured=%.1f%% reported=%.1f%%",
				control->packet_loss * 100.0, (double)lost / total * 100.0);
		control->received_total += received;
		control->lost_total += lost;
		packet.received = (uint16_t)received;
		packet.lost = (uint16_t)lost;
		CHIAKI_LOGV(control->takion->log, "Sending Congestion Control Packet, received: %u, lost: %u",
			(unsigned int)packet.received, (unsigned int)packet.lost);
		chiaki_takion_send_congestion(control->takion, &packet);
	}

	chiaki_bool_pred_cond_unlock(&control->stop_cond);
	return NULL;
}

CHIAKI_EXPORT ChiakiErrorCode chiaki_congestion_control_start(ChiakiCongestionControl *control, ChiakiTakion *takion, ChiakiPacketStats *stats, double packet_loss_max, bool packet_loss_honest)
{
	control->takion = takion;
	control->stats = stats;
	control->packet_loss_max = packet_loss_max;
	chiaki_loss_report_init(&control->loss_report, packet_loss_honest);
	control->packet_loss = 0;
	control->received_total = 0;
	control->lost_total = 0;
	control->loss_recent[0] = control->loss_recent[1] = 0;
	control->bursts_ignored = 0;

	ChiakiErrorCode err = chiaki_bool_pred_cond_init(&control->stop_cond);
	if(err != CHIAKI_ERR_SUCCESS)
		return err;

	err = chiaki_thread_create(&control->thread, congestion_control_thread_func, control);
	if(err != CHIAKI_ERR_SUCCESS)
	{
		chiaki_bool_pred_cond_fini(&control->stop_cond);
		return err;
	}

	chiaki_thread_set_name(&control->thread, "Chiaki Congestion Control");

	return CHIAKI_ERR_SUCCESS;
}

CHIAKI_EXPORT ChiakiErrorCode chiaki_congestion_control_stop(ChiakiCongestionControl *control)
{
	ChiakiErrorCode err = chiaki_bool_pred_cond_signal(&control->stop_cond);
	if(err != CHIAKI_ERR_SUCCESS)
		return err;

	err = chiaki_thread_join(&control->thread, NULL);
	if(err != CHIAKI_ERR_SUCCESS)
		return err;
	control->thread.thread = 0;

	return chiaki_bool_pred_cond_fini(&control->stop_cond);
}
