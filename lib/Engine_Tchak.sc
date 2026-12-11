// Engine_Tchak -- an ear that hears a beatboxer, a drum kit and a bass.
//
// THE EAR. The microphone (and the demo beatboxer, who sings into the same
// ear) goes through an FFT of 512 samples, half overlapped, and Onsets
// (rcomplex) finds where a sound starts. A beatboxer's sounds differ in
// where their energy lies: a "boum" in the lips' low burst, a "pf" or a
// "k" in the middle, a "ts" in the hiss above 5 kHz. So for each onset the
// ear takes the peaks of three bands (under 200 Hz, around 1.5 kHz, over
// 5 kHz) and of the whole, and the loudness-weighted spectral centroid and
// flatness, over the first 30 ms (deciding a little late hears the sound
// better: Stowell and Plumbley, 2010); and at 85 ms how much of the hiss
// is left (an open "tsss" or a closed "ts"). Each onset is sent to the
// script with the time it began, on the server's own clock (Sweep), which
// the script lines up with its clock from a regular message (/tchak/lv).
// A quiet microphone (a phone's, with no gain control) is lifted for the
// detectors until its room's floor is at -48 dBFS, by 30 dB at most, and
// an onset from it counts only if it stands out of that floor; the levels
// go to the script as they are, with the lift beside them.
//
// THE KIT. Sixteen voices. Modelled: a kick (a skin's fundamental bent by
// the strike, two upper modes, the beater), a snare (the batter head's
// modes, the shell, the wires that buzz as long as the head moves, the
// stick), a cross-stick, a hi-hat (one instrument that a new stroke
// re-strikes, so a closed stroke chokes an open one), three toms, a crash,
// a ride and its bell (struck metal: twenty inharmonic modes and the wash),
// a clap, a tambourine, a shaker, a cowbell. Or the 808's samples that
// every norns has (dust/audio/common/808).
//
// THE BASS. A finger on a string (twelve partials, a little stiff, plucked
// near the bridge, heard at the pickup), a synth (two saws and a square
// under a resonant filter) or a sub (a sine that drops into its note). One
// note at a time: a new one stops the last.
//
//   drum(v, vel, tune, var)        voice v (0 kick 1 snare 2 cross-stick 3 hat
//                                  4 open hat 5 pedal hat 6-8 toms high to low
//                                  9 crash 10 ride 11 bell 12 clap
//                                  13 tambourine 14 shaker 15 cowbell);
//                                  var: the snare's rimshot (0-1)
//   kit(k)                         0 modelled, 1 the 808's samples
//   place(v, pan, gain), send(v, x)   v 16 is the bass
//   bass(freq, vel, dur), bass_cut(), bass_sound(k)   0 finger 1 synth 2 sub
//   mic(on), micgain(x), thresh(x) the microphone, and how sure an onset must be
//                                  (from the microphone, also how far it must
//                                  stand out of the room's floor)
//   mouth(kind, vel, var)          the demo beatboxer (1 boum 2 pf 3 ts 4 tsss 5 k)
//   mouth_level(x)                 how loud you hear it
//   click(vel)                     the drummer's sticks, counting in
//   fx(name, x)                    dtime dfb dtone (the echo), room damp (the
//                                  reverb), bass treble (shelves, dB), comp, drive
//   space(x), level(x)
//
//   to the script (OSC, port 10111):
//   /tchak/hit id t peak low mid high centroid flatness lift
//                                  lift: what the detectors heard the
//                                  microphone raised by (1: not at all;
//                                  always 1 with the microphone off)
//   /tchak/tail id high_left total_left   high_left: from the microphone,
//                                  over the room's own hiss
//   /tchak/lv t level lift

Engine_Tchak : CroneEngine {
	classvar <nDrums = 16;
	var grpM, grpD, ear, master, hat, bus, sendBus, mouthBus, lua, osc, kit = 0, smp, bassNode, bassUntil = 0,
		ohNode, ohUntil = 0, bassSound = 0,
		pans, gains, sends, mouthLevel = 0.5;

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	*defs {
		var out = { arg sig, pan = 0;
			sig = Pan2.ar(sig * \amp.ir(1), \pan.ir(0));
			Out.ar(\out.ir(0), sig);
			Out.ar(\fx.ir(0), sig * \send.ir(0));
		};
		// the membrane's modes, relative to (0,1)
		var bessel = [1.0, 1.594, 2.136, 2.296, 2.653, 2.918, 3.156, 3.501];
		^[
			// ------------------------------------------------------------ the ear
			SynthDef(\tchak_ear, {
				var mic = SoundIn.ar(0) * \micgain.kr(1).lag(0.1) * \mic.kr(0).lag(0.05);
				var in = mic + In.ar(\mouth.ir(0));
				// (Amplitude.kr on an audio input runs its times 64 times too fast)
				var tot = A2K.kr(Amplitude.ar(in, 0.001, 0.03));
				// A QUIET MICROPHONE. A phone's microphone, with no gain control
				// of its own, can bring a beatboxer 40 to 55 dB under full scale
				// in a room 65 to 72 dB under. The room's floor is the level's
				// low (it falls at once and rises slowly); what the detectors
				// listen to is lifted until that floor is at -48 dBFS, by 30 dB
				// at most, so such a microphone finds the onsets a near one does.
				// An onset then counts only if its peak stands out of the floor,
				// by 6 dB at the default sensitivity (11 at 0 %, 4 at 100 %):
				// lifted, the room's own noise would be heard as sounds. The
				// levels sent to the script stay as they are, the lift beside
				// them. The demo beatboxer (the microphone off) is heard exactly
				// as before: no lift, no gate.
				var micOn = \mic.kr(0);
				var quiet = LagUD.kr(tot, 6, 0.15).max(1e-6);
				var lift = 1 + (((0.004 / quiet).clip(1, 31.6).lag(0.5) - 1) * micOn);
				var chain = FFT(LocalBuf(512), in * lift, 0.5, 1);
				var low = A2K.kr(Amplitude.ar(LPF.ar(LPF.ar(in, 200), 200), 0.001, 0.03));
				// the spectral onsets miss a "boum" that follows a "pf" closely:
				// a second detector, on the lows rising fast above their recent
				// level (lifted too: its step of 0.012 is an absolute one)
				var lowL = low * lift;
				var lowOn = lowL > ((LagUD.kr(lowL, 0.06, 0.12) * 2.2) + 0.012);
				var onset = Trig1.kr((Onsets.kr(chain, \thresh.kr(0.3), \rcomplex, 0.8, 0.05, 8, 11) + lowOn) > 0, 0.05);
				var mid = A2K.kr(Amplitude.ar(BPF.ar(in, 1500, 1.2), 0.001, 0.03));
				var high = A2K.kr(Amplitude.ar(HPF.ar(HPF.ar(in, 5000), 5000), 0.001, 0.03));
				// the spectrum comes a window late: weigh it with the loudness as late
				var lw = DelayN.kr(tot, 0.02, 512 / SampleRate.ir);
				var w = Lag.kr(lw, 0.012).max(1e-6);
				var cen = Lag.kr(SpecCentroid.kr(chain) * lw, 0.012) / w;
				var flat = Lag.kr(SpecFlatness.kr(chain) * lw, 0.012) / w;
				var now = Sweep.kr(0, 1);
				var t0 = Latch.kr(now, onset);
				var id = PulseCount.kr(onset);
				var d1 = TDelay.kr(onset, 0.03), d2 = TDelay.kr(onset, 0.085);
				var pt = Peak.kr(tot, onset), pl = Peak.kr(low, onset), pm = Peak.kr(mid, onset), ph = Peak.kr(high, onset);
				var stands = (pt > (Latch.kr(quiet, onset) * (\thresh.kr(0.3) * 6).clip(1.6, 3.6))).max(1 - micOn);
				// the hiss left at 85 ms, over the room's own: with a quiet
				// microphone the room's hiss alone can be a tenth of a "ts" and
				// make a closed one open. The band's floor before the onset is
				// taken out, half again over it (a steady hiss rarely reads
				// higher above its floor); the microphone only
				var hiss = Latch.kr(LagUD.kr(high, 6, 0.15), onset) * 1.5 * micOn;
				SendReply.kr(d1 * stands, '/tchak/hit', [id, t0, pt, pl, pm, ph, cen, flat, Latch.kr(lift, onset)]);
				SendReply.kr(d2 * stands, '/tchak/tail', [id, (high - hiss).max(0) / ph.max(1e-6), tot / pt.max(1e-6)]);
				SendReply.kr(Impulse.kr(20), '/tchak/lv', [now, A2K.kr(Amplitude.ar(in, 0.003, 0.12)), lift]);
			}),

			// ----------------------------------------------- the demo beatboxer
			// each sound to the ear, and to the room as loud as asked
			SynthDef(\tchak_m_boum, {
				var v = \vel.ir(0.8), k = 1 + (0.15 * \vary.ir(0));
				var f = 62 * k * EnvGen.kr(Env([2.2, 1], [0.035], -3));
				var lips = SinOsc.ar(f) * EnvGen.ar(Env.perc(0.002, 0.11, 1, -4));
				var pop = LPF.ar(WhiteNoise.ar, 320) * EnvGen.ar(Env.perc(0.001, 0.015)) * 0.5;
				var hum = LPF.ar(LFPulse.ar(95 * k, 0, 0.3) - 0.3, 380) * EnvGen.ar(Env.perc(0.01, 0.08)) * 0.2;
				var sig = (lips + pop + hum) * v * 0.45;
				Line.kr(0, 0, 0.3, doneAction: 2);
				Out.ar(\out.ir(0), sig);
				Out.ar(\room.ir(0), (sig * \hear.ir(0.5)).dup);
			}),
			SynthDef(\tchak_m_pf, {
				// the lips' burst, then the breath through them: most of it 1.5-5 kHz
				var v = \vel.ir(0.8), c = 2600 * (1 + (0.25 * \vary.ir(0)));
				var p = BPF.ar(WhiteNoise.ar, 900, 0.9) * EnvGen.ar(Env.perc(0.0005, 0.008)) * 2.2;
				var f = LPF.ar(BPF.ar(BPF.ar(WhiteNoise.ar, c, 0.8), c * 1.15, 0.9), 6000) * EnvGen.ar(Env.perc(0.004, 0.09, 1, -3));
				var sig = (p + (f * 2.6)) * v * 0.5;
				Line.kr(0, 0, 0.3, doneAction: 2);
				Out.ar(\out.ir(0), sig);
				Out.ar(\room.ir(0), (sig * \hear.ir(0.5)).dup);
			}),
			SynthDef(\tchak_m_ts, {
				var v = \vel.ir(0.8), c = 7500 * (1 + (0.12 * \vary.ir(0)));
				var t = HPF.ar(WhiteNoise.ar, 3000) * EnvGen.ar(Env.perc(0.0005, 0.003));
				var s = HPF.ar(BPF.ar(WhiteNoise.ar, c, 0.6), 5000) * EnvGen.ar(Env.perc(0.003, \len.ir(0.05), 1, -4));
				var sig = (t + (s * 1.6)) * v * 0.45;
				Line.kr(0, 0, \len.ir(0.05) + 0.1, doneAction: 2);
				Out.ar(\out.ir(0), sig);
				Out.ar(\room.ir(0), (sig * \hear.ir(0.5)).dup);
			}),
			SynthDef(\tchak_m_k, {
				var v = \vel.ir(0.8), c = 2400 * (1 + (0.2 * \vary.ir(0)));
				var sig = BPF.ar(WhiteNoise.ar, c, 0.4) * EnvGen.ar(Env.perc(0.0005, 0.014)) * 5.5;
				sig = (sig + (Ringz.ar(Impulse.ar(0), c * 0.7, 0.012) * 0.3)) * v * 0.5;
				Line.kr(0, 0, 0.1, doneAction: 2);
				Out.ar(\out.ir(0), sig);
				Out.ar(\room.ir(0), (sig * \hear.ir(0.5)).dup);
			}),

			// -------------------------------------------------------- the kit
			// a kick: the skin's fundamental, bent down after the strike (the
			// head stretched by the beater), two upper modes, the beater's click
			SynthDef(\tchak_kick, {
				var v = \vel.ir(0.8), tune = \tune.ir(1), f0 = 50 * tune;
				var bend = EnvGen.kr(Env([1.7, 1.0], [0.045], -5));
				var body = SinOsc.ar(f0 * bend, 0.5pi) * EnvGen.ar(Env.perc(0.001, 0.42, 1, -5));
				var m2 = SinOsc.ar(f0 * 1.594 * bend) * EnvGen.ar(Env.perc(0.001, 0.08)) * 0.3;
				var m3 = SinOsc.ar(f0 * 2.136 * bend) * EnvGen.ar(Env.perc(0.001, 0.045)) * 0.18;
				var click = HPF.ar(BPF.ar(WhiteNoise.ar, 3200, 1.2), 1200) * EnvGen.ar(Env.perc(0.0003, 0.005)) * (0.3 + (0.6 * v));
				var thud = LPF.ar(WhiteNoise.ar, 500) * EnvGen.ar(Env.perc(0.001, 0.02)) * 0.35;
				var sig = (body + m2 + m3 + click + thud) * (v ** 1.2);
				sig = (sig * 1.4).tanh * 0.75;
				Line.kr(0, 0, 0.6, doneAction: 2);
				out.(sig);
			}),
			// a snare: the batter head's modes, the shell, the wires, the stick
			SynthDef(\tchak_snare, {
				var v = \vel.ir(0.8), tune = \tune.ir(1), rim = \vary.ir(0), f0 = 190 * tune;
				var exc = LPF.ar(Impulse.ar(0), 2500 + (7000 * v));
				var head = Mix(Ringz.ar(exc, f0 * bessel, [0.2, 0.13, 0.1, 0.09, 0.07, 0.06, 0.05, 0.04],
					[1, 0.8, 0.6, 0.5, 0.45, 0.4, 0.3, 0.25] * (1 + (rim * [0, 0.2, 0.5, 0.6, 0.8, 1, 1, 1]))));
				var shell = Mix(Ringz.ar(exc, [430, 860] * tune, 0.05, [0.3, 0.15]));
				var hn = WhiteNoise.ar;
				var wires = BPF.ar(HPF.ar(hn, 1800), 5200, 1.6) * (Amplitude.ar(head, 0.001, 0.07) * 1.2
					+ EnvGen.ar(Env.perc(0.001, 0.13 + (0.06 * v), 1, -4)));
				var stick = HPF.ar(hn, 2500) * EnvGen.ar(Env.perc(0.0003, 0.004)) * (0.4 + rim);
				var ping = Ringz.ar(exc, 920 * tune, 0.08) * rim * 0.6;
				// a ghost note is mostly wires
				var sig = (((head * 0.5) + shell + ping) * (v ** 1.4)) + (wires * 0.9 * (v ** 0.9)) + (stick * v);
				sig = (sig * 1.2).tanh * 0.7;
				Line.kr(0, 0, 0.6, doneAction: 2);
				out.(sig);
			}),
			// a cross-stick: the stick laid on the head, its end on the rim
			SynthDef(\tchak_rim, {
				var v = \vel.ir(0.8), tune = \tune.ir(1);
				var exc = LPF.ar(Impulse.ar(0), 9000);
				var sig = Mix(Ringz.ar(exc, [1650, 2580, 3900] * tune, [0.045, 0.03, 0.02], [1, 0.6, 0.35]))
					+ (Ringz.ar(exc, 430 * tune, 0.035) * 0.6);
				Line.kr(0, 0, 0.2, doneAction: 2);
				out.(sig * v * 0.45);
			}),
			// three toms: the skin's modes, bent by the strike, and the stick
			SynthDef(\tchak_tom, {
				var v = \vel.ir(0.8), f0 = \f0.ir(120) * \tune.ir(1);
				var exc = LPF.ar(Impulse.ar(0), 2000 + (5000 * v));
				var bend = 1 + (0.12 * EnvGen.kr(Env.perc(0.0005, 0.06)) * v);
				var dec = (90 / f0).clip(0.4, 1.4);
				var skin = Mix(Ringz.ar(exc, f0 * bessel.copyRange(0, 4) * bend, [0.5, 0.25, 0.15, 0.12, 0.08] * dec,
					[1, 0.45, 0.3, 0.25, 0.15]));
				var stick = HPF.ar(WhiteNoise.ar, 2500) * EnvGen.ar(Env.perc(0.0003, 0.004)) * 0.5;
				var sig = ((skin * 0.7 * (v ** 1.3)) + (stick * v));
				sig = (sig * 1.2).tanh * 0.8;
				Line.kr(0, 0, 1.6, doneAction: 2);
				out.(sig);
			}),
			// struck metal: twenty modes, from 0 a crash, 1 a ride, 2 the bell
			SynthDef(\tchak_cym, {
				var v = \vel.ir(0.8), tune = \tune.ir(1), kind = \kind.ir(0);
				var fr = [412, 587, 731, 943, 1188, 1427, 1690, 2034, 2380, 2795, 3214, 3720, 4310, 4930, 5650, 6420, 7380, 8410, 9600, 11020];
				var crash = Klank.ar(`[fr, Array.fill(20, { arg k; 1 / (1 + (0.12 * k)) }), Array.fill(20, { arg k; 3.2 - (0.1 * k) })],
					LPF.ar(Impulse.ar(0), 9000) * (kind < 0.5), tune);
				var ride = Klank.ar(`[fr * 1.07, Array.fill(20, { arg k; 0.5 / (1 + (0.25 * k)) }), Array.fill(20, { arg k; 2.4 - (0.08 * k) })],
					LPF.ar(Impulse.ar(0), 6000) * (kind > 0.5) * (kind < 1.5), tune);
				var bell = Klank.ar(`[[710, 1185, 1640, 2310, 3050, 4120], [1, 0.8, 0.5, 0.35, 0.25, 0.15], [2.6, 2.2, 1.6, 1.2, 0.9, 0.7]],
					LPF.ar(Impulse.ar(0), 7000) * (kind > 1.5), tune);
				var washEnv = EnvGen.ar(Env([0, 1, 0.6, 0], [0.004, 0.06, Select.kr(kind.min(1), [2.6, 1.1])], [0, -2, -4]));
				var wash = BPF.ar(HPF.ar(WhiteNoise.ar, 3500), 7000, 1.5) * washEnv * Select.kr(kind, [0.5, 0.12, 0.04]);
				var ping = Mix(Ringz.ar(LPF.ar(Impulse.ar(0), 9000), [3300, 4800] * tune, 0.12, 0.25)) * (kind > 0.5);
				var sig = ((crash * 0.06) + (ride * 0.08) + (bell * 0.07) + wash + (ping * 0.5)) * (v ** 1.1);
				Line.kr(0, 0, 3.6, doneAction: 2);
				out.(sig);
			}),
			// an 808-like clap: four bursts of noise, then the room's tail
			SynthDef(\tchak_clap, {
				var v = \vel.ir(0.8), tune = \tune.ir(1);
				var bursts = EnvGen.ar(Env([0, 1, 0.2, 1, 0.2, 1, 0.2, 1, 0], [0.0005, 0.009, 0.0005, 0.009, 0.0005, 0.009, 0.0005, 0.16], -4));
				var sig = BPF.ar(WhiteNoise.ar, 1150 * tune, 0.55) * bursts * 1.6;
				Line.kr(0, 0, 0.3, doneAction: 2);
				out.(sig * v);
			}),
			// a tambourine: the jingles ring and clash, the frame thumps
			SynthDef(\tchak_tamb, {
				var v = \vel.ir(0.8), tune = \tune.ir(1);
				var hits = EnvGen.ar(Env([0, 1, 0.3, 0.8, 0.3, 0.5, 0], [0.0005, 0.006, 0.002, 0.008, 0.003, 0.012]));
				var jingles = Mix(Ringz.ar(HPF.ar(WhiteNoise.ar, 4000) * hits, [6800, 8300, 9900, 11700] * tune, 0.08, 0.05));
				var air = HPF.ar(WhiteNoise.ar, 6000) * EnvGen.ar(Env.perc(0.001, 0.12, 1, -4)) * 0.25;
				var frame = Ringz.ar(LPF.ar(Impulse.ar(0), 3000), 380, 0.05) * 0.2;
				Line.kr(0, 0, 0.4, doneAction: 2);
				out.((jingles + air + frame) * v);
			}),
			// a shaker: seeds thrown, then caught
			SynthDef(\tchak_shaker, {
				var v = \vel.ir(0.8), tune = \tune.ir(1);
				var sig = BPF.ar(WhiteNoise.ar, 6500 * tune, 1.1) * EnvGen.ar(Env([0, 1, 0], [0.012, 0.06], [2, -4]));
				Line.kr(0, 0, 0.2, doneAction: 2);
				out.(sig * v * 0.8);
			}),
			// a cowbell: a bent sheet of iron, a few strong modes
			SynthDef(\tchak_bell, {
				var v = \vel.ir(0.8), tune = \tune.ir(1);
				var exc = LPF.ar(Impulse.ar(0), 6000);
				var sig = Mix(Ringz.ar(exc, [562, 845, 1350, 1700] * tune, [0.35, 0.28, 0.12, 0.1], [1, 0.8, 0.3, 0.2]));
				Line.kr(0, 0, 0.6, doneAction: 2);
				out.(sig * v * 0.18);
			}),
			// the hi-hat: one instrument, re-struck. Six square waves at
			// inharmonic ratios beat into a metallic hiss; how long it rings is
			// the stroke's (closed, open, the foot): a new stroke chokes the last
			SynthDef(\tchak_hat, {
				var trig = DelayN.kr(\t_hit.tr(0), 0.01, ControlDur.ir);
				var v = Latch.kr(\vel.kr(0.8), trig), tune = Latch.kr(\tune.kr(1), trig);
				var dec = Latch.kr(\dec.kr(0.05), trig), dark = Latch.kr(\dark.kr(0), trig);
				var sq = Mix(LFPulse.ar([205.35, 304.41, 369.64, 522.71, 540.54, 812.21] * 1.4 * tune, 0, 0.5)) - 3;
				var metal = BPF.ar(sq, 9800 - (2500 * dark), 0.6) + (BPF.ar(sq, 7100, 0.9) * 0.5);
				var air = HPF.ar(WhiteNoise.ar, 7000) * 0.4;
				var env = EnvGen.ar(Env.perc(0.0008, 1, 1, -5), trig, timeScale: dec);
				var sig = HPF.ar(metal + air, 6000) * env * v * 0.55;
				sig = Pan2.ar(sig * \amp.kr(1), \pan.kr(0));
				Out.ar(\out.ir(0), sig);
				Out.ar(\fx.ir(0), sig * \send.kr(0));
			}),
			// a sample of the 808's
			SynthDef(\tchak_smp, {
				var buf = \buf.ir(0);
				var sig = PlayBuf.ar(1, buf, BufRateScale.ir(buf) * \rate.ir(1), doneAction: 2);
				sig = sig * EnvGen.kr(Env.asr(0, 1, 0.03), \gate.kr(1), doneAction: 2);
				out.(sig * \vel.ir(0.8));
			}),

			// -------------------------------------------------------- the bass
			// a finger on a string: twelve partials, stiff (each a little
			// sharp), plucked a sixth of the way from the bridge and heard at
			// a pickup near it; the higher partials die sooner
			SynthDef(\tchak_bass0, {
				var f = \freq.ir(55), v = \vel.ir(0.8), dur = \dur.ir(0.3);
				var exc = LPF.ar(Impulse.ar(0), 900 + (2600 * v));
				var parts = Array.fill(12, { arg i;
					var n = i + 1;
					var fn = f * n * (1 + (0.00018 * n * n)).sqrt;
					var a = ((((n * pi * 0.17).sin.abs * (n * pi * 0.2).sin.abs) + 0.02) / (n ** 0.9)) + (n == 1).if(0.25, 0);
					Ringz.ar(exc, fn.min(15000), (2.8 * (55 / f).sqrt.min(1.6)) / (1 + (0.35 * i)), a)
				});
				var thump = LPF.ar(WhiteNoise.ar, 400) * EnvGen.ar(Env.perc(0.001, 0.012)) * 0.3;
				var env = EnvGen.ar(Env([0, 1, 1, 0], [0.001, dur, 0.07], [0, 0, -3]), doneAction: 2)
					* EnvGen.kr(Env.asr(0, 1, 0.03), \gate.kr(1), doneAction: 2);
				var sig = ((Mix(parts) * 0.9) + thump) * env * (v ** 0.8);
				out.((sig * 1.3).tanh * 0.7);
			}),
			// a synth: two saws and a square an octave down, a resonant filter
			// that opens with the note
			SynthDef(\tchak_bass1, {
				var f = \freq.ir(55), v = \vel.ir(0.8), dur = \dur.ir(0.3);
				var osc = (Mix(Saw.ar(f * [1, 1.006])) * 0.4) + (Pulse.ar(f * 0.5, 0.5) * 0.35);
				var fenv = EnvGen.kr(Env.perc(0.002, 0.22));
				var sig = RLPF.ar(osc, (f * 2 + 120 + (2400 * v * fenv)).min(9000), 0.32);
				var env = EnvGen.ar(Env([0, 1, 0.8, 0], [0.003, dur, 0.06], [0, -1, -3]), doneAction: 2)
					* EnvGen.kr(Env.asr(0, 1, 0.03), \gate.kr(1), doneAction: 2);
				out.((sig * 1.5).tanh * 0.5 * env * (v ** 0.8));
			}),
			// a sub: a sine that falls into its note
			SynthDef(\tchak_bass2, {
				var f = \freq.ir(55), v = \vel.ir(0.8), dur = \dur.ir(0.3);
				var sig = SinOsc.ar(f * EnvGen.kr(Env([1.6, 1], [0.03], -4)));
				var env = EnvGen.ar(Env([0, 1, 0.7, 0], [0.002, dur, 0.1], [0, -1, -3]), doneAction: 2)
					* EnvGen.kr(Env.asr(0, 1, 0.03), \gate.kr(1), doneAction: 2);
				out.((sig * 1.8).tanh * 0.6 * env * (v ** 0.8));
			}),

			// the drummer's sticks, counting in
			SynthDef(\tchak_click, {
				var exc = LPF.ar(Impulse.ar(0), 10000);
				var sig = Mix(Ringz.ar(exc, [2250, 3420, 5100], [0.03, 0.02, 0.012], [1, 0.6, 0.3]));
				Line.kr(0, 0, 0.15, doneAction: 2);
				Out.ar(\out.ir(0), (sig * \vel.ir(0.8) * 0.35).dup);
			}),

			// the output. At their defaults (no echo sent, the shelves flat,
			// no drive) the stages pass the sound as it was; the compression
			// starts at 30 %.
			SynthDef(\tchak_master, {
				var sig = In.ar(\in.kr(0), 2);
				var snd = In.ar(\sendIn.kr(0), 2);
				var dt = \dtime.kr(0.4).lag(0.3).clip(0.02, 2.4);
				var fb = LocalIn.ar(2);
				var wet = DelayC.ar(snd, 2.5, dt) + DelayC.ar(fb, 2.5, (dt - ControlDur.ir).max(0));
				var comp = \comp.kr(0.3).lag(0.1).clip(0, 1);
				var drive = \drive.kr(0).lag(0.1).clip(0, 1);
				var thresh, slope, makeup, hot, verb;
				wet = LPF.ar(HPF.ar(wet, 150), \dtone.kr(3400).lag(0.1).clip(300, 18000));
				LocalOut.ar(([wet[1], wet[0]] * \dfb.kr(0.4).clip(0, 0.95)).softclip);
				sig = sig + wet;
				sig = BLowShelf.ar(sig, 120, 1, \bass.kr(0).lag(0.1).clip(-15, 15));
				sig = BHiShelf.ar(sig, 5000, 1, \treble.kr(0).lag(0.1).clip(-15, 15));
				thresh = (-30 * comp).dbamp;
				slope = 1 / (1 + (5 * comp));
				makeup = thresh.pow((slope - 1) * 0.6);
				sig = Compander.ar(sig, sig[0].abs.max(sig[1].abs), thresh, 1, slope, 0.008, 0.12) * makeup;
				hot = 1 + (6 * drive);
				sig = (sig * (1 - drive)) + (((sig * hot).tanh / hot.sqrt) * drive);
				verb = FreeVerb2.ar(sig[0], sig[1], 1, \room.kr(0.4).clip(0, 1), \damp.kr(0.45).clip(0, 1));
				sig = sig + (verb * \space.kr(0.12));
				// the trim: the band measured RMS 0.24 at level 1 before it, now ~0.12
				sig = Limiter.ar(LeakDC.ar(sig) * \level.kr(1).lag(0.1) * 0.5, 0.95, 0.01);
				Out.ar(\out.kr(0), sig);
			})
		]
	}

	alloc {
		var s = context.server;
		var names = ["BD", "SD", "RS", "CH", "OH", "CH", "HT", "MT", "LT", "CY", "CY", "CB", "CP", "MA", "MA", "CB"];
		Engine_Tchak.defs.do(_.add);
		smp = names.collect({ arg n; Buffer.read(s, "/home/we/dust/audio/common/808/808-" ++ n ++ ".wav") });
		s.sync;
		bus = Bus.audio(s, 2);
		sendBus = Bus.audio(s, 2);
		mouthBus = Bus.audio(s, 1);
		grpM = Group.head(context.xg);
		ear = Synth.after(grpM, \tchak_ear, [\mouth, mouthBus]);
		grpD = Group.after(ear);
		hat = Synth.head(grpD, \tchak_hat, [\out, bus, \fx, sendBus]);
		master = Synth.tail(context.xg, \tchak_master, [\in, bus, \sendIn, sendBus, \out, context.out_b]);
		pans = Array.fill(nDrums + 1, 0);
		gains = Array.fill(nDrums + 1, 1);
		sends = Array.fill(nDrums + 1, 0);
		lua = NetAddr("127.0.0.1", 10111);
		osc = [
			OSCFunc({ arg msg; lua.sendMsg('/tchak/hit', *msg[3..]) }, '/tchak/hit'),
			OSCFunc({ arg msg; lua.sendMsg('/tchak/tail', *msg[3..]) }, '/tchak/tail'),
			OSCFunc({ arg msg; lua.sendMsg('/tchak/lv', *msg[3..]) }, '/tchak/lv')
		];

		this.addCommand("drum", "ifff", { arg msg;
			var v = msg[1].asInteger, vel = msg[2].clip(0, 1.5), tune = msg[3].clip(0.5, 2), var_ = msg[4].clip(0, 1);
			var common = [\out, bus, \fx, sendBus, \vel, vel, \tune, tune, \pan, 0, \amp, 1, \send, 0];
			if (v >= 0 and: { v < nDrums }) {
				common = [\out, bus, \fx, sendBus, \vel, vel, \tune, tune, \pan, pans[v], \amp, gains[v], \send, sends[v]];
				if (kit == 1 and: { smp[v].notNil }) {
					var node;
					// a closed stroke chokes the open one still ringing
					if ((v >= 3) and: { v <= 5 } and: { ohNode.notNil } and: { SystemClock.seconds < ohUntil }) {
						ohNode.set(\gate, 0);
						ohNode = nil;
					};
					node = Synth.tail(grpD, \tchak_smp, common ++ [\buf, smp[v], \rate, tune * [1, 1, 1, 1, 1, 0.92, 1, 1, 1, 1, 1.25, 1.5, 1, 1, 1.3, 1][v],
						\vel, vel * [1, 1, 1, 1, 1, 0.5, 1, 1, 1, 1, 0.55, 0.5, 1, 1, 0.7, 1][v]]);
					if (v == 4) { ohNode = node; ohUntil = SystemClock.seconds + 1.2 };
				} {
					case
					{ v == 0 } { Synth.tail(grpD, \tchak_kick, common) }
					{ v == 1 } { Synth.tail(grpD, \tchak_snare, common ++ [\vary, var_]) }
					{ v == 2 } { Synth.tail(grpD, \tchak_rim, common) }
					{ v >= 3 and: { v <= 5 } } {
						hat.set(\vel, vel, \tune, tune, \dec, [0.055, 0.8, 0.035][v - 3], \dark, [0, 0, 0.6][v - 3],
							\pan, pans[v], \amp, gains[v], \send, sends[v], \t_hit, 1);
					}
					{ v >= 6 and: { v <= 8 } } { Synth.tail(grpD, \tchak_tom, common ++ [\f0, [182, 136, 98][v - 6]]) }
					{ v >= 9 and: { v <= 11 } } { Synth.tail(grpD, \tchak_cym, common ++ [\kind, v - 9]) }
					{ v == 12 } { Synth.tail(grpD, \tchak_clap, common) }
					{ v == 13 } { Synth.tail(grpD, \tchak_tamb, common) }
					{ v == 14 } { Synth.tail(grpD, \tchak_shaker, common) }
					{ v == 15 } { Synth.tail(grpD, \tchak_bell, common) };
				};
			};
		});

		this.addCommand("kit", "i", { arg msg; kit = msg[1].asInteger.clip(0, 1) });

		this.addCommand("place", "iff", { arg msg;
			var v = msg[1].asInteger;
			if (v >= 0 and: { v <= nDrums }) {
				pans[v] = msg[2].clip(-1, 1);
				gains[v] = msg[3].max(0);
			};
		});

		this.addCommand("send", "if", { arg msg;
			var v = msg[1].asInteger;
			if (v >= 0 and: { v <= nDrums }) { sends[v] = msg[2].clip(0, 1) };
		});

		this.addCommand("bass", "fff", { arg msg;
			var f = msg[1].clip(20, 2000), vel = msg[2].clip(0, 1.5), dur = msg[3].clip(0.02, 8);
			if (bassNode.notNil and: { SystemClock.seconds < bassUntil }) { bassNode.set(\gate, 0) };
			bassUntil = SystemClock.seconds + dur + 0.15;
			bassNode = Synth.tail(grpD, [\tchak_bass0, \tchak_bass1, \tchak_bass2][bassSound],
				[\freq, f, \vel, vel, \dur, dur, \out, bus, \fx, sendBus,
					\pan, pans[nDrums], \amp, gains[nDrums], \send, sends[nDrums]]);
		});
		this.addCommand("bass_cut", "", {
			if (bassNode.notNil and: { SystemClock.seconds < bassUntil }) { bassNode.set(\gate, 0) };
			bassNode = nil;
		});
		this.addCommand("bass_sound", "i", { arg msg; bassSound = msg[1].asInteger.clip(0, 2) });

		this.addCommand("mic", "i", { arg msg; ear.set(\mic, msg[1].clip(0, 1)) });
		this.addCommand("micgain", "f", { arg msg; ear.set(\micgain, msg[1].clip(0, 16)) });
		this.addCommand("thresh", "f", { arg msg; ear.set(\thresh, msg[1].clip(0.01, 2)) });

		this.addCommand("mouth", "iff", { arg msg;
			var k = msg[1].asInteger.clip(1, 5), vel = msg[2].clip(0, 1.5), var_ = msg[3].clip(-1, 1);
			var def = [\tchak_m_boum, \tchak_m_pf, \tchak_m_ts, \tchak_m_ts, \tchak_m_k][k - 1];
			Synth.tail(grpM, def, [\out, mouthBus, \room, bus, \hear, mouthLevel, \vel, vel, \vary, var_,
				\len, (k == 4).if(0.28, 0.05)]);
		});
		this.addCommand("mouth_level", "f", { arg msg; mouthLevel = msg[1].clip(0, 2) });

		this.addCommand("click", "f", { arg msg;
			Synth.tail(grpD, \tchak_click, [\out, bus, \vel, msg[1].clip(0, 1.5)]);
		});

		this.addCommand("fx", "sf", { arg msg;
			var k = msg[1].asSymbol;
			if ([\dtime, \dfb, \dtone, \room, \damp, \bass, \treble, \comp, \drive].includes(k)) {
				master.set(k, msg[2]);
			};
		});
		this.addCommand("space", "f", { arg msg; master.set(\space, msg[1].clip(0, 1)) });
		this.addCommand("level", "f", { arg msg; master.set(\level, msg[1].clip(0, 2)) });
	}

	free {
		if (osc.notNil) { osc.do(_.free); osc = nil };
		if (master.notNil) { master.free; master = nil };
		if (ear.notNil) { ear.free; ear = nil };
		if (grpD.notNil) { grpD.free; grpD = nil; hat = nil };
		if (grpM.notNil) { grpM.free; grpM = nil };
		[bus, sendBus, mouthBus].do({ arg b; if (b.notNil) { b.free } });
		if (smp.notNil) { smp.do({ arg b; if (b.notNil) { b.free } }); smp = nil };
	}
}
