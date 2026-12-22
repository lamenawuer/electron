// Engine_Neutron v2: a Behringer Neutron-inspired engine with the real
// Neutron's 56-jack patch bay (32 inputs, 24 outputs, numbered as on the
// hardware panel, 45-100).
//
// HOW PATCHING WORKS HERE
// Every OUTPUT jack is an audio bus that its module always writes. Every
// INPUT jack is a pair of synth arguments: which bus it reads, and an amount.
// A cable = pointing an input at an output's bus (command "jack"). Removing
// it points the input back at its NORMAL (the default connection the real
// synth has without cables) or at a silent bus. So cables cost nothing extra.
// Inputs read with InFeedback: a patch that goes "backwards" in the signal
// flow arrives one control block (~1.3 ms) late, which is harmless.
// The four audio-path inputs (VCF IN, OD IN, VCA IN, DELAY IN) and VCA CV,
// E.GATE 1/2 and S&H CLOCK switch between an internal zero-latency normal
// and the patched signal, so the unpatched synth sounds exactly as before.
//
// NORMALS (what an input gets with no cable):
//   VCF IN = OSC MIX, OD IN = VCF 1, VCA IN = OVERDRIVE, DELAY IN = VCA,
//   VCA CV = fully open, FREQ MOD = LFO (scaled by mod depth),
//   E.GATE 1/2 = keyboard gates, S&H IN = NOISE, S&H CLOCK = S&H rate.
//
// Honest differences from the hardware:
//  - ENV 1 (the amp envelope) runs once PER OSCILLATOR, before the filter,
//    so the two keyboards stay independent in PARA mode. The VCA is
//    therefore normalled fully open; patch ENV 1 into VCA CV for the real
//    single-VCA behaviour (it then shapes the whole sound a second time).
//  - VCF 2 gives the complementary response: LP -> HP, HP -> LP, BP -> notch.
//    (The manual describes VCF 2 as mode-dependent; this mapping is our
//    assumption.)
//  - ASSIGN outputs our second LFO (LFO2); the hardware's ASSIGN is a MIDI
//    source (CC, velocity...) we don't have.
//  - signal scaling: an amount of 1 means full scale: pitch +-12 semitones,
//    shape full morph, pw +-0.48, resonance +-0.5, delay time +-2 octaves,
//    LFO rate +-4 octaves, LFO shape full; FREQ MOD is scaled by mod depth
//    (octaves); VCA CV, gates and utilities take signals as they come.
//
// Also kept from v1: analog-style drift and shaped sine, slow-rate
// phase-resettable LFOs, BBD-style delay, a singing filter at max resonance,
// hard sync, SOFT/FULL retrig. noteOn/noteOff only ever touch freq and gate
// (an early version overwrote oscillator level on every note -- a real bug).

Engine_Neutron : CroneEngine {

	var outBus, zeroBus, oscSyncBus, syncDummyBus;
	var lfoSynth, lfo2Synth, utilSynth, osc1, osc2, noiseSynth, fxSynth;
	var inputTable, tokens;
	var modVals, modFunc; // live modulated values, for the script's screen

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	alloc {
		var s = context.server;
		var ob;
		outBus = Bus.audio(s, 24);   // output jacks 77-100 -> index 0-23
		zeroBus = Bus.audio(s, 1);   // never written: what an unpatched input reads
		oscSyncBus = Bus.audio(s, 1);
		syncDummyBus = Bus.audio(s, 1);
		tokens = [0, 0, 0];
		ob = { arg jack; outBus.index + (jack - 77) }; // bus of an output jack

		// LFO (jacks: out 89 LFO, 90 LFO UNI; in 65 RATE, 66 SHAPE, 67 TRIG).
		// one phase counter, so tempo sync and LFO TRIG restart it on the beat.
		SynthDef(\neutron_lfo, { arg out=0, uniOut=0, rate=2, shape=0, t_reset=0,
				rateIn=0, rateAmt=0, shapeIn=0, shapeAmt=0, trigIn=0, trigAmt=0;
			var ph, sinT, triT, sawT, sqT, rampT, w, sig, shp, trig;
			rate = (rate * (2 ** (A2K.kr(InFeedback.ar(rateIn, 1)) * rateAmt * 4))).clip(0.001, 3000);
			shp = (shape + (A2K.kr(InFeedback.ar(shapeIn, 1)) * shapeAmt * 4)).clip(0, 4);
			trig = InFeedback.ar(trigIn, 1) * trigAmt;
			ph = Phasor.ar(t_reset + trig, rate / SampleRate.ir, 0, 1);
			sinT = (ph * 2pi).sin;
			triT = (4 * (ph - 0.5).abs) - 1;
			sawT = (ph * 2) - 1;
			sqT = ((ph < 0.5) * 2) - 1;
			rampT = 1 - (ph * 2);
			w = Array.fill(5, { arg i; (1 - (shp - i).abs).clip(0, 1) });
			sig = (sinT * w[0]) + (triT * w[1]) + (sawT * w[2]) + (sqT * w[3]) + (rampT * w[4]);
			Out.ar(out, sig);
			Out.ar(uniOut, (sig * 0.5) + 0.5);
			SendReply.kr(Impulse.kr(15), '/neutron_mod', [rate, shp], 0);
		}).add;

		// LFO2, comes out of the ASSIGN jack (100). control rate, 0.001-50 hz,
		// 7 shapes: sine, triangle, saw, square, ramp, S&H, smooth random.
		SynthDef(\neutron_lfo2, { arg out=0, rate=0.5, shape=0, t_reset=0;
			var r = rate.clip(0.001, 50);
			var sh = shape.clip(0, 6);
			var ph = Phasor.kr(t_reset, r / ControlRate.ir, 0, 1);
			var wrapped = (HPZ1.kr(ph) < 0) + t_reset;
			var sigs = [(ph * 2pi).sin, (4 * (ph - 0.5).abs) - 1, (ph * 2) - 1,
				((ph < 0.5) * 2) - 1, 1 - (ph * 2),
				Latch.kr(WhiteNoise.kr(1), wrapped), LFNoise2.kr(r)];
			var sig = Mix.fill(7, { arg i; sigs[i] * (1 - (sh - i).abs).clip(0, 1) });
			Out.ar(out, K2A.ar(sig));
		}).add;

		// utilities: INVERT, MULT, ATT 1/2, SLEW, SUM 1/2, S&H -- one synth.
		SynthDef(\neutron_util, { arg invOut=0, mult1Out=0, mult2Out=0, att1Out=0, att2Out=0,
				slewOut=0, sum1Out=0, sum2Out=0, shOut=0,
				invIn=0, invAmt=0, multIn=0, multAmt=0, att1In=0, att1Amt=0,
				att1CvIn=0, att1CvAmt=0, att2In=0, att2Amt=0, slewIn=0, slewAmt=0,
				s1aIn=0, s1aAmt=0, s1bIn=0, s1bAmt=0, s2aIn=0, s2aAmt=0, s2bIn=0, s2bAmt=0,
				shSrcIn=0, shSrcAmt=0, shClkIn=0, shClkAmt=0, shClkP=0,
				att1=1, att2=1, slewTime=0.5, shRate=4, shGlide=0;
			var rd = { arg b, a; InFeedback.ar(b, 1) * a };
			var multSig = rd.(multIn, multAmt);
			var g1 = (Lag.kr(att1, 0.02) + (A2K.kr(rd.(att1CvIn, att1CvAmt)))).clip(0, 1);
			var clock, held;
			Out.ar(invOut, rd.(invIn, invAmt).neg);
			Out.ar(mult1Out, multSig);
			Out.ar(mult2Out, multSig);
			Out.ar(att1Out, rd.(att1In, att1Amt) * g1);
			Out.ar(att2Out, rd.(att2In, att2Amt) * Lag.kr(att2, 0.02));
			Out.ar(slewOut, Lag.ar(rd.(slewIn, slewAmt), slewTime.clip(0.001, 20)));
			Out.ar(sum1Out, rd.(s1aIn, s1aAmt) + rd.(s1bIn, s1bAmt));
			Out.ar(sum2Out, rd.(s2aIn, s2aAmt) + rd.(s2bIn, s2bAmt));
			clock = Select.kr(shClkP, [Impulse.kr(shRate.clip(0.01, 200)),
				A2K.kr(rd.(shClkIn, shClkAmt))]);
			held = Latch.kr(A2K.kr(rd.(shSrcIn, shSrcAmt)), clock);
			Out.ar(shOut, K2A.ar(Lag.kr(held, shGlide.clip(0, 5))));
			SendReply.kr(Impulse.kr(15), '/neutron_mod', [g1], 2);
		}).add;

		// one oscillator with its own amp envelope (ENV 1). writes: OSC 1/2
		// (raw), its enveloped signal into OSC MIX, ENV 1 and MIDI GATE (both
		// oscillators share those two buses: osc2 writes the max of the two).
		// inputs: own pitch, OSC1+2 pitch, SHAPE, PW, E.GATE 1.
		SynthDef(\neutron_osc, { arg out=0, lfoIn=0, freq=220, gate=0, shape=0, level=0.2,
				hzLag=0.05, lfoToPitch=0, atk=0.01, dec=0.1, sus=0.8, rel=0.2,
				pw=0.5, syncOut=0, syncIn=0, sync=0, drift=3, t_retrig=0,
				rawOut=0, envOut=0, gateOut=0, maxMode=0,
				pIn=0, pAmt=0, p12In=0, p12Amt=0, shIn=0, shAmt=0, pwIn=0, pwAmt=0,
				egIn=0, egAmt=0, egP=0, modId=3;
			var sig, env, sinT, triT, sawT, sqT, w, modFreq, syncedSaw, blended,
				wander, keyg, egate, shp, pwS, pitchCv;
			freq = Lag.kr(freq, hzLag);
			wander = LFNoise2.kr(Rand(0.15, 0.45)) * drift.clip(0, 20);
			pitchCv = (InFeedback.ar(pIn, 1) * pAmt) + (InFeedback.ar(p12In, 1) * p12Amt);
			modFreq = freq * (2 ** (((In.ar(lfoIn, 1) * lfoToPitch) + (wander / 100)
				+ (pitchCv * 12)) / 12));
			modFreq = modFreq.clip(0.1, 20000);
			Out.ar(syncOut, modFreq);
			shp = (Lag.kr(shape.clip(0, 3), 0.05) + (A2K.kr(InFeedback.ar(shIn, 1)) * shAmt * 3)).clip(0, 3);
			triT = LFTri.ar(modFreq);
			sinT = (triT * 1.5).tanh / 1.5.tanh; // analog-like shaped sine
			sawT = Saw.ar(modFreq);
			pwS = (pw + (A2K.kr(InFeedback.ar(pwIn, 1)) * pwAmt * 0.48)).clip(0.02, 0.98);
			sqT = Pulse.ar(modFreq, pwS);
			w = Array.fill(4, { arg i; (1 - (shp - i).abs).clip(0, 1) });
			blended = (sinT * w[0]) + (triT * w[1]) + (sawT * w[2]) + (sqT * w[3]);
			syncedSaw = SyncSaw.ar(In.ar(syncIn, 1).max(1), modFreq);
			sig = Select.ar(sync.clip(0, 1), [blended, syncedSaw]);
			keyg = gate * (1 - Trig1.kr(t_retrig, ControlDur.ir));
			egate = Select.kr(egP, [keyg, A2K.kr(InFeedback.ar(egIn, 1) * egAmt) > 0.1]);
			env = EnvGen.kr(Env.new([0, 1, sus.clip(0, 1), 0],
				[atk.max(0.002), dec.max(0.001), rel.max(0.003)], [-1, -4, -4], 2), egate);
			Out.ar(rawOut, sig);
			ReplaceOut.ar(envOut, max(In.ar(envOut, 1) * maxMode, K2A.ar(env)));
			ReplaceOut.ar(gateOut, max(In.ar(gateOut, 1) * maxMode, K2A.ar(gate > 0)));
			Out.ar(out, sig * env * level);
			// live values for the screen: pitch offset in semitones from
			// cables + vibrato (drift left out), shape, pulse width
			SendReply.kr(Impulse.kr(15), '/neutron_mod',
				[A2K.kr((In.ar(lfoIn, 1) * lfoToPitch) + (pitchCv * 12)), shp, pwS], modId);
		}).add;

		// noise: white noise always on the NOISE jack; pink noise into the mixer
		SynthDef(\neutron_noise, { arg out=0, whiteOut=0, level=0, gate=0;
			var env = EnvGen.kr(Env.asr(0.005, 1, 0.05), gate, doneAction: 0);
			Out.ar(whiteOut, WhiteNoise.ar(1));
			Out.ar(out, PinkNoise.ar(1) * Lag.kr(level, 0.05) * env);
		}).add;

		// VCF -> OVERDRIVE -> VCA -> DELAY, with ENV 2. each stage's input is
		// its normal (the previous stage, zero latency) unless patched.
		SynthDef(\neutron_fx, { arg mixIn=0, out=0, cutoff=1200, res=0.3, mode=0,
				drive=0, dtime=0.3, dfb=0.3, dmix=0, level=0.7, modDepth=0,
				fgate=0, fatk=0.01, fdec=0.2, fsus=0, frel=0.2, fenvAmt=0,
				keyTrackHz=261.6256, keyTrackAmt=0, tone=0.7, t_fretrig=0, dtype=1,
				vcf1Out=0, vcf2Out=0, odOut=0, vcaOut=0, outputOut=0, fenvOut=0,
				vcfIn=0, vcfAmt=0, vcfP=0, fmIn=0, fmAmt=0, resIn=0, resAmt=0,
				odIn=0, odAmt=0, odP=0, vcaIn=0, vcaAmt=0, vcaP=0,
				vcaCvIn=0, vcaCvAmt=0, vcaCvP=0, dlyIn=0, dlyAmt=0, dlyP=0,
				dtIn=0, dtAmt=0, eg2In=0, eg2Amt=0, eg2P=0;
			var rd = { arg b, a; InFeedback.ar(b, 1) * a };
			var sig, rq, lp, bp, hp, filt, filt2, driven, od, vcaSig, vca, dIn, dline,
				fbIn, mixed, fenv, modCutoff, toneHz, seed, resM, drv, dt, fb, fg,
				selfOsc, sing, bbdFc, fcIn, fcOut, wow, hiss, fbSig, dClean, dBBD, vcaGain;
			resM = (res + (A2K.kr(rd.(resIn, resAmt)) * 0.5)).clip(0, 1);
			// the "singing" only exists near maximum resonance: it fades in
			// from 0.9 to 1. (it used to leak in at ANY resonance, as a quiet
			// constant tone + hiss at the cutoff that played with no notes
			// and rang through the delay -- a bug.)
			sing = ((resM - 0.9) / 0.1).clip(0, 1).squared;
			seed = WhiteNoise.ar(1) * (sing * 0.03);
			sig = Select.ar(vcfP, [In.ar(mixIn, 1), rd.(vcfIn, vcfAmt)]);
			sig = (sig + seed).tanh; // analog-style input saturation
			fg = Select.kr(eg2P, [fgate * (1 - Trig1.kr(t_fretrig, ControlDur.ir)),
				A2K.kr(rd.(eg2In, eg2Amt)) > 0.1]);
			fenv = EnvGen.kr(Env.new([0, 1, fsus.clip(0, 1), 0],
				[fatk.max(0.002), fdec.max(0.001), frel.max(0.003)], [-1, -4, -4], 2), fg);
			Out.ar(fenvOut, K2A.ar(fenv));
			modCutoff = Lag.kr(cutoff, 0.02) + (fenv * fenvAmt);
			modCutoff = modCutoff * ((keyTrackHz / 261.6256) ** keyTrackAmt);
			modCutoff = modCutoff * (2 ** (rd.(fmIn, fmAmt) * modDepth));
			modCutoff = modCutoff.clip(20, 12000);
			rq = (1 - (resM * 0.98)).max(0.02);
			lp = RLPF.ar(sig, modCutoff, rq);
			hp = RHPF.ar(sig, modCutoff, rq);
			bp = BPF.ar(sig, modCutoff, rq);
			filt = Select.ar(mode.clip(0, 2), [lp, bp, hp]);
			filt2 = Select.ar(mode.clip(0, 2), [hp, sig - bp, lp]); // VCF 2: complementary
			selfOsc = SinOsc.ar(modCutoff) * (sing * 0.35); // sings at max resonance
			filt = filt + selfOsc;
			Out.ar(vcf1Out, filt);
			Out.ar(vcf2Out, filt2);
			// OVERDRIVE (sqrt-curved drive, then tone)
			od = Select.ar(odP, [filt, rd.(odIn, odAmt)]);
			drv = Lag.kr(drive.clip(0, 1), 0.02).sqrt;
			driven = (od * (1 + (drv * 9))).tanh;
			od = XFade2.ar(od, driven, (drv * 2) - 1);
			toneHz = (tone.clip(0, 1) * 14500) + 500;
			od = LPF.ar(od, toneHz);
			Out.ar(odOut, od);
			// VCA: normalled fully open (see header)
			vcaSig = Select.ar(vcaP, [od, rd.(vcaIn, vcaAmt)]);
			vcaGain = Select.ar(vcaCvP, [K2A.ar(1), rd.(vcaCvIn, vcaCvAmt).clip(0, 1)]);
			vca = vcaSig * vcaGain;
			Out.ar(vcaOut, vca);
			// DELAY: dtype 1 = BBD, 0 = clean
			dIn = Select.ar(dlyP, [vca, rd.(dlyIn, dlyAmt)]);
			dt = (Lag.kr(dtime.clip(0.01, 1.2), 0.05) * (2 ** (A2K.kr(rd.(dtIn, dtAmt)) * 2))).clip(0.01, 1.2);
			fb = Lag.kr(dfb.clip(0, 1), 0.02);
			bbdFc = ((4096 / (2 * dt)) * 0.5).clip(400, 9000);
			fcIn = Select.kr(dtype, [20000, bbdFc]);
			fcOut = bbdFc;
			wow = 1 + (dtype * ((LFNoise2.kr(0.7) * 0.002) + (SinOsc.kr(0.25) * 0.001)));
			hiss = WhiteNoise.ar(0.0015) * dtype;
			fbIn = LocalIn.ar(1);
			fbSig = fbIn * fb * 0.9;
			fbSig = Select.ar(dtype, [fbSig, (fbSig * 1.5).tanh / 1.5]);
			dline = DelayC.ar(LPF.ar(dIn + fbSig + hiss, fcIn), 1.4, (dt * wow).clip(0.005, 1.35));
			dClean = LPF.ar(dline, 3500);
			dBBD = HPF.ar(LPF.ar(LPF.ar(dline, fcOut), fcOut), 40);
			dline = Select.ar(dtype, [dClean, dBBD]);
			LocalOut.ar(dline);
			mixed = ((dIn * (1 - dmix)) + (dline * dmix.clip(0, 1))) * level;
			Out.ar(outputOut, mixed);
			SendReply.kr(Impulse.kr(15), '/neutron_mod', [A2K.kr(modCutoff), resM, dt, A2K.kr(vcaGain)], 9);
			Out.ar(out, Limiter.ar(mixed, 0.95) ! 2);
		}).add;

		context.server.sync;

		// node order follows the normal signal flow, so the normal path has no
		// extra latency: modulators, utilities, noise, osc1 (writes sync freq
		// and ENV 1 first), osc2, then the VCF/OD/VCA/DELAY chain.
		lfoSynth = Synth.new(\neutron_lfo, [\out, ob.(89), \uniOut, ob.(90)], context.xg);
		lfo2Synth = Synth.after(lfoSynth, \neutron_lfo2, [\out, ob.(100)]);
		utilSynth = Synth.after(lfo2Synth, \neutron_util, [\invOut, ob.(88),
			\mult1Out, ob.(92), \mult2Out, ob.(93), \att1Out, ob.(95), \att2Out, ob.(96),
			\slewOut, ob.(97), \sum1Out, ob.(98), \sum2Out, ob.(99), \shOut, ob.(91)]);
		noiseSynth = Synth.after(utilSynth, \neutron_noise, [\out, ob.(79), \whiteOut, ob.(85)]);
		osc1 = Synth.after(noiseSynth, \neutron_osc, [\out, ob.(79), \lfoIn, ob.(89),
			\syncOut, oscSyncBus.index, \syncIn, syncDummyBus.index,
			\rawOut, ob.(77), \envOut, ob.(86), \gateOut, ob.(94), \maxMode, 0]);
		osc2 = Synth.after(osc1, \neutron_osc, [\out, ob.(79), \lfoIn, ob.(89),
			\syncOut, syncDummyBus.index, \syncIn, oscSyncBus.index,
			\rawOut, ob.(78), \envOut, ob.(86), \gateOut, ob.(94), \maxMode, 1, \modId, 6]);
		fxSynth = Synth.after(osc2, \neutron_fx, [\mixIn, ob.(79), \out, context.out_b.index,
			\vcf1Out, ob.(80), \vcf2Out, ob.(81), \odOut, ob.(82), \vcaOut, ob.(83),
			\outputOut, ob.(84), \fenvOut, ob.(87)]);

		// input jacks 45-76 (index 0-31): [synths, bus arg, amount arg,
		// patched-flag arg (or nil), normal bus (or nil = silent)]
		inputTable = [
			[[osc1], \pIn, \pAmt, nil, nil],               // 45 OSC 1 pitch
			[[osc2], \pIn, \pAmt, nil, nil],               // 46 OSC 2 pitch
			[[osc1, osc2], \p12In, \p12Amt, nil, nil],     // 47 OSC 1+2 pitch
			[[utilSynth], \invIn, \invAmt, nil, nil],      // 48 INVERT IN
			[[osc1], \shIn, \shAmt, nil, nil],             // 49 SHAPE 1
			[[osc2], \shIn, \shAmt, nil, nil],             // 50 SHAPE 2
			[[osc1], \pwIn, \pwAmt, nil, nil],             // 51 PW 1
			[[osc2], \pwIn, \pwAmt, nil, nil],             // 52 PW 2
			[[fxSynth], \vcfIn, \vcfAmt, \vcfP, nil],      // 53 VCF IN (normal: OSC MIX)
			[[fxSynth], \fmIn, \fmAmt, nil, ob.(89)],      // 54 FREQ MOD (normal: LFO)
			[[fxSynth], \resIn, \resAmt, nil, nil],        // 55 RES
			[[fxSynth], \odIn, \odAmt, \odP, nil],         // 56 OD IN (normal: VCF 1)
			[[fxSynth], \vcaIn, \vcaAmt, \vcaP, nil],      // 57 VCA IN (normal: OVERDRIVE)
			[[fxSynth], \vcaCvIn, \vcaCvAmt, \vcaCvP, nil],// 58 VCA CV (normal: open)
			[[fxSynth], \dlyIn, \dlyAmt, \dlyP, nil],      // 59 DELAY IN (normal: VCA)
			[[fxSynth], \dtIn, \dtAmt, nil, nil],          // 60 DELAY TIME
			[[osc1, osc2], \egIn, \egAmt, \egP, nil],      // 61 E.GATE 1 (normal: keys)
			[[fxSynth], \eg2In, \eg2Amt, \eg2P, nil],      // 62 E.GATE 2 (normal: keys)
			[[utilSynth], \shSrcIn, \shSrcAmt, nil, ob.(85)], // 63 S&H IN (normal: NOISE)
			[[utilSynth], \shClkIn, \shClkAmt, \shClkP, nil], // 64 S&H CLOCK (normal: rate)
			[[lfoSynth], \rateIn, \rateAmt, nil, nil],     // 65 LFO RATE
			[[lfoSynth], \shapeIn, \shapeAmt, nil, nil],   // 66 LFO SHAPE
			[[lfoSynth], \trigIn, \trigAmt, nil, nil],     // 67 LFO TRIG
			[[utilSynth], \multIn, \multAmt, nil, nil],    // 68 MULT
			[[utilSynth], \att1In, \att1Amt, nil, nil],    // 69 ATT1 IN
			[[utilSynth], \att1CvIn, \att1CvAmt, nil, nil],// 70 ATT1 CV
			[[utilSynth], \att2In, \att2Amt, nil, nil],    // 71 ATT2 IN
			[[utilSynth], \slewIn, \slewAmt, nil, nil],    // 72 SLEW IN
			[[utilSynth], \s1aIn, \s1aAmt, nil, nil],      // 73 SUM1 A
			[[utilSynth], \s1bIn, \s1bAmt, nil, nil],      // 74 SUM1 B
			[[utilSynth], \s2aIn, \s2aAmt, nil, nil],      // 75 SUM2 A
			[[utilSynth], \s2bIn, \s2bAmt, nil, nil]       // 76 SUM2 B
		];
		32.do({ arg i; this.setJack(i, -1, 1) }); // every input to its normal

		// jack(input 0-31, output 0-23 or -1 to unplug, amount)
		this.addCommand("jack", "iif", { arg msg;
			var i = msg[1].asInteger, o = msg[2].asInteger;
			if((i >= 0) && (i < 32) && (o < 24), { this.setJack(i, o, msg[3]) });
		});
		this.addCommand("jackClear", "i", { arg msg;
			32.do({ arg i; this.setJack(i, -1, 1) });
		});

		this.addCommand("noteOn", "if", { arg msg;
			var voice = msg[1].asInteger;
			if((voice == 1) || (voice == 2), { tokens[voice] = tokens[voice] + 1 });
			if(voice == 1, { osc1.set(\freq, msg[2], \gate, 1) });
			if(voice == 2, { osc2.set(\freq, msg[2], \gate, 1) });
		});
		this.addCommand("noteOff", "i", { arg msg;
			var voice = msg[1].asInteger;
			if((voice == 1) || (voice == 2), { tokens[voice] = tokens[voice] + 1 });
			if(voice == 1, { osc1.set(\gate, 0) });
			if(voice == 2, { osc2.set(\gate, 0) });
		});
		this.addCommand("retrig", "i", { arg msg;
			var voice = msg[1].asInteger;
			if(voice == 1, { osc1.set(\t_retrig, 1) });
			if(voice == 2, { osc2.set(\t_retrig, 1) });
			fxSynth.set(\t_fretrig, 1);
		});
		// FULL retrig: 6 ms forced fade, then the attack restarts from zero.
		// tokens stop a key released inside that window from reopening.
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

		this.addCommand("oscShape", "if", { arg msg;
			if(msg[1].asInteger == 1, { osc1.set(\shape, msg[2]) });
			if(msg[1].asInteger == 2, { osc2.set(\shape, msg[2]) });
		});
		this.addCommand("oscLevel", "if", { arg msg;
			if(msg[1].asInteger == 1, { osc1.set(\level, msg[2]) });
			if(msg[1].asInteger == 2, { osc2.set(\level, msg[2]) });
		});
		this.addCommand("oscPw", "if", { arg msg;
			if(msg[1].asInteger == 1, { osc1.set(\pw, msg[2]) });
			if(msg[1].asInteger == 2, { osc2.set(\pw, msg[2]) });
		});
		this.addCommand("oscDrift", "f", { arg msg; osc1.set(\drift, msg[1]); osc2.set(\drift, msg[1]); });
		this.addCommand("oscSync", "i", { arg msg; osc2.set(\sync, msg[1]); });
		this.addCommand("glide", "f", { arg msg; osc1.set(\hzLag, msg[1]); osc2.set(\hzLag, msg[1]); });
		this.addCommand("noiseLevel", "f", { arg msg; noiseSynth.set(\level, msg[1]); });
		this.addCommand("noiseGate", "i", { arg msg; noiseSynth.set(\gate, msg[1]); });

		this.addCommand("cutoff", "f", { arg msg; fxSynth.set(\cutoff, msg[1]); });
		this.addCommand("resonance", "f", { arg msg; fxSynth.set(\res, msg[1]); });
		this.addCommand("filterMode", "i", { arg msg; fxSynth.set(\mode, msg[1]); });
		this.addCommand("modDepth", "f", { arg msg; fxSynth.set(\modDepth, msg[1]); });
		this.addCommand("drive", "f", { arg msg; fxSynth.set(\drive, msg[1]); });
		this.addCommand("driveTone", "f", { arg msg; fxSynth.set(\tone, msg[1]); });
		this.addCommand("delayTime", "f", { arg msg; fxSynth.set(\dtime, msg[1]); });
		this.addCommand("delayFeedback", "f", { arg msg; fxSynth.set(\dfb, msg[1]); });
		this.addCommand("delayMix", "f", { arg msg; fxSynth.set(\dmix, msg[1]); });
		this.addCommand("delayType", "i", { arg msg; fxSynth.set(\dtype, msg[1]); });
		this.addCommand("outputLevel", "f", { arg msg; fxSynth.set(\level, msg[1]); });
		this.addCommand("filterKeyTrackHz", "f", { arg msg; fxSynth.set(\keyTrackHz, msg[1]); });
		this.addCommand("filterKeyTrackAmount", "f", { arg msg; fxSynth.set(\keyTrackAmt, msg[1]); });

		this.addCommand("ampAttack", "f", { arg msg; osc1.set(\atk, msg[1]); osc2.set(\atk, msg[1]); });
		this.addCommand("ampDecay", "f", { arg msg; osc1.set(\dec, msg[1]); osc2.set(\dec, msg[1]); });
		this.addCommand("ampSustain", "f", { arg msg; osc1.set(\sus, msg[1]); osc2.set(\sus, msg[1]); });
		this.addCommand("ampRelease", "f", { arg msg; osc1.set(\rel, msg[1]); osc2.set(\rel, msg[1]); });
		this.addCommand("filterEnvGate", "i", { arg msg;
			tokens[0] = tokens[0] + 1;
			fxSynth.set(\fgate, msg[1]);
		});
		this.addCommand("filterAttack", "f", { arg msg; fxSynth.set(\fatk, msg[1]); });
		this.addCommand("filterDecay", "f", { arg msg; fxSynth.set(\fdec, msg[1]); });
		this.addCommand("filterSustain", "f", { arg msg; fxSynth.set(\fsus, msg[1]); });
		this.addCommand("filterRelease", "f", { arg msg; fxSynth.set(\frel, msg[1]); });
		this.addCommand("filterEnvAmount", "f", { arg msg; fxSynth.set(\fenvAmt, msg[1]); });

		this.addCommand("lfoRate", "f", { arg msg; lfoSynth.set(\rate, msg[1]); });
		this.addCommand("lfoShape", "f", { arg msg; lfoSynth.set(\shape, msg[1]); });
		this.addCommand("lfoToPitch", "f", { arg msg; osc1.set(\lfoToPitch, msg[1]); osc2.set(\lfoToPitch, msg[1]); });
		this.addCommand("lfo2Rate", "f", { arg msg; lfo2Synth.set(\rate, msg[1]); });
		this.addCommand("lfo2Shape", "f", { arg msg; lfo2Synth.set(\shape, msg[1]); });
		this.addCommand("lfoReset", "i", { arg msg;
			if(msg[1].asInteger == 1, { lfoSynth.set(\t_reset, 1) });
			if(msg[1].asInteger == 2, { lfo2Synth.set(\t_reset, 1) });
		});

		this.addCommand("att1", "f", { arg msg; utilSynth.set(\att1, msg[1]); });
		this.addCommand("att2", "f", { arg msg; utilSynth.set(\att2, msg[1]); });
		this.addCommand("slewTime", "f", { arg msg; utilSynth.set(\slewTime, msg[1]); });
		this.addCommand("shRate", "f", { arg msg; utilSynth.set(\shRate, msg[1]); });
		this.addCommand("shGlide", "f", { arg msg; utilSynth.set(\shGlide, msg[1]); });

		this.addPoll(\neutron_cpu, { context.server.avgCPU ? 0 });

		// live modulated values (15 per second from the synths), one poll
		// each; the script only starts the ones it is showing
		modVals = Array.fill(13, 0);
		modFunc = OSCFunc({ arg msg;
			var base = msg[2].asInteger;
			msg[3..].do({ arg v, k; if((base + k) < 13, { modVals[base + k] = v }) });
		}, '/neutron_mod');
		[\neutron_mod_lrate, \neutron_mod_lshape, \neutron_mod_att1,
			\neutron_mod_pitch1, \neutron_mod_shape1, \neutron_mod_pw1,
			\neutron_mod_pitch2, \neutron_mod_shape2, \neutron_mod_pw2,
			\neutron_mod_cutoff, \neutron_mod_res, \neutron_mod_dtime, \neutron_mod_vca
		].do({ arg name, i; this.addPoll(name, { modVals[i] }) });
		postln("Neutron engine v2: ready");
	}

	// point input i (0-31) at output o (0-23) with an amount, or (o < 0)
	// back at its normal / silence
	setJack { arg i, o, amt;
		var e = inputTable[i];
		var bus, a, p;
		if(o < 0, {
			bus = e[4] ? zeroBus.index; a = 1; p = 0;
		}, {
			bus = outBus.index + o; a = amt; p = 1;
		});
		e[0].do({ arg syn;
			syn.set(e[1], bus, e[2], a);
			if(e[3].notNil, { syn.set(e[3], p) });
		});
	}

	free {
		if(modFunc.notNil, { modFunc.free });
		[lfoSynth, lfo2Synth, utilSynth, noiseSynth, osc1, osc2, fxSynth].do({ arg x; x.free });
		[outBus, zeroBus, oscSyncBus, syncDummyBus].do({ arg b; b.free });
	}
}
