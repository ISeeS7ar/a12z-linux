// SPDX-License-Identifier: MIT
/*
 * j417_protect: thermal speaker protection for the iPad Pro 11" 2020 (J417)
 * speakers, as a mono LADSPA plugin for PipeWire's filter-chain.
 *
 * iPadOS limits each speaker with a model of its voice coil and magnet
 * temperature (AUSpeakerProtectionV3; values in
 * /Library/Audio/Tunings/J417/AU/j417-aufx-spp3-appl.plist, "OL_thermal").
 * This is the open loop part of that: the power the amp puts into the coil is
 * computed from the samples, two first order stages follow it (coil on top of
 * magnet on top of ambient), and the gain is reduced so that the coil stays
 * below its limit. No voltage/current telemetry is used, so the ambient is
 * taken as iPadOS's worst case (50 C). Speakersafetyd of Asahi Linux uses the
 * same model and parameter names.
 *
 *   T_magnet -> T_ambient + P * tr_magnet   with tau_magnet
 *   T_coil   -> T_magnet  + P * tr_coil     with tau_coil
 *
 * Below the soft limit (t_limit - headroom) the signal passes unchanged.
 * At it, the power is held to what keeps the coil there:
 * P_allowed = (soft limit - T_magnet) / tr_coil.
 * The model keeps cooling while the stream is stopped (wall clock).
 *
 * RUN531 adds the excursion control (disp() below), also after iPadOS.
 * With "Excursion limit mm" = 0 that part is off.
 *
 * Build: gcc -O2 -fPIC -shared -o j417_protect.so j417_protect.c -lm
 */
#include <fcntl.h>
#include <ladspa.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

enum { P_IN, P_OUT, P_VFS, P_R, P_TR_COIL, P_TR_MAGNET, P_TAU_COIL, P_TAU_MAGNET, P_T_LIMIT, P_HEADROOM, P_AMBIENT, P_ID,
       P_MT, P_KT, P_CT, P_PHI, P_XLIM, P_QD, P_GBW, P_RAMP,
       P_COUNT };

#define LOOKAHEAD_S	0.002	/* plist Thermal_LookaheadDelay_ms */
#define PEAK_ATTACK_S	0.0001	/* plist Disp_PeakAttackTime_s */
#define PEAK_DECAY_S	0.01	/* plist Disp_PeakDecayTime_s */
#define FB_INT_S	0.00001	/* plist Disp_FBIntegrationTime_s */
#define DELAY_MAX	1024

struct prot {
	LADSPA_Data *port[P_COUNT];
	double rate, t_coil, t_magnet, gain, p_smooth;
	struct timespec last;
	int have_last, since_report, do_report;
	/* excursion control, see disp() */
	float delay[DELAY_MAX];
	int dpos;
	double xo1, xo2;	/* predicted excursion of the input, mm */
	double xy1, xy2;	/* predicted excursion of the output, mm */
	double pk_ol, pk_out, fb, g;
	double fx1, fx2, fy1, fy2;	/* control filter */
	double g_max_seen, g_cached, c1, c2, kn;
};

static LADSPA_Handle instantiate(const LADSPA_Descriptor *d, unsigned long rate)
{
	struct prot *p = calloc(1, sizeof(*p));

	if (p) {
		p->rate = rate;
		p->gain = 1.0;
		p->t_coil = p->t_magnet = -1000.0; /* set from the ambient on the first run */
		p->do_report = getenv("J417_PROTECT_REPORT") != NULL;
	}
	return p;
}

static void connect_port(LADSPA_Handle h, unsigned long port, LADSPA_Data *data)
{
	((struct prot *)h)->port[port] = data;
}

/* with J417_PROTECT_REPORT set in PipeWire's environment: one line per speaker in /dev/shm, about once a second */
static void report(struct prot *p, double power)
{
	char path[64], line[96];
	int fd, n;

	snprintf(path, sizeof(path), "/dev/shm/j417-protect-%d", (int)*p->port[P_ID]);
	fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_NONBLOCK, 0644);
	if (fd < 0)
		return;
	n = snprintf(line, sizeof(line), "coil %.1f magnet %.1f gain_db %.1f power_w %.3f excursion_peak_mm %.3f\n", p->t_coil,
		     p->t_magnet, 20.0 * log10(p->gain > 1e-6 ? p->gain : 1e-6), power, p->g_max_seen);
	p->g_max_seen = 0.0;
	if (write(fd, line, n) < 0) { }
	close(fd);
}

/* poles of a second order system at w (rad/s), quality q, sampled: 1 + a1 z^-1 + a2 z^-2 (as CLSPKernel_v3) */
static void poles(double w, double q, double t, double *a1, double *a2)
{
	double r = exp(-w * t / (2.0 * q));
	double d = 1.0 - 1.0 / (4.0 * q * q);

	*a1 = -2.0 * r * (d > 0.0 ? cos(w * t * sqrt(d)) : 1.0);
	*a2 = r * r;
}

/*
 * Excursion control the way iPadOS's CLSPKernel_v3 does it (RUN531; read
 * from libAudioDSP.dylib, own code). The speaker is a mass on a spring:
 *   mt x'' + (ct + phi^2/Reb) x' + kt x = phi/Reb * V
 * so below its resonance the excursion follows the voltage, above it falls
 * with 1/f^2. The excursion the signal would cause is predicted with that
 * model from the undelayed samples; the audio itself runs through a delay
 * of 2 ms and a filter whose zeros cancel the speaker's resonance and whose
 * poles put a new one at w_c with quality q_d. w_c is raised by
 * sqrt(peak / x_lim) while the predicted peak is above the limit: that
 * scales the excursion in the bass down to the limit and leaves everything
 * above the resonance alone. A second model on the output corrects what the
 * prediction missed (fb).
 */
static void disp(struct prot *p, LADSPA_Data *buf, unsigned long n)
{
	double t = 1.0 / p->rate, r = *p->port[P_R], mt = *p->port[P_MT], kt = *p->port[P_KT];
	double ct = *p->port[P_CT] + *p->port[P_PHI] * *p->port[P_PHI] / r, x_lim = *p->port[P_XLIM];
	double vfs = *p->port[P_VFS] * r / (r + *p->port[P_RAMP]);	/* "ageff" */
	double w_d = sqrt(kt / mt), q = sqrt(mt * kt) / ct, w_t = w_d / sqrt(*p->port[P_GBW]), q_d = *p->port[P_QD];
	/* mm of excursion per unit sample value at low frequencies */
	double g0 = vfs * *p->port[P_PHI] / (r * kt) * 1000.0;
	double a1, a2, c1, c2, b0, k_att = 1.0 - exp(-t / PEAK_ATTACK_S), k_dec = 1.0 - exp(-t / PEAK_DECAY_S);
	double k_fb = 1.0 - exp(-t / FB_INT_S), g_max = 8.0 * x_lim;
	int dly = (int)(LOOKAHEAD_S * p->rate + 0.5);
	unsigned long i;

	if (q < 0.51)
		q = 0.51;
	if (dly >= DELAY_MAX)
		dly = DELAY_MAX - 1;
	if (p->g < x_lim)
		p->g = x_lim, p->fb = 1.0;
	poles(w_d, q, t, &a1, &a2);
	b0 = g0 * (1.0 + a1 + a2);

	for (i = 0; i < n; i++) {
		double in = buf[i], xd, x, y, a, wc, kn;

		/* excursion this sample would cause without control */
		x = b0 * in - a1 * p->xo1 - a2 * p->xo2;
		p->xo2 = p->xo1; p->xo1 = x;
		a = fabs(x);
		p->pk_ol += (a > p->pk_ol ? k_att : k_dec) * (a - p->pk_ol);

		p->g = (p->pk_ol > x_lim ? p->pk_ol : x_lim) * p->fb;
		if (p->g > g_max)
			p->g = g_max;
		if (p->g > p->g_max_seen)
			p->g_max_seen = p->g;

		/* the delayed sample through the control filter */
		xd = p->delay[(p->dpos - dly) & (DELAY_MAX - 1)];
		p->delay[p->dpos] = in;
		p->dpos = (p->dpos + 1) & (DELAY_MAX - 1);
		/* the poles only move while the limit is exceeded: keep them otherwise (exp/cos per sample is not free) */
		if (p->g != p->g_cached) {
			wc = w_t * sqrt(p->g / x_lim);
			if (wc * t > 2.5)
				wc = 2.5 / t;
			poles(wc, q_d, t, &p->c1, &p->c2);
			p->kn = (1.0 - p->c1 + p->c2) / (1.0 - a1 + a2);	/* unity gain at half the sample rate */
			p->g_cached = p->g;
		}
		c1 = p->c1; c2 = p->c2; kn = p->kn;
		y = xd + a1 * p->fx1 + a2 * p->fx2 - c1 * p->fy1 - c2 * p->fy2;
		p->fx2 = p->fx1; p->fx1 = xd;
		p->fy2 = p->fy1; p->fy1 = y;
		y *= kn;
		buf[i] = y;

		/* what the output does to the speaker, and the correction from it */
		x = b0 * y - a1 * p->xy1 - a2 * p->xy2;
		p->xy2 = p->xy1; p->xy1 = x;
		a = fabs(x);
		p->pk_out += (a > p->pk_out ? k_att : k_dec) * (a - p->pk_out);
		a = p->pk_out / x_lim;
		p->fb += k_fb * ((a > 1.0 ? a : 1.0) - p->fb);
	}
}

static void run(LADSPA_Handle h, unsigned long n)
{
	struct prot *p = h;
	const LADSPA_Data *in = p->port[P_IN];
	LADSPA_Data *out = p->port[P_OUT];
	double vfs = *p->port[P_VFS], r = *p->port[P_R], tr_c = *p->port[P_TR_COIL], tr_m = *p->port[P_TR_MAGNET];
	double tau_c = *p->port[P_TAU_COIL], tau_m = *p->port[P_TAU_MAGNET];
	double soft = *p->port[P_T_LIMIT] - *p->port[P_HEADROOM], amb = *p->port[P_AMBIENT];
	double dt = n / p->rate, sum = 0.0, power, allowed, target, g0, step, k;
	struct timespec now;
	unsigned long i;

	if (!n)
		return;
	if (p->t_coil < -500.0)
		p->t_coil = p->t_magnet = amb;

	/* time the stream was stopped: cool down without power */
	clock_gettime(CLOCK_MONOTONIC, &now);
	if (p->have_last) {
		double gap = (now.tv_sec - p->last.tv_sec) + (now.tv_nsec - p->last.tv_nsec) * 1e-9 - dt;

		if (gap > 0.05) {
			p->t_magnet = amb + (p->t_magnet - amb) * exp(-gap / tau_m);
			p->t_coil = p->t_magnet + (p->t_coil - p->t_magnet) * exp(-gap / tau_c);
		}
	}
	p->last = now;
	p->have_last = 1;

	/* power of this block at unity gain */
	for (i = 0; i < n; i++)
		sum += (double)in[i] * in[i];
	power = sum / n * vfs * vfs / r;

	/* the gain for this block: hold the coil at the soft limit once it gets there */
	target = 1.0;
	if (p->t_coil >= soft - 2.0) {
		allowed = (soft - p->t_magnet) / tr_c;
		if (allowed < 0.01)
			allowed = 0.01;
		/* blend in over the last two degrees, so the gain does not jump */
		k = (p->t_coil - (soft - 2.0)) / 2.0;
		if (k > 1.0)
			k = 1.0;
		if (power > allowed)
			target = 1.0 - k * (1.0 - sqrt(allowed / power));
	}
	/* down at once (over this block), up slowly (about 1 s) */
	g0 = p->gain;
	if (target < g0)
		p->gain = target;
	else
		p->gain = g0 + (target - g0) * (1.0 - exp(-dt / 1.0));
	step = (p->gain - g0) / n;
	for (i = 0; i < n; i++)
		out[i] = in[i] * (g0 + step * (i + 1));

	/* excursion control on the thermally limited signal; adds 2 ms of delay */
	if (*p->port[P_XLIM] > 0.0f) {
		disp(p, out, n);
		for (sum = 0.0, i = 0; i < n; i++)
			sum += (double)out[i] * out[i];
		power = sum / n * vfs * vfs / r;
	} else {
		power *= p->gain * p->gain;
	}

	/* the model, with the power that actually went out */
	p->t_magnet += (amb + power * tr_m - p->t_magnet) * (1.0 - exp(-dt / tau_m));
	p->t_coil += (p->t_magnet + power * tr_c - p->t_coil) * (1.0 - exp(-dt / tau_c));
	/* never past the hard limit, whatever the block size */
	if (p->t_coil > soft + *p->port[P_HEADROOM])
		p->gain *= 0.5;

	p->p_smooth += (power - p->p_smooth) * 0.05;
	/* file I/O in the audio thread costs dropouts: only for debugging */
	if (p->do_report) {
		p->since_report += n;
		if (p->since_report >= p->rate) {
			p->since_report = 0;
			report(p, p->p_smooth);
		}
	}
}

static void cleanup(LADSPA_Handle h)
{
	free(h);
}

static const char *const names[P_COUNT] = {
	"In", "Out", "Full scale volts", "Coil ohms", "Coil K per W", "Magnet K per W", "Coil tau s", "Magnet tau s",
	"Coil limit C", "Headroom K", "Ambient C", "Id",
	"Mass kg", "Stiffness N per m", "Damping Ns per m", "Force factor", "Excursion limit mm", "Target Q",
	"Bandwidth factor", "Amp output ohms",
};
static LADSPA_PortDescriptor pd[P_COUNT];
static LADSPA_PortRangeHint hints[P_COUNT];
static LADSPA_Descriptor desc = {
	.UniqueID = 0x4a343137,
	.Label = "j417_protect",
	.Properties = LADSPA_PROPERTY_HARD_RT_CAPABLE,
	.Name = "J417 thermal speaker protection",
	.Maker = "a12z-linux",
	.Copyright = "MIT",
	.PortCount = P_COUNT,
	.PortDescriptors = pd,
	.PortNames = names,
	.PortRangeHints = hints,
	.instantiate = instantiate,
	.connect_port = connect_port,
	.run = run,
	.cleanup = cleanup,
};

const LADSPA_Descriptor *ladspa_descriptor(unsigned long index)
{
	int i;

	if (index)
		return NULL;
	pd[P_IN] = LADSPA_PORT_INPUT | LADSPA_PORT_AUDIO;
	pd[P_OUT] = LADSPA_PORT_OUTPUT | LADSPA_PORT_AUDIO;
	for (i = P_VFS; i < P_COUNT; i++)
		pd[i] = LADSPA_PORT_INPUT | LADSPA_PORT_CONTROL;
	return &desc;
}
