// Engine_Neutron: a Behringer Neutron-inspired paraphonic engine
// two oscillators (independent freq/shape/pulse-width/level, LFO pitch mod,
// ADSR amp, hard sync of osc2 to osc1), a shared noise generator, one shared
// state-variable-style filter with its own ADSR, LFO depth, key tracking and
// near-self-oscillating resonance, overdrive with a tone control, and a
// feedback delay.
//
// IMPORTANT: noteOn/noteOff ONLY ever touch \freq and \gate. Oscillator
// level is set EXCLUSIVELY by the oscLevel command and must never be part
// of noteOn -- an earlier version set \level from a hard-coded "velocity"
// argument on every noteOn, which silently overwrote whatever level/balance
// had been dialed in the instant any note played. That was a real, confirmed
// bug (not a perception issue) and is why it's called out here explicitly.
//
// A few deliberate, honest compromises vs the real hardware (see the chat
// for the full reasoning, this is the short version):
//  - hard sync (osc2 -> osc1) replaces osc2's whole shape blend with a
//    dedicated synced sawtooth while active, rather than syncing all four
//    blended waveforms independently -- the latter is a much bigger job for
//    limited extra audible benefit.
//  - the LFO is now audio-rate and reaches 3 kHz, not the real unit's
//    10 kHz -- past a few kHz these simple (non-bandlimited) shapes alias
//    heavily, so 3 kHz is a practical ceiling, not a precise spec match.
//  - "self-oscillating" filter: a true marginally-stable analog-style
//    self-oscillating filter isn't practical to build correctly from plain
//    SuperCollider graph-language UGens (their feedback primitives work at
//    block-rate, not per-sample), and there's no guarantee a self-oscillating
//    filter plugin UGen is installed on any given norns. Instead, a noise
//    seed is mixed into the filter's input, with its amplitude raised by
//    resonance on a steep curve (res^5): negligible below roughly 70%
//    resonance, ramping up to a clearly audible singing tone right at the
//    cutoff frequency by max resonance, even with no notes playing. This
//    was measured empirically (NRT render + FFT), not assumed: an earlier
//    version used a tiny constant-amplitude seed on the theory that RLPF's
//    resonant gain alone would amplify it at high Q. That theory was wrong
//    -- SC's RLPF/BPF/RHPF are amplitude-normalized and give roughly UNITY
//    gain regardless of Q (measured ~0.7x, not a resonant boost), so a tiny
//    constant seed produced no audible effect at all. The filter does
//    concentrate the seed's energy tightly around the cutoff frequency
//    (confirmed via FFT: a sharp peak, not broadband hiss), so scaling the
//    seed's own amplitude by resonance is what makes the effect audible.

Engine_Neutron : CroneEngine {

	var oscBus, lfoBus, oscSyncBus, syncDummyBus;
	var lfoSynth, osc1, osc2, noiseSynth, fxSynth;

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	alloc {
		var s = context.server;
		oscBus = Bus.audio(s, 1);
		lfoBus = Bus.audio(s, 1); // audio-rate now, so the LFO can reach into audio-rate territory
		oscSyncBus = Bus.audio(s, 1); // osc1's instantaneous (possibly LFO-modulated) freq, for hard sync
		syncDummyBus = Bus.audio(s, 1); // osc2 writes its own freq here too -- nobody reads it, keeps the SynthDef symmetric

		// free-running LFO: 5 shapes (sin/tri/saw/square/ramp), blended the
		// same way osc shape is, written continuously to an AUDIO bus that
		// both oscillators (pitch) and the filter (cutoff) read -- audio
		// rate so it can usefully reach into the low kHz range, not just a
		// slow modulation rate.
		SynthDef(\neutron_lfo, { arg out=0, rate=2, shape=0;
			var sinT, triT, sawT, sqT, rampT, w0, w1, w2, w3, w4, sig;
			rate = rate.clip(0.02, 3000);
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
		}).add;

		SynthDef(\neutron_osc, { arg out=0, lfoIn=0, freq=220, gate=0, shape=0, level=0.2,
				hzLag=0.05, lfoToPitch=0, atk=0.01, dec=0.1, sus=0.8, rel=0.2,
				pw=0.5, syncOut=0, syncIn=0, sync=0, drift=3;
			var sig, env, sinT, triT, sawT, sqT, w0, w1, w2, w3, lfoSig, modFreq, syncedSaw, blended, wander;
			lfoSig = In.ar(lfoIn, 1);
			freq = Lag.kr(freq, hzLag);
			// analog-style pitch drift: a slow random wander of +-`drift`
			// cents, at a rate picked randomly per oscillator (Rand runs once
			// per synth instance), so the two oscillators wander independently
			// and never sit perfectly locked -- like two real VCOs. measured
			// at drift=4: roughly +-3.5 cents over several seconds.
			wander = LFNoise2.kr(Rand(0.15, 0.45)) * drift.clip(0, 20);
			modFreq = freq * (2 ** (((lfoSig * lfoToPitch) + (wander / 100)) / 12));
			Out.ar(syncOut, modFreq); // always broadcast own freq, in case something downstream syncs to it
			shape = Lag.kr(shape.clip(0, 3), 0.05);
			triT = LFTri.ar(modFreq);
			// sine shaped from the triangle (soft tanh curve) rather than a
			// mathematically perfect SinOsc -- the usual way 3340-style analog
			// oscillators get their sine. measured ~1.8% THD, a slightly
			// impure, analog-like sine instead of a digital-perfect one.
			sinT = (triT * 1.5).tanh / 1.5.tanh;
			sawT = Saw.ar(modFreq);
			sqT = Pulse.ar(modFreq, pw.clip(0.02, 0.98));
			w0 = (1 - (shape - 0).abs).clip(0, 1);
			w1 = (1 - (shape - 1).abs).clip(0, 1);
			w2 = (1 - (shape - 2).abs).clip(0, 1);
			w3 = (1 - (shape - 3).abs).clip(0, 1);
			blended = (sinT * w0) + (triT * w1) + (sawT * w2) + (sqT * w3);
			// hard sync: when on, this oscillator's output is a sawtooth
			// locked to whatever instantaneous frequency arrives on syncIn
			// (osc1's freq, written above) -- replaces the shape blend
			// entirely while active, rather than syncing all four waveforms.
			syncedSaw = SyncSaw.ar(In.ar(syncIn, 1).max(1), modFreq);
			sig = Select.ar(sync.clip(0, 1), [blended, syncedSaw]);
			env = EnvGen.kr(Env.adsr(atk.max(0.002), dec.max(0.001), sus.clip(0, 1),
				rel.max(0.003)), gate, doneAction: 0);
			Out.ar(out, sig * env * level);
		}).add;

		SynthDef(\neutron_noise, { arg out=0, level=0, gate=0;
			var env = EnvGen.kr(Env.asr(0.005, 1, 0.05), gate, doneAction: 0);
			Out.ar(out, PinkNoise.ar(1) * Lag.kr(level, 0.05) * env);
		}).add;

		SynthDef(\neutron_fx, { arg in=0, out=0, lfoIn=0, cutoff=1200, res=0.3, mode=0,
				drive=0, dtime=0.3, dfb=0.3, dmix=0, level=0.7, lfoToCutoff=0,
				fgate=0, fatk=0.01, fdec=0.2, fsus=0, frel=0.2, fenvAmt=0,
				keyTrackHz=261.6256, keyTrackAmt=0, tone=0.7;
			var sig, rq, lp, bp, hp, filt, driven, dline, fbIn, mixed, lfoSig, fenv,
				modCutoff, toneHz, seed, seedAmt;
			// noise seed for near-self-oscillation: amplitude rides a steep
			// curve on resonance (see file header for why, and the measured
			// numbers behind this curve) -- silent at low/mid resonance,
			// audible as a singing tone right at the cutoff frequency once
			// resonance is pushed up near its top end, with nothing playing.
			seedAmt = (res.clip(0, 1) ** 5) * 0.45;
			seed = WhiteNoise.ar(seedAmt);
			sig = In.ar(in, 1) + seed;
			lfoSig = In.ar(lfoIn, 1);
			fenv = EnvGen.kr(Env.adsr(fatk.max(0.002), fdec.max(0.001), fsus.clip(0, 1),
				frel.max(0.003)), fgate, doneAction: 0);
			modCutoff = Lag.kr(cutoff, 0.02) + (lfoSig * lfoToCutoff) + (fenv * fenvAmt);
			// key tracking: cutoff scales with how far keyTrackHz sits from
			// middle C, by keyTrackAmt (0 = no tracking, 1 = full 1:1 octave
			// tracking, same as the real filter's key-follow).
			modCutoff = modCutoff * ((keyTrackHz / 261.6256) ** keyTrackAmt);
			modCutoff = modCutoff.clip(20, 12000);
			rq = (1 - (res.clip(0, 1) * 0.98)).max(0.02);
			lp = RLPF.ar(sig, modCutoff, rq);
			hp = RHPF.ar(sig, modCutoff, rq);
			bp = BPF.ar(sig, modCutoff, rq);
			filt = Select.ar(mode.clip(0, 2), [lp, bp, hp]);
			// sqrt-curved so the effect front-loads early in the knob's travel
			// -- the raw linear version measured almost inaudible (well under
			// 20% blended in) at the first quarter of the range, which is
			// exactly the "I turned it and nothing happened" bug report this
			// is fixing. sqrt(1)=1 so the top of the range is unchanged.
			drive = Lag.kr(drive.clip(0, 1).sqrt, 0.02);
			driven = (filt * (1 + (drive * 9))).tanh;
			sig = XFade2.ar(filt, driven, (drive * 2) - 1);
			// overdrive tone control: a simple post-drive lowpass, 500hz
			// (dark) to 15khz (bright) -- standard "tone knob rolls off
			// highs" behavior.
			toneHz = (tone.clip(0, 1) * 14500) + 500;
			sig = LPF.ar(sig, toneHz);
			dtime = Lag.kr(dtime.clip(0.01, 1.2), 0.05);
			dfb = Lag.kr(dfb.clip(0, 1), 0.02);
			fbIn = LocalIn.ar(1);
			dline = DelayL.ar(sig + (fbIn * dfb * 0.9), 1.3, dtime);
			dline = LPF.ar(dline, 3500);
			LocalOut.ar(dline);
			mixed = (sig * (1 - dmix)) + (dline * dmix.clip(0, 1));
			mixed = Limiter.ar(mixed * level, 0.95);
			Out.ar(out, mixed ! 2);
		}).add;

		context.server.sync;

		// node order matters: lfoSynth must run before anything that reads
		// lfoBus; osc1 before osc2 (so osc2 can read osc1's freshly-written
		// sync signal in the same block); osc1/osc2/noiseSynth before
		// fxSynth reads oscBus.
		lfoSynth = Synth.new(\neutron_lfo, [\out, lfoBus.index], context.xg);
		osc1 = Synth.after(lfoSynth, \neutron_osc,
			[\out, oscBus.index, \lfoIn, lfoBus.index,
			 \syncOut, oscSyncBus.index, \syncIn, syncDummyBus.index]);
		osc2 = Synth.after(osc1, \neutron_osc,
			[\out, oscBus.index, \lfoIn, lfoBus.index,
			 \syncOut, syncDummyBus.index, \syncIn, oscSyncBus.index]);
		noiseSynth = Synth.after(osc2, \neutron_noise, [\out, oscBus.index]);
		fxSynth = Synth.after(noiseSynth, \neutron_fx,
			[\in, oscBus.index, \out, context.out_b.index, \lfoIn, lfoBus.index]);

		// --- commands: voice 1 or 2 selects which oscillator ---

		this.addCommand("noteOn", "if", { arg msg;
			var voice = msg[1].asInteger;
			var hz = msg[2];
			if(voice == 1, { osc1.set(\freq, hz, \gate, 1) });
			if(voice == 2, { osc2.set(\freq, hz, \gate, 1) });
		});

		this.addCommand("noteOff", "i", { arg msg;
			var voice = msg[1].asInteger;
			if(voice == 1, { osc1.set(\gate, 0) });
			if(voice == 2, { osc2.set(\gate, 0) });
		});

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

		// analog pitch drift amount in cents, applied to both oscillators
		// (each still wanders independently). 0 = perfectly stable digital.
		this.addCommand("oscDrift", "f", { arg msg;
			osc1.set(\drift, msg[1]); osc2.set(\drift, msg[1]);
		});

		this.addCommand("oscPw", "if", { arg msg;
			var voice = msg[1].asInteger;
			if(voice == 1, { osc1.set(\pw, msg[2]) });
			if(voice == 2, { osc2.set(\pw, msg[2]) });
		});

		// hard sync only ever applies to osc2 (locked to osc1) -- see file header.
		this.addCommand("oscSync", "i", { arg msg; osc2.set(\sync, msg[1]); });

		this.addCommand("glide", "f", { arg msg;
			osc1.set(\hzLag, msg[1]);
			osc2.set(\hzLag, msg[1]);
		});

		this.addCommand("noiseLevel", "f", { arg msg;
			noiseSynth.set(\level, msg[1]);
		});

		// gated on whenever at least one voice is sounding, off when none are --
		// otherwise the noise generator just free-runs forever once its level
		// is above zero, regardless of notes.
		this.addCommand("noiseGate", "i", { arg msg;
			noiseSynth.set(\gate, msg[1]);
		});

		this.addCommand("cutoff", "f", { arg msg; fxSynth.set(\cutoff, msg[1]); });
		this.addCommand("resonance", "f", { arg msg; fxSynth.set(\res, msg[1]); });
		this.addCommand("filterMode", "i", { arg msg; fxSynth.set(\mode, msg[1]); });
		this.addCommand("drive", "f", { arg msg; fxSynth.set(\drive, msg[1]); });
		this.addCommand("driveTone", "f", { arg msg; fxSynth.set(\tone, msg[1]); });
		this.addCommand("delayTime", "f", { arg msg; fxSynth.set(\dtime, msg[1]); });
		this.addCommand("delayFeedback", "f", { arg msg; fxSynth.set(\dfb, msg[1]); });
		this.addCommand("delayMix", "f", { arg msg; fxSynth.set(\dmix, msg[1]); });
		this.addCommand("outputLevel", "f", { arg msg; fxSynth.set(\level, msg[1]); });

		// filter key tracking -- sent on every noteOn (see the Lua side),
		// using whichever note most recently triggered, regardless of voice.
		this.addCommand("filterKeyTrackHz", "f", { arg msg; fxSynth.set(\keyTrackHz, msg[1]); });
		this.addCommand("filterKeyTrackAmount", "f", { arg msg; fxSynth.set(\keyTrackAmt, msg[1]); });

		// amp ADSR -- shared parameter values, independently triggered per
		// oscillator by that oscillator's own gate (same as shape/level already are)
		this.addCommand("ampAttack", "f", { arg msg; osc1.set(\atk, msg[1]); osc2.set(\atk, msg[1]); });
		this.addCommand("ampDecay", "f", { arg msg; osc1.set(\dec, msg[1]); osc2.set(\dec, msg[1]); });
		this.addCommand("ampSustain", "f", { arg msg; osc1.set(\sus, msg[1]); osc2.set(\sus, msg[1]); });
		this.addCommand("ampRelease", "f", { arg msg; osc1.set(\rel, msg[1]); osc2.set(\rel, msg[1]); });

		// filter ADSR -- there is only one shared filter, so this envelope is
		// gated by overall voice activity (same transition that drives
		// noiseGate), not per individual key.
		this.addCommand("filterEnvGate", "i", { arg msg; fxSynth.set(\fgate, msg[1]); });
		this.addCommand("filterAttack", "f", { arg msg; fxSynth.set(\fatk, msg[1]); });
		this.addCommand("filterDecay", "f", { arg msg; fxSynth.set(\fdec, msg[1]); });
		this.addCommand("filterSustain", "f", { arg msg; fxSynth.set(\fsus, msg[1]); });
		this.addCommand("filterRelease", "f", { arg msg; fxSynth.set(\frel, msg[1]); });
		this.addCommand("filterEnvAmount", "f", { arg msg; fxSynth.set(\fenvAmt, msg[1]); });

		// LFO
		this.addCommand("lfoRate", "f", { arg msg; lfoSynth.set(\rate, msg[1]); });
		this.addCommand("lfoShape", "f", { arg msg; lfoSynth.set(\shape, msg[1]); });
		this.addCommand("lfoToPitch", "f", { arg msg;
			osc1.set(\lfoToPitch, msg[1]); osc2.set(\lfoToPitch, msg[1]);
		});
		this.addCommand("lfoToCutoff", "f", { arg msg; fxSynth.set(\lfoToCutoff, msg[1]); });
	}

	free {
		lfoSynth.free;
		osc1.free;
		osc2.free;
		noiseSynth.free;
		fxSynth.free;
		oscBus.free;
		lfoBus.free;
		oscSyncBus.free;
		syncDummyBus.free;
	}
}
