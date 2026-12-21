// Engine_Neutron: a Behringer Neutron-inspired paraphonic engine
// two oscillators (independent freq/shape/pulse-width/level, LFO pitch mod,
// ADSR amp, hard sync of osc2 to osc1), a shared noise generator, one shared
// state-variable-style filter with its own ADSR, LFO depth, key tracking and
// near-self-oscillating resonance, overdrive with a tone control, a feedback
// delay, and a 6 x 15 patch bay (see PATCH CABLES below).
//
// IMPORTANT: noteOn/noteOff ONLY ever touch \freq and \gate. Oscillator
// level is set EXCLUSIVELY by the oscLevel command and must never be part
// of noteOn -- an earlier version set \level from a hard-coded "velocity"
// argument on every noteOn, which silently overwrote whatever level/balance
// had been dialed in the instant any note played. That was a real, confirmed
// bug (not a perception issue) and is why it's called out here explicitly.
//
// ENVELOPES: attack uses a gentle curve (-1, close to an analog RC charge)
// instead of SC's default -4 -- the default measured 89% of full level at
// HALF the attack time, so a 2 s attack felt like a fast one. Decay and
// release keep the exponential -4 curve. "retrig" restarts an envelope's
// attack (from its current level, like an analog ADSR) when a new key is
// played legato, by dropping the gate for exactly one control block.
// "retrigFull" restarts from ZERO instead: 6 ms forced fade, then a fresh
// attack; per-voice tokens make sure a key released inside that 7 ms window
// can never be reopened by the delayed callback.
//
// PATCH CABLES: sources write to srcBus (LFO, filter env, amp env, raw
// osc1, raw osc2, LFO2 -- a second, patch-only LFO with S&H and smooth
// random shapes, which took the old noise row). Each patched cable is its OWN tiny synth (read source,
// scale by amount, add onto the destination's bus), created when the cable
// is patched and freed when it's removed -- so an unpatched engine costs
// about what v0.9 did, and each cable adds only a handful of operations.
// (v1.0 ran a fixed 90-cable matrix of 216 audio-rate UGens all the time,
// even with nothing patched -- light on a desktop, and the most likely
// reason v1.0 went silent on norns' small CPU.) Destination synths read
// their bus with InFeedback: one control block (~1.3 ms) of latency, which
// is irrelevant for modulation and still FM-like for osc -> pitch; with no
// cable on a destination, InFeedback reads exactly 0.
// Only 4 destinations run at AUDIO rate (osc1 pitch, osc2 pitch, cutoff,
// vca -- the ones where audio-rate FM/AM matters). The other 11 run at
// CONTROL rate on control buses, which keeps the synths' shape/resonance/
// drive math at control rate exactly like v0.9. Control buses keep their
// last value when nothing writes them, so removing the last cable on a
// destination explicitly zeroes it, and all of them are zeroed at startup.
// destinations (0-based):
//   0 osc1 pitch  1 osc2 pitch  2 osc1 shape  3 osc2 shape  4 osc1 pw
//   5 osc2 pw     6 osc mix     7 cutoff      8 resonance   9 drive
//  10 delay time 11 delay fb   12 lfo rate   13 vca        14 noise level
// full-scale (amount 1) depths: pitch +-12 st, shape +-full morph, pw +-0.48,
// mix full crossfade, cutoff +-4 oct, res +-0.5, drive +-1, delay time
// +-2 oct, delay fb +-0.5, lfo rate +-4 oct, vca 0..2x, noise +-0.5.
//
// A few deliberate, honest compromises vs the real hardware:
//  - hard sync (osc2 -> osc1) replaces osc2's whole shape blend with a
//    dedicated synced sawtooth while active.
//  - the LFO is audio-rate and reaches 3 kHz, not the real unit's 10 kHz.
//  - "self-oscillating" filter: a noise seed is mixed into the filter's
//    input with its amplitude raised by resonance on a steep curve (res^5).
//    SC's RLPF/BPF/RHPF are amplitude-normalized (measured ~0.7x gain at any
//    Q), so they never ring up on their own; scaling the seed is what makes
//    the filter audibly "sing" near max resonance. Measured, not assumed.

Engine_Neutron : CroneEngine {

	var oscBus, lfoBus, oscSyncBus, syncDummyBus, srcBus, modBus, modBusK;
	var lfoSynth, lfo2Synth, osc1, osc2, noiseSynth, fxSynth;
	var cables; // (src * 15 + dst) -> cable Synth, only for patched cables
	var tokens; // per voice (1, 2) and filter env (0): invalidates pending full-retrig callbacks

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	alloc {
		var s = context.server;
		oscBus = Bus.audio(s, 1);
		lfoBus = Bus.audio(s, 1);
		oscSyncBus = Bus.audio(s, 1);
		syncDummyBus = Bus.audio(s, 1);
		srcBus = Bus.audio(s, 6);   // 0 lfo, 1 filter env, 2 amp env, 3 osc1 raw, 4 osc2 raw, 5 lfo2
		modBus = Bus.audio(s, 15);  // audio-rate destinations (0, 1, 7, 13 used)
		modBusK = Bus.control(s, 15); // control-rate destinations (the rest)
		15.do({ arg i; s.sendMsg(\c_set, modBusK.index + i, 0) }); // no stale values
		cables = Dictionary.new;
		tokens = [0, 0, 0];

		SynthDef(\neutron_lfo, { arg out=0, rate=2, shape=0, srcOut=0, rateMod=0;
			var sinT, triT, sawT, sqT, rampT, w0, w1, w2, w3, w4, sig;
			rate = (rate * (2 ** (In.kr(rateMod, 1) * 4))).clip(0.01, 3000);
			sinT = SinOsc.ar(rate);
			triT = LFTri.ar(rate);
			sawT = LFSaw.ar(rate);
			sqT = (LFPulse.ar(rate, 0, 0.5) * 2) - 1;
			rampT = LFSaw.ar(rate).neg; // reverse sawtooth
			shape = shape.clip(0, 4);
			w0 = (1 - (shape - 0).abs).clip(0, 1);
			w1 = (1 - (shape - 1).abs).clip(0, 1);
			w2 = (1 - (shape - 2).abs).clip(0, 1);
			w3 = (1 - (shape - 3).abs).clip(0, 1);
			w4 = (1 - (shape - 4).abs).clip(0, 1);
			sig = (sinT * w0) + (triT * w1) + (sawT * w2) + (sqT * w3) + (rampT * w4);
			Out.ar(out, sig);
			Out.ar(srcOut, sig);
		}).add;

		SynthDef(\neutron_osc, { arg out=0, lfoIn=0, freq=220, gate=0, shape=0, level=0.2,
				hzLag=0.05, lfoToPitch=0, atk=0.01, dec=0.1, sus=0.8, rel=0.2,
				pw=0.5, syncOut=0, syncIn=0, sync=0, drift=3, t_retrig=0,
				rawOut=0, envOut=0, pitchMod=0, shapeMod=0, pwMod=0, mixMod=0, mixSign=1;
			var sig, env, sinT, triT, sawT, sqT, w0, w1, w2, w3, lfoSig, modFreq,
				syncedSaw, blended, wander, egate, shp, pwS, mixGain;
			lfoSig = In.ar(lfoIn, 1);
			freq = Lag.kr(freq, hzLag);
			// analog-style pitch drift: slow random wander of +-`drift` cents,
			// rate picked randomly per oscillator so the two wander independently.
			wander = LFNoise2.kr(Rand(0.15, 0.45)) * drift.clip(0, 20);
			modFreq = freq * (2 ** (((lfoSig * lfoToPitch) + (wander / 100)
				+ (InFeedback.ar(pitchMod, 1) * 12)) / 12));
			modFreq = modFreq.clip(0.1, 20000); // keeps heavy patched FM sane
			Out.ar(syncOut, modFreq);
			shp = (Lag.kr(shape.clip(0, 3), 0.05) + (In.kr(shapeMod, 1) * 3)).clip(0, 3);
			triT = LFTri.ar(modFreq);
			// sine shaped from the triangle (soft tanh), like 3340-style
			// oscillators -- measured ~1.8% THD, an analog-like impure sine.
			sinT = (triT * 1.5).tanh / 1.5.tanh;
			sawT = Saw.ar(modFreq);
			pwS = (pw + (In.kr(pwMod, 1) * 0.48)).clip(0.02, 0.98);
			sqT = Pulse.ar(modFreq, pwS);
			w0 = (1 - (shp - 0).abs).clip(0, 1);
			w1 = (1 - (shp - 1).abs).clip(0, 1);
			w2 = (1 - (shp - 2).abs).clip(0, 1);
			w3 = (1 - (shp - 3).abs).clip(0, 1);
			blended = (sinT * w0) + (triT * w1) + (sawT * w2) + (sqT * w3);
			syncedSaw = SyncSaw.ar(In.ar(syncIn, 1).max(1), modFreq);
			sig = Select.ar(sync.clip(0, 1), [blended, syncedSaw]);
			// retrig: gate drops to 0 for exactly one control block, so the
			// envelope restarts its attack from wherever it currently is.
			egate = gate * (1 - Trig1.kr(t_retrig, ControlDur.ir));
			env = EnvGen.kr(Env.new([0, 1, sus.clip(0, 1), 0],
				[atk.max(0.002), dec.max(0.001), rel.max(0.003)], [-1, -4, -4], 2), egate);
			// patched "mix": positive pushes toward osc2, negative toward osc1
			mixGain = 1 - (In.kr(mixMod, 1) * mixSign).clip(0, 1);
			Out.ar(rawOut, sig);            // patch source: the raw, always-running oscillator
			Out.ar(envOut, K2A.ar(env));    // patch source: amp envelope (both oscs sum here)
			Out.ar(out, sig * env * level * mixGain);
		}).add;

		SynthDef(\neutron_noise, { arg out=0, level=0, gate=0, levelMod=0;
			var env = EnvGen.kr(Env.asr(0.005, 1, 0.05), gate, doneAction: 0);
			var lv = (Lag.kr(level, 0.05) + (In.kr(levelMod, 1) * 0.5)).clip(0, 1);
			Out.ar(out, PinkNoise.ar(1) * lv * env);
		}).add;

		SynthDef(\neutron_fx, { arg in=0, out=0, lfoIn=0, cutoff=1200, res=0.3, mode=0,
				drive=0, dtime=0.3, dfb=0.3, dmix=0, level=0.7, lfoToCutoff=0,
				fgate=0, fatk=0.01, fdec=0.2, fsus=0, frel=0.2, fenvAmt=0,
				keyTrackHz=261.6256, keyTrackAmt=0, tone=0.7, t_fretrig=0,
				fenvOut=0, cutMod=0, resMod=0, driveMod=0, dtimeMod=0, dfbMod=0, vcaMod=0;
			var sig, rq, lp, bp, hp, filt, driven, dline, fbIn, mixed, lfoSig, fenv,
				modCutoff, toneHz, seed, seedAmt, resM, drv, dt, fb, fg;
			resM = (res + (In.kr(resMod, 1) * 0.5)).clip(0, 1);
			// noise seed for near-self-oscillation (see file header)
			seedAmt = (resM ** 5) * 0.45;
			seed = WhiteNoise.ar(1) * seedAmt;
			sig = In.ar(in, 1) + seed;
			lfoSig = In.ar(lfoIn, 1);
			fg = fgate * (1 - Trig1.kr(t_fretrig, ControlDur.ir));
			fenv = EnvGen.kr(Env.new([0, 1, fsus.clip(0, 1), 0],
				[fatk.max(0.002), fdec.max(0.001), frel.max(0.003)], [-1, -4, -4], 2), fg);
			Out.ar(fenvOut, K2A.ar(fenv)); // patch source: filter envelope
			modCutoff = Lag.kr(cutoff, 0.02) + (lfoSig * lfoToCutoff) + (fenv * fenvAmt);
			modCutoff = modCutoff * ((keyTrackHz / 261.6256) ** keyTrackAmt);
			modCutoff = modCutoff * (2 ** (InFeedback.ar(cutMod, 1) * 4));
			modCutoff = modCutoff.clip(20, 12000);
			rq = (1 - (resM * 0.98)).max(0.02);
			lp = RLPF.ar(sig, modCutoff, rq);
			hp = RHPF.ar(sig, modCutoff, rq);
			bp = BPF.ar(sig, modCutoff, rq);
			filt = Select.ar(mode.clip(0, 2), [lp, bp, hp]);
			// sqrt-curved so the drive front-loads early in the knob's travel
			// (the linear version was nearly inaudible over the first quarter).
			drv = (Lag.kr(drive.clip(0, 1), 0.02) + In.kr(driveMod, 1)).clip(0, 1).sqrt;
			driven = (filt * (1 + (drv * 9))).tanh;
			sig = XFade2.ar(filt, driven, (drv * 2) - 1);
			toneHz = (tone.clip(0, 1) * 14500) + 500;
			sig = LPF.ar(sig, toneHz);
			dt = (Lag.kr(dtime.clip(0.01, 1.2), 0.05) * (2 ** (In.kr(dtimeMod, 1) * 2))).clip(0.01, 1.2);
			fb = (Lag.kr(dfb.clip(0, 1), 0.02) + (In.kr(dfbMod, 1) * 0.5)).clip(0, 1);
			fbIn = LocalIn.ar(1);
			dline = DelayL.ar(sig + (fbIn * fb * 0.9), 1.3, dt);
			dline = LPF.ar(dline, 3500);
			LocalOut.ar(dline);
			mixed = (sig * (1 - dmix)) + (dline * dmix.clip(0, 1));
			mixed = mixed * level * (1 + InFeedback.ar(vcaMod, 1)).clip(0, 2);
			mixed = Limiter.ar(mixed, 0.95);
			Out.ar(out, mixed ! 2);
		}).add;

		// one patch cable: source bus -> (clipped, scaled) -> destination bus.
		// clip keeps the summed amp env (two oscillators) within -1..1.
		SynthDef(\neutron_cable, { arg in=0, out=0, amt=0;
			Out.ar(out, In.ar(in, 1).clip(-1, 1) * Lag.kr(amt, 0.03));
		}).add;
		// control-rate version, for the 11 control-rate destinations
		SynthDef(\neutron_cable_k, { arg in=0, out=0, amt=0;
			Out.kr(out, A2K.kr(In.ar(in, 1)).clip(-1, 1) * Lag.kr(amt, 0.03));
		}).add;

		// LFO2: a second, patch-only LFO (patch bay row 6). control rate (very
		// cheap), 0.01-50 hz, 7 morphable shapes: sine, triangle, saw, square,
		// ramp, S&H (stepped random) and random (smooth random).
		SynthDef(\neutron_lfo2, { arg srcOut=0, rate=0.5, shape=0;
			var r = rate.clip(0.01, 50);
			var sh = shape.clip(0, 6);
			var sigs = [SinOsc.kr(r), LFTri.kr(r), LFSaw.kr(r),
				(LFPulse.kr(r, 0, 0.5) * 2) - 1, LFSaw.kr(r).neg,
				LFNoise0.kr(r), LFNoise2.kr(r)];
			var sig = Mix.fill(7, { arg i; sigs[i] * (1 - (sh - i).abs).clip(0, 1) });
			Out.ar(srcOut, K2A.ar(sig));
		}).add;

		context.server.sync;

		// node order: lfo first; osc1 before osc2 (osc2 reads osc1's sync freq
		// in the same block); oscs/noise before fx. cables are added at the
		// TAIL of the group, after every source has been written this block.
		lfoSynth = Synth.new(\neutron_lfo, [\out, lfoBus.index,
			\srcOut, srcBus.index, \rateMod, modBusK.index + 12], context.xg);
		lfo2Synth = Synth.after(lfoSynth, \neutron_lfo2, [\srcOut, srcBus.index + 5]);
		osc1 = Synth.after(lfo2Synth, \neutron_osc,
			[\out, oscBus.index, \lfoIn, lfoBus.index,
			 \syncOut, oscSyncBus.index, \syncIn, syncDummyBus.index,
			 \rawOut, srcBus.index + 3, \envOut, srcBus.index + 2,
			 \pitchMod, modBus.index + 0, \shapeMod, modBusK.index + 2,
			 \pwMod, modBusK.index + 4, \mixMod, modBusK.index + 6, \mixSign, 1]);
		osc2 = Synth.after(osc1, \neutron_osc,
			[\out, oscBus.index, \lfoIn, lfoBus.index,
			 \syncOut, syncDummyBus.index, \syncIn, oscSyncBus.index,
			 \rawOut, srcBus.index + 4, \envOut, srcBus.index + 2,
			 \pitchMod, modBus.index + 1, \shapeMod, modBusK.index + 3,
			 \pwMod, modBusK.index + 5, \mixMod, modBusK.index + 6, \mixSign, -1]);
		noiseSynth = Synth.after(osc2, \neutron_noise,
			[\out, oscBus.index, \levelMod, modBusK.index + 14]);
		fxSynth = Synth.after(noiseSynth, \neutron_fx,
			[\in, oscBus.index, \out, context.out_b.index, \lfoIn, lfoBus.index,
			 \fenvOut, srcBus.index + 1,
			 \cutMod, modBus.index + 7, \resMod, modBusK.index + 8,
			 \driveMod, modBusK.index + 9, \dtimeMod, modBusK.index + 10,
			 \dfbMod, modBusK.index + 11, \vcaMod, modBus.index + 13]);

		// --- commands: voice 1 or 2 selects which oscillator ---

		this.addCommand("noteOn", "if", { arg msg;
			var voice = msg[1].asInteger;
			var hz = msg[2];
			if((voice == 1) || (voice == 2), { tokens[voice] = tokens[voice] + 1 });
			if(voice == 1, { osc1.set(\freq, hz, \gate, 1) });
			if(voice == 2, { osc2.set(\freq, hz, \gate, 1) });
		});

		this.addCommand("noteOff", "i", { arg msg;
			var voice = msg[1].asInteger;
			// bumping the token cancels a pending full-retrig "gate open", so a
			// key released within the 7 ms restart window can't get stuck on
			if((voice == 1) || (voice == 2), { tokens[voice] = tokens[voice] + 1 });
			if(voice == 1, { osc1.set(\gate, 0) });
			if(voice == 2, { osc2.set(\gate, 0) });
		});

		// restart this voice's amp envelope AND the shared filter envelope
		// from their current level -- sent by the script on every NEW key
		// press when retrig is on (not on in-place octave/root retunes).
		this.addCommand("retrig", "i", { arg msg;
			var voice = msg[1].asInteger;
			if(voice == 1, { osc1.set(\t_retrig, 1) });
			if(voice == 2, { osc2.set(\t_retrig, 1) });
			fxSynth.set(\t_fretrig, 1);
		});

		// FULL retrig: restart this voice's amp envelope and the filter
		// envelope from ZERO. a forced 6 ms release (gate = -1.006) fades the
		// note out first -- an instant drop to zero would click -- then 7 ms
		// later the gate reopens and the attack starts over from silence.
		this.addCommand("retrigFull", "i", { arg msg;
			var voice = msg[1].asInteger;
			var syn = if(voice == 1, { osc1 }, { if(voice == 2, { osc2 }, { nil }) });
			var tv, tf;
			if(syn.notNil, {
				tokens[voice] = tokens[voice] + 1;
				tokens[0] = tokens[0] + 1;
				tv = tokens[voice];
				tf = tokens[0];
				syn.set(\gate, -1.006);
				fxSynth.set(\fgate, -1.006);
				SystemClock.sched(0.007, {
					if(tokens[voice] == tv, { syn.set(\gate, 1) });
					if(tokens[0] == tf, { fxSynth.set(\fgate, 1) });
					nil
				});
			});
		});

		// patch(src 0-5, dst 0-14, amount -1..1). amount 0 removes the cable
		// (frees its synth); otherwise the cable is created or its amount set.
		this.addCommand("patch", "iif", { arg msg;
			var src = msg[1].asInteger, dst = msg[2].asInteger, amt = msg[3];
			var key = (src * 15) + dst;
			if((src >= 0) && (src < 6) && (dst >= 0) && (dst < 15), {
				var audioRate = [0, 1, 7, 13].includes(dst);
				var outBus = if(audioRate, { modBus.index + dst }, { modBusK.index + dst });
				if(amt == 0, {
					if(cables[key].notNil, {
						cables[key].free;
						cables.removeAt(key);
						// a control bus keeps its last value: zero it once no
						// cable writes this destination any more
						if(audioRate.not && cables.keys.select({ arg k; (k % 15) == dst }).isEmpty, {
							context.server.sendMsg(\c_set, outBus, 0);
						});
					});
				}, {
					if(cables[key].notNil, {
						cables[key].set(\amt, amt);
					}, {
						cables[key] = Synth.tail(context.xg, if(audioRate, \neutron_cable, \neutron_cable_k),
							[\in, srcBus.index + src, \out, outBus, \amt, amt]);
					});
				});
			});
		});

		// remove every cable. takes a dummy int: every norns engine command
		// here has at least one argument, to stay on the well-trodden path.
		this.addCommand("patchClear", "i", { arg msg;
			cables.do({ arg c; c.free });
			cables = Dictionary.new;
			15.do({ arg i; context.server.sendMsg(\c_set, modBusK.index + i, 0) });
		});

		// engine status for the script's screen: server DSP load in percent,
		// polled once a second. if this poll never arrives, the script knows
		// the engine isn't running and says so on screen.
		this.addPoll(\neutron_cpu, { context.server.avgCPU ? 0 });

		postln("Neutron engine: ready (" ++ cables.size ++ " cables)");

		this.addCommand("oscShape", "if", { arg msg;
			var voice = msg[1].asInteger;
			if(voice == 1, { osc1.set(\shape, msg[2]) });
			if(voice == 2, { osc2.set(\shape, msg[2]) });
		});

		this.addCommand("oscLevel", "if", { arg msg;
			var voice = msg[1].asInteger;
			if(voice == 1, { osc1.set(\level, msg[2]) });
			if(voice == 2, { osc2.set(\level, msg[2]) });
		});

		this.addCommand("oscDrift", "f", { arg msg;
			osc1.set(\drift, msg[1]); osc2.set(\drift, msg[1]);
		});

		this.addCommand("oscPw", "if", { arg msg;
			var voice = msg[1].asInteger;
			if(voice == 1, { osc1.set(\pw, msg[2]) });
			if(voice == 2, { osc2.set(\pw, msg[2]) });
		});

		this.addCommand("oscSync", "i", { arg msg; osc2.set(\sync, msg[1]); });

		this.addCommand("glide", "f", { arg msg;
			osc1.set(\hzLag, msg[1]);
			osc2.set(\hzLag, msg[1]);
		});

		this.addCommand("noiseLevel", "f", { arg msg; noiseSynth.set(\level, msg[1]); });
		this.addCommand("noiseGate", "i", { arg msg; noiseSynth.set(\gate, msg[1]); });

		this.addCommand("cutoff", "f", { arg msg; fxSynth.set(\cutoff, msg[1]); });
		this.addCommand("resonance", "f", { arg msg; fxSynth.set(\res, msg[1]); });
		this.addCommand("filterMode", "i", { arg msg; fxSynth.set(\mode, msg[1]); });
		this.addCommand("drive", "f", { arg msg; fxSynth.set(\drive, msg[1]); });
		this.addCommand("driveTone", "f", { arg msg; fxSynth.set(\tone, msg[1]); });
		this.addCommand("delayTime", "f", { arg msg; fxSynth.set(\dtime, msg[1]); });
		this.addCommand("delayFeedback", "f", { arg msg; fxSynth.set(\dfb, msg[1]); });
		this.addCommand("delayMix", "f", { arg msg; fxSynth.set(\dmix, msg[1]); });
		this.addCommand("outputLevel", "f", { arg msg; fxSynth.set(\level, msg[1]); });

		this.addCommand("filterKeyTrackHz", "f", { arg msg; fxSynth.set(\keyTrackHz, msg[1]); });
		this.addCommand("filterKeyTrackAmount", "f", { arg msg; fxSynth.set(\keyTrackAmt, msg[1]); });

		this.addCommand("ampAttack", "f", { arg msg; osc1.set(\atk, msg[1]); osc2.set(\atk, msg[1]); });
		this.addCommand("ampDecay", "f", { arg msg; osc1.set(\dec, msg[1]); osc2.set(\dec, msg[1]); });
		this.addCommand("ampSustain", "f", { arg msg; osc1.set(\sus, msg[1]); osc2.set(\sus, msg[1]); });
		this.addCommand("ampRelease", "f", { arg msg; osc1.set(\rel, msg[1]); osc2.set(\rel, msg[1]); });

		this.addCommand("filterEnvGate", "i", { arg msg;
			tokens[0] = tokens[0] + 1; // cancels a pending full-retrig reopen
			fxSynth.set(\fgate, msg[1]);
		});
		this.addCommand("filterAttack", "f", { arg msg; fxSynth.set(\fatk, msg[1]); });
		this.addCommand("filterDecay", "f", { arg msg; fxSynth.set(\fdec, msg[1]); });
		this.addCommand("filterSustain", "f", { arg msg; fxSynth.set(\fsus, msg[1]); });
		this.addCommand("filterRelease", "f", { arg msg; fxSynth.set(\frel, msg[1]); });
		this.addCommand("filterEnvAmount", "f", { arg msg; fxSynth.set(\fenvAmt, msg[1]); });

		this.addCommand("lfoRate", "f", { arg msg; lfoSynth.set(\rate, msg[1]); });
		this.addCommand("lfoShape", "f", { arg msg; lfoSynth.set(\shape, msg[1]); });
		this.addCommand("lfo2Rate", "f", { arg msg; lfo2Synth.set(\rate, msg[1]); });
		this.addCommand("lfo2Shape", "f", { arg msg; lfo2Synth.set(\shape, msg[1]); });
		this.addCommand("lfoToPitch", "f", { arg msg;
			osc1.set(\lfoToPitch, msg[1]); osc2.set(\lfoToPitch, msg[1]);
		});
		this.addCommand("lfoToCutoff", "f", { arg msg; fxSynth.set(\lfoToCutoff, msg[1]); });
	}

	free {
		cables.do({ arg c; c.free });
		lfoSynth.free;
		lfo2Synth.free;
		osc1.free;
		osc2.free;
		noiseSynth.free;
		fxSynth.free;
		oscBus.free;
		lfoBus.free;
		oscSyncBus.free;
		syncDummyBus.free;
		srcBus.free;
		modBus.free;
		modBusK.free;
	}
}
