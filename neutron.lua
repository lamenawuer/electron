-- neutron: Behringer Neutron-inspired paraphonic synth
-- v0.9 -- osc + filter + fx + amp/filter ADSR + LFO + UNISON/PARA toggle,
-- PWM, hard sync, filter key tracking, drive tone. no virtual patching yet.
--
-- (hold K1 and press K2 on the norns itself for the full on-board manual;
-- it stays open until you press K2 again)
--
-- NOTE on col 16, row 6 vs row 7: row 6 is HOLD (it already did something --
-- this used to be mixed up with row 7, which is the one that was actually
-- free). The new UNISON/PARA toggle below lives on row 7, not row 6.
--
-- two keyboard modes, switched with col 16 row 7:
--   PARA (default, unchanged from before): row 7 always plays oscillator 1,
--     row 8 always plays oscillator 2, fully independently. Strike both rows
--     at once and both oscillators sound together, each at its own note.
--   UNISON: either row plays BOTH oscillators at once, at the same key --
--     each oscillator still applies its OWN octave setting, so e.g. setting
--     osc2's octave +1 gives a classic stacked-octave unison tone. This is
--     closer to the real hardware's normal (non-paraphonic) playing mode.
-- switching modes always panics (clears any currently-sounding notes) so
-- there's no stuck-note state crossing the switch.
--
-- each oscillator has its own octave (col 16 buttons, remembered and shown
-- on screen). the OSC page's "osc balance" mixes their relative levels. the
-- OSC page's "root" transposes BOTH keyboards together (default C), also
-- shown on screen. the filter's cutoff also key-tracks automatically off of
-- whichever note was most recently played (OSC/FILTER page "key track"
-- controls how much).
--
-- grid (16x8) -- deliberately minimal, the rest of the grid is reserved for
-- a future virtual patch bay and is left dark for now:
--   row 7, cols 1-15 : keyboard for oscillator 1 (PARA) / either osc (UNISON)
--   row 8, cols 1-15 : keyboard for oscillator 2 (PARA) / either osc (UNISON)
--              (within a row, the root pitch class is lit bright, the fifth
--              lit at medium brightness, everything else dim -- so you can
--              navigate by landmark without perfect pitch)
--   col 16, row 1 : oscillator 1 octave up
--   col 16, row 2 : oscillator 1 octave down
--   col 16, row 3 : oscillator 2 octave up
--   col 16, row 4 : oscillator 2 octave down
--   col 16, row 5 : panic (all notes off)
--   col 16, row 6 : HOLD -- latch notes as drones instead of needing to hold a key
--   col 16, row 7 : toggle UNISON / PARA (see above)
--   col 16, row 8 : unused for now
--   rows 1-6, cols 1-15 : unused for now (reserved for virtual patching)
--
-- ALL parameter editing happens on the norns screen + encoders, not the
-- grid -- the top of the screen is a tab bar across six pages:
--   OSC | FILTER | FX | AMP ENV | FLT ENV | LFO
-- a page with more parameters than fit on screen scrolls automatically as
-- you move focus with E2, with a small "i/N" counter top-right as a reminder
-- there's more below.
--
-- E1 : change page (tab bar above)
-- E2 : move focus between the current page's parameters (scrolls if needed)
-- E3 : fine-adjust the focused parameter
--
-- K2 : panic (all notes off) -- same as col 16, row 5
-- K3 : toggle HOLD (drone latch) -- same as col 16, row 6
-- hold K1 + press K2 : open the on-board manual (stays open; E2 scrolls,
--                      E3 jumps a page, K2 closes it)

engine.name = 'Neutron'

local g = grid.connect()

local PAGES = { "OSC", "FILTER", "FX", "AMP ENV", "FLT ENV", "LFO" }
local PAGE_TABS = { "OSC", "FLT", "FX", "AENV", "FENV", "LFO" }

-- help text: short phrases, each wrapped to fit the actual screen width at
-- display time via screen.text_extents (measured, not guessed) -- see
-- rebuild_help_lines. Previous versions hard-coded line breaks by guessing
-- character counts, which is exactly what produced the unreadable/clipped
-- screen in the first place (twice: once by overflowing the bottom edge,
-- then by overflowing the right edge). Measuring removes the guessing.
-- an empty string "" is a blank spacer line between sections.
local HELP_TEXT = {
  "E2 scroll, E3 jump a page, K2 close.",
  "",
  "== GRID ==",
  "Row 7: oscillator 1 keyboard.",
  "Row 8: oscillator 2 keyboard.",
  "Brightest keys are the root note, medium keys the fifth.",
  "Column 16, top to bottom:",
  "1: osc1 octave up",
  "2: osc1 octave down",
  "3: osc2 octave up",
  "4: osc2 octave down",
  "5: panic, all notes off",
  "6: HOLD, latch notes as drones",
  "7: UNI / PARA mode",
  "Rows 1-6 are reserved for patching later.",
  "",
  "== MODES ==",
  "PARA (default): each row plays only its own oscillator. Press a key on both rows for two notes at once.",
  "UNI: either row plays BOTH oscillators on the same key, each at its own octave. Set osc2 one octave up for a fat stacked sound.",
  "Switching mode stops all notes.",
  "HOLD: keys stay on after release. Press the same key again to stop it.",
  "Changing an octave or the root while notes sound (held or latched) retunes them in place, so you can move a drone around without restarting it.",
  "",
  "== CONTROLS ==",
  "E1: change page",
  "E2: select parameter",
  "E3: change value",
  "K2: panic",
  "K3: HOLD on/off",
  "K1+K2: open this manual",
  "Top line: page tabs. Second line: root note, octave of osc 1 and 2, HLD if hold is on, and the mode (UNI or PARA).",
  "",
  "== OSC PAGE ==",
  "root: transposes both keyboards (default C).",
  "osc1/osc2 shape: morphs sine, triangle, saw, square.",
  "osc balance: left is only osc1, right is only osc2, center is both equally.",
  "osc1/osc2 pw: pulse width, only audible on the square shape.",
  "osc2 sync: osc2 restarts its wave every cycle of osc1, so it takes osc1's PITCH, and osc2's own note only changes its TIMBRE (bright, tearing). This is one oscillator's sound, not two voices. Unlike UNI, which layers two independent oscillators on one key.",
  "drift: slow analog-style pitch wander in cents. 0 is perfectly stable.",
  "noise: noise level.",
  "glide: time to slide between notes.",
  "",
  "== FILTER PAGE ==",
  "cutoff: filter frequency.",
  "resonance: emphasis at cutoff. Near maximum the filter sings on its own, even with no note playing.",
  "mode: lowpass, bandpass or highpass.",
  "key track: cutoff follows the note you play. 0 is off, 1 is full.",
  "",
  "== FX PAGE ==",
  "drive: overdrive.",
  "tone: darkens or brightens the drive.",
  "delay time, delay fb (feedback), delay mix.",
  "output: master volume.",
  "",
  "== ENVELOPES ==",
  "AENV: volume envelope.",
  "FENV: filter envelope. Env amount can be negative to sweep the filter down.",
  "Both have attack, decay, sustain and release.",
  "",
  "== LFO PAGE ==",
  "rate: up to audio rate.",
  "shape: sine, triangle, saw, square, ramp.",
  "> pitch: vibrato depth in semitones.",
  "> cutoff: filter wobble depth.",
}
local HELP_MAX_WIDTH = 124 -- screen is 128px wide, small margin each side
-- the top line of the manual screen is a fixed title bar (title + position),
-- so text never collides with it; 7 text lines fit below it.
local HELP_VISIBLE_LINES = 7
local help_lines_wrapped = { "" } -- rebuilt for real in init()
local help_scroll = 0

local page = 1
local focus_key = nil -- name of the parameter E3 currently fine-adjusts

-- independent octave shift per oscillator (voice 1 = osc1, voice 2 = osc2)
local octave = { 0, 0 }
local hold = false -- drone/latch mode
-- defined in the keyboard section; declared here so set_root can use it
local retune_sounding

-- manual: hold K1 and press K2 to open it. It then STAYS open with both
-- hands free (so E2/E3 can scroll it) until K2 is pressed again.
local k1_down = false
local help_visible = false

------------------------------------------------------------ parameter metadata

local PARAMS = {
  root        = { label = "root",        lo = 0,     hi = 11,
                  zones = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" } },
  osc1_shape  = { label = "osc1 shape",  lo = 0,     hi = 3 },
  osc2_shape  = { label = "osc2 shape",  lo = 0,     hi = 3 },
  osc_balance = { label = "osc balance", lo = 0,     hi = 1 },
  osc1_pw     = { label = "osc1 pw",     lo = 0.02,  hi = 0.98 },
  osc2_pw     = { label = "osc2 pw",     lo = 0.02,  hi = 0.98 },
  osc2_sync   = { label = "osc2 sync",   lo = 0,     hi = 1,     zones = { "OFF", "ON" } },
  drift       = { label = "drift",       lo = 0,     hi = 10,    unit = "ct" },
  noise_level = { label = "noise",       lo = 0,     hi = 1 },
  glide       = { label = "glide",       lo = 0,     hi = 2,     unit = "s" },

  cutoff      = { label = "cutoff",      lo = 20,    hi = 12000, unit = "hz", scale = "log" },
  resonance   = { label = "resonance",   lo = 0,     hi = 1 },
  filter_mode = { label = "mode",        lo = 0,     hi = 2,     zones = { "LP", "BP", "HP" } },
  key_track_amt={ label = "key track",   lo = 0,     hi = 1 },

  drive       = { label = "drive",       lo = 0,     hi = 1 },
  drive_tone  = { label = "tone",        lo = 0,     hi = 1 },
  delay_time  = { label = "delay time",  lo = 0.01,  hi = 1.2,   unit = "s" },
  delay_fb    = { label = "delay fb",    lo = 0,     hi = 1 },
  delay_mix   = { label = "delay mix",   lo = 0,     hi = 1 },
  output_level= { label = "output",      lo = 0,     hi = 1 },

  amp_attack  = { label = "attack",      lo = 0.001, hi = 2,     unit = "s" },
  amp_decay   = { label = "decay",       lo = 0.001, hi = 2,     unit = "s" },
  amp_sustain = { label = "sustain",     lo = 0,     hi = 1 },
  amp_release = { label = "release",     lo = 0.001, hi = 4,     unit = "s" },

  filt_attack = { label = "attack",      lo = 0.001, hi = 2,     unit = "s" },
  filt_decay  = { label = "decay",       lo = 0.001, hi = 2,     unit = "s" },
  filt_sustain= { label = "sustain",     lo = 0,     hi = 1 },
  filt_release= { label = "release",     lo = 0.001, hi = 4,     unit = "s" },
  filt_env_amt= { label = "env amount",  lo = -8000, hi = 8000,  unit = "hz" },

  lfo_rate    = { label = "rate",        lo = 0.05,  hi = 3000,  unit = "hz", scale = "log" },
  lfo_shape   = { label = "shape",       lo = 0,     hi = 4,     zones = { "SIN", "TRI", "SAW", "SQR", "RMP" } },
  lfo_to_pitch= { label = "> pitch",     lo = 0,     hi = 12,    unit = "st" },
  lfo_to_cutoff={ label = "> cutoff",    lo = 0,     hi = 8000,  unit = "hz" },
}

-- which params show up on each page, in order -- this list is the only
-- thing driving both the encoder focus cycle and the on-screen list, since
-- parameters are not laid out on the grid at all.
local PAGE_PARAMS = {
  { "root", "osc1_shape", "osc2_shape", "osc_balance", "osc1_pw", "osc2_pw",
    "osc2_sync", "drift", "noise_level", "glide" },
  { "cutoff", "resonance", "filter_mode", "key_track_amt" },
  { "drive", "drive_tone", "delay_time", "delay_fb", "delay_mix", "output_level" },
  { "amp_attack", "amp_decay", "amp_sustain", "amp_release" },
  { "filt_attack", "filt_decay", "filt_sustain", "filt_release", "filt_env_amt" },
  { "lfo_rate", "lfo_shape", "lfo_to_pitch", "lfo_to_cutoff" },
}

local function page_focus_list(p) return PAGE_PARAMS[p] end

-- current values (osc1_level/osc2_level are derived from osc_balance, see below).
-- LFO depths and filter-env amount default to 0 (off) so plugging in these
-- features doesn't change how anything already sounded.
local val = {
  root = 0, -- 0 = C. transposes both oscillators' keyboards together.
  osc1_shape = 0, osc2_shape = 2,
  osc1_level = 0.6, osc2_level = 0.6, osc_balance = 0.5,
  osc1_pw = 0.5, osc2_pw = 0.5, osc2_sync = 0,
  drift = 3, -- cents of slow analog-style pitch wander; 0 = perfectly stable
  noise_level = 0, glide = 0,

  cutoff = 1500, resonance = 0.2, filter_mode = 0, key_track_amt = 0,

  drive = 0, drive_tone = 0.7, delay_time = 0.3, delay_fb = 0.2, delay_mix = 0, output_level = 0.7,

  amp_attack = 0.01, amp_decay = 0.15, amp_sustain = 0.8, amp_release = 0.2,

  filt_attack = 0.01, filt_decay = 0.2, filt_sustain = 0, filt_release = 0.2, filt_env_amt = 0,

  lfo_rate = 2, lfo_shape = 0, lfo_to_pitch = 0, lfo_to_cutoff = 0,
}

------------------------------------------------------------ setters (val -> engine)

-- purely a Lua-side offset applied in key_to_note -- no engine command of
-- its own, same pattern as the per-oscillator octave below.
-- changing root retunes any note that's currently sounding (held or
-- latched with HOLD), so you can transpose a drone in place.
local function set_root(v)
  val.root = v
  if retune_sounding then retune_sounding() end
end

local function set_osc1_shape(v) val.osc1_shape = v; engine.oscShape(1, v) end
local function set_osc2_shape(v) val.osc2_shape = v; engine.oscShape(2, v) end

-- single balance control instead of two independent level sliders:
-- 0 = only osc1, 1 = only osc2, 0.5 = equal (equal-power crossfade, so the
-- center isn't quieter than the extremes). this is how you mix the two
-- oscillators' relative levels once both are sounding.
local function set_osc_balance(v)
  val.osc_balance = v
  val.osc1_level = math.cos(v * math.pi / 2)
  val.osc2_level = math.sin(v * math.pi / 2)
  engine.oscLevel(1, val.osc1_level)
  engine.oscLevel(2, val.osc2_level)
end

local function set_osc1_pw(v) val.osc1_pw = v; engine.oscPw(1, v) end
local function set_osc2_pw(v) val.osc2_pw = v; engine.oscPw(2, v) end
-- hard sync only ever applies to osc2 (locked to osc1), matching the engine.
local function set_osc2_sync(v) val.osc2_sync = v; engine.oscSync(v) end
local function set_drift(v) val.drift = v; engine.oscDrift(v) end

local function set_noise_level(v) val.noise_level = v; engine.noiseLevel(v) end
local function set_glide(v) val.glide = v; engine.glide(v) end
local function set_cutoff(v) val.cutoff = v; engine.cutoff(v) end
local function set_resonance(v) val.resonance = v; engine.resonance(v) end
local function set_filter_mode(v) val.filter_mode = v; engine.filterMode(v) end
-- how much the filter cutoff follows the pitch of whichever note was most
-- recently played (see note_on_voice, which sends the actual hz on every
-- note) -- 0 = no tracking, 1 = full 1:1 tracking.
local function set_key_track_amt(v) val.key_track_amt = v; engine.filterKeyTrackAmount(v) end
local function set_drive(v) val.drive = v; engine.drive(v) end
local function set_drive_tone(v) val.drive_tone = v; engine.driveTone(v) end
local function set_delay_time(v) val.delay_time = v; engine.delayTime(v) end
local function set_delay_fb(v) val.delay_fb = v; engine.delayFeedback(v) end
local function set_delay_mix(v) val.delay_mix = v; engine.delayMix(v) end
local function set_output_level(v) val.output_level = v; engine.outputLevel(v) end

local function set_amp_attack(v) val.amp_attack = v; engine.ampAttack(v) end
local function set_amp_decay(v) val.amp_decay = v; engine.ampDecay(v) end
local function set_amp_sustain(v) val.amp_sustain = v; engine.ampSustain(v) end
local function set_amp_release(v) val.amp_release = v; engine.ampRelease(v) end

local function set_filt_attack(v) val.filt_attack = v; engine.filterAttack(v) end
local function set_filt_decay(v) val.filt_decay = v; engine.filterDecay(v) end
local function set_filt_sustain(v) val.filt_sustain = v; engine.filterSustain(v) end
local function set_filt_release(v) val.filt_release = v; engine.filterRelease(v) end
local function set_filt_env_amt(v) val.filt_env_amt = v; engine.filterEnvAmount(v) end

local function set_lfo_rate(v) val.lfo_rate = v; engine.lfoRate(v) end
local function set_lfo_shape(v) val.lfo_shape = v; engine.lfoShape(v) end
local function set_lfo_to_pitch(v) val.lfo_to_pitch = v; engine.lfoToPitch(v) end
local function set_lfo_to_cutoff(v) val.lfo_to_cutoff = v; engine.lfoToCutoff(v) end

local SET = {
  root = set_root,
  osc1_shape = set_osc1_shape, osc2_shape = set_osc2_shape,
  osc_balance = set_osc_balance,
  osc1_pw = set_osc1_pw, osc2_pw = set_osc2_pw, osc2_sync = set_osc2_sync,
  drift = set_drift,
  noise_level = set_noise_level, glide = set_glide,
  cutoff = set_cutoff, resonance = set_resonance, filter_mode = set_filter_mode,
  key_track_amt = set_key_track_amt,
  drive = set_drive, drive_tone = set_drive_tone,
  delay_time = set_delay_time, delay_fb = set_delay_fb,
  delay_mix = set_delay_mix, output_level = set_output_level,
  amp_attack = set_amp_attack, amp_decay = set_amp_decay,
  amp_sustain = set_amp_sustain, amp_release = set_amp_release,
  filt_attack = set_filt_attack, filt_decay = set_filt_decay,
  filt_sustain = set_filt_sustain, filt_release = set_filt_release,
  filt_env_amt = set_filt_env_amt,
  lfo_rate = set_lfo_rate, lfo_shape = set_lfo_shape,
  lfo_to_pitch = set_lfo_to_pitch, lfo_to_cutoff = set_lfo_to_cutoff,
}

local function set_param(key, v)
  local p = PARAMS[key]
  if p.zones then
    v = util.clamp(util.round(v), 0, #p.zones - 1)
  else
    v = util.clamp(v, p.lo, p.hi)
  end
  SET[key](v)
end

local function push_all_params()
  for key, _ in pairs(PARAMS) do
    set_param(key, val[key])
  end
end

------------------------------------------------------------ value <-> normalized position
-- (still used by the encoder's fine-adjust, even though the grid no longer
-- has pads/strips to drive this)

local function frac_from_value(key, v)
  local p = PARAMS[key]
  if p.scale == "log" then
    local function L(n) return math.log(n) end
    return (L(v) - L(p.lo)) / (L(p.hi) - L(p.lo))
  end
  return (v - p.lo) / (p.hi - p.lo)
end

local function value_from_frac(key, f)
  local p = PARAMS[key]
  f = util.clamp(f, 0, 1)
  if p.scale == "log" then
    local function L(n) return math.log(n) end
    return math.exp(L(p.lo) + f * (L(p.hi) - L(p.lo)))
  end
  return p.lo + f * (p.hi - p.lo)
end

------------------------------------------------------------ note helpers

local function note_to_hz(note)
  return 440 * (2 ^ ((note - 69) / 12))
end

-- each oscillator uses its OWN octave shift, plus a shared "root" transpose
-- (default C) that shifts both keyboards together. column position maps to
-- pitch class identically on both rows -- only the octave differs -- so the
-- two keyboards always line up visually even when their octaves differ.
local function key_to_note(x, voice)
  return 36 + val.root + (octave[voice] * 12) + (x - 1)
end

------------------------------------------------------------ animation (breathing dot + hold blink + noise/filter-env gate)
-- driven by a metro that only runs while at least one oscillator is
-- sounding, so it costs nothing when the synth is idle.

local anim = { on = false, phase = 0 }
local anim_metro = nil
local grid_redraw -- forward declaration; defined in the grid section below

------------------------------------------------------------ keyboard: PARA or UNISON
-- PARA (default): row 7 always drives oscillator 1 (voice 1), row 8 always
-- drives oscillator 2 (voice 2), fully independently -- each row remembers
-- which column it's currently sounding, for correct release matching and
-- HOLD latching, same as a simple monophonic keyboard would.
-- UNISON: either row drives BOTH oscillators at the same key (each still
-- applying its own octave) -- a single shared "currently sounding" column
-- is tracked instead of one per row, since the two rows are equivalent in
-- this mode. Toggling between modes always panics first (see grid_key),
-- so there's never a stuck note left over from the other mode's state.

local ROW_VOICE = { [7] = 1, [8] = 2 }
local row_held_x = { [7] = nil, [8] = nil } -- column currently sounding per row (PARA)
local unison = false
local unison_held_x = nil -- column currently sounding, shared across rows (UNISON)

local function any_voice_active()
  if unison then
    return unison_held_x ~= nil
  end
  return row_held_x[7] ~= nil or row_held_x[8] ~= nil
end

local function note_on_voice(voice, note)
  -- NOTE: no velocity/level argument here on purpose -- level is governed
  -- exclusively by oscLevel/osc_balance. See the engine file header for why.
  local hz = note_to_hz(note)
  engine.noteOn(voice, hz)
  -- filter key tracking follows whichever note was most recently played,
  -- regardless of which voice -- see engine file header.
  engine.filterKeyTrackHz(hz)
  ensure_anim()
end

local function note_off_voice(voice)
  engine.noteOff(voice)
  ensure_anim()
end

function ensure_anim()
  local active = any_voice_active()
  if active and not anim.on then
    anim.on = true
    engine.noiseGate(1)
    engine.filterEnvGate(1)
    if not anim_metro then
      anim_metro = metro.init(function()
        anim.phase = (anim.phase + 1) % 100
        grid_redraw()
        redraw()
      end, 0.08, -1)
    end
    anim_metro:start()
  elseif (not active) and anim.on then
    anim.on = false
    engine.noiseGate(0)
    engine.filterEnvGate(0)
    if anim_metro then anim_metro:stop() end
    grid_redraw()
    redraw()
  end
end

-- UNISON press/release: a single shared column drives both oscillators,
-- regardless of which row was struck (the two rows are equivalent here).
local function unison_press(x)
  if hold and unison_held_x == x then
    unison_held_x = nil
    note_off_voice(1)
    note_off_voice(2)
    return
  end
  unison_held_x = x
  note_on_voice(1, key_to_note(x, 1))
  note_on_voice(2, key_to_note(x, 2))
end

local function unison_release(x)
  if hold then return end
  if unison_held_x == x then
    unison_held_x = nil
    note_off_voice(1)
    note_off_voice(2)
  end
end

-- z==1 (press): if HOLD is on and this exact key is already latched on this
-- row, toggle it off; otherwise (re)trigger this row's oscillator at the
-- new note -- pressing a different key on the same row while one is already
-- held simply retunes that row's single voice (standard monophonic
-- behavior), it does not add a second note on the same oscillator.
local function row_press(row, x)
  if unison then unison_press(x); return end
  local voice = ROW_VOICE[row]
  if hold and row_held_x[row] == x then
    row_held_x[row] = nil
    note_off_voice(voice)
    return
  end
  row_held_x[row] = x
  note_on_voice(voice, key_to_note(x, voice))
end

-- z==0 (release): in HOLD mode this does nothing -- only a second press on
-- the same key toggles it off. if a different key on the row is now held
-- (fingers rolled from one key to another without lifting), releasing the
-- OLD key must not cut off the newer note, so this only acts when the
-- released column still matches what's currently remembered for that row.
local function row_release(row, x)
  if unison then unison_release(x); return end
  if hold then return end
  if row_held_x[row] == x then
    row_held_x[row] = nil
    note_off_voice(ROW_VOICE[row])
  end
end

-- re-send the pitch of every note currently sounding, after an octave or
-- root change. noteOn only sets freq + gate, and setting gate to 1 while
-- it's already 1 does NOT retrigger the envelopes -- so the note keeps
-- sustaining and just moves to the new pitch (with glide, if set).
retune_sounding = function()
  if unison then
    if unison_held_x then
      note_on_voice(1, key_to_note(unison_held_x, 1))
      note_on_voice(2, key_to_note(unison_held_x, 2))
    end
  else
    for row = 7, 8 do
      local x = row_held_x[row]
      if x then note_on_voice(ROW_VOICE[row], key_to_note(x, ROW_VOICE[row])) end
    end
  end
end

local function panic()
  row_held_x = { [7] = nil, [8] = nil }
  unison_held_x = nil
  engine.noteOff(1)
  engine.noteOff(2)
  ensure_anim()
end

------------------------------------------------------------ help text wrapping (measured, not guessed)

-- greedily packs words onto a line as long as the MEASURED pixel width
-- (via screen.text_extents) stays under max_width, matching whatever font
-- is actually active -- this is what makes the help screen immune to any
-- particular guess about character width being wrong.
local function wrap_text_line(text, max_width)
  local out = {}
  local cur = ""
  for word in text:gmatch("%S+") do
    local candidate = (cur == "") and word or (cur .. " " .. word)
    if screen.text_extents(candidate) <= max_width then
      cur = candidate
    else
      if cur ~= "" then table.insert(out, cur) end
      cur = word
    end
  end
  if cur ~= "" then table.insert(out, cur) end
  return out
end

local function rebuild_help_lines()
  local ok = pcall(function()
    local lines = {}
    for _, paragraph in ipairs(HELP_TEXT) do
      if paragraph == "" then
        table.insert(lines, "") -- section spacer
      else
        for _, l in ipairs(wrap_text_line(paragraph, HELP_MAX_WIDTH)) do
          table.insert(lines, l)
        end
      end
    end
    help_lines_wrapped = lines
  end)
  if not ok then
    -- fallback if text_extents isn't available for some reason -- a crude
    -- fixed-width wrap is still far more readable than a crash or a blank
    -- help screen, even if it isn't measured.
    local lines = {}
    for _, paragraph in ipairs(HELP_TEXT) do
      if paragraph == "" then table.insert(lines, "") end
      local i = 1
      while i <= #paragraph do
        table.insert(lines, paragraph:sub(i, i + 19))
        i = i + 20
      end
    end
    help_lines_wrapped = lines
  end
end

------------------------------------------------------------ screen icons

-- small morphing-waveform icon for an osc shape value (0=sin 1=tri 2=saw 3=sq)
local function draw_wave_icon(x0, y0, w, h, shape)
  local w0 = util.clamp(1 - math.abs(shape - 0), 0, 1)
  local w1 = util.clamp(1 - math.abs(shape - 1), 0, 1)
  local w2 = util.clamp(1 - math.abs(shape - 2), 0, 1)
  local w3 = util.clamp(1 - math.abs(shape - 3), 0, 1)
  local n = 16
  screen.level(15)
  screen.move(x0, y0 + h / 2)
  for i = 0, n do
    local ph = i / n
    local sin_t = math.sin(ph * 2 * math.pi)
    local tri_t = (ph < 0.5) and (4 * ph - 1) or (3 - 4 * ph)
    local saw_t = 2 * ph - 1
    local sq_t = (ph < 0.5) and 1 or -1
    local y = w0 * sin_t + w1 * tri_t + w2 * saw_t + w3 * sq_t
    screen.line(x0 + ph * w, y0 + h / 2 - y * (h / 2 - 1))
  end
  screen.stroke()
end

-- stylized filter response sketch -- not a literal transfer function,
-- just a quick visual read on mode + cutoff position + resonance bump
local function draw_filter_curve(x0, y0, w, h, mode, cutoff_t, res)
  screen.level(6)
  local n = 24
  local peak = 1 + res * 2.5
  screen.move(x0, y0 + h)
  for i = 0, n do
    local t = i / n
    local dist = t - cutoff_t
    local y
    if mode == 0 then -- LP
      y = (t <= cutoff_t) and 1 or math.max(0, 1 - dist * 6)
    elseif mode == 2 then -- HP
      y = (t >= cutoff_t) and 1 or math.max(0, 1 + dist * 6)
    else -- BP
      y = math.max(0, 1 - math.abs(dist) * 8)
    end
    if math.abs(dist) < 0.05 then y = math.min(1.3, y * peak) end
    screen.line(x0 + t * w, y0 + h - y * h)
  end
  screen.stroke()
  screen.level(15)
  screen.move(x0 + cutoff_t * w, y0)
  screen.line(x0 + cutoff_t * w, y0 + h)
  screen.stroke()
end

------------------------------------------------------------ grid
-- deliberately minimal: two independent keyboards + hold + panic + per-
-- oscillator octave. rows 1-6 cols 1-15 are reserved (dark) for a future
-- virtual patch bay -- parameter editing lives entirely on the screen now.

function grid_redraw()
  g:all(0)

  g:led(16, 1, octave[1] < 2 and 9 or 2)  -- osc1 octave up (dim at top of range)
  g:led(16, 2, octave[1] > -2 and 9 or 2) -- osc1 octave down (dim at bottom)
  g:led(16, 3, octave[2] < 2 and 9 or 2)  -- osc2 octave up
  g:led(16, 4, octave[2] > -2 and 9 or 2) -- osc2 octave down
  g:led(16, 5, 6)                          -- panic
  g:led(16, 6, hold and 15 or 4)           -- hold
  g:led(16, 7, unison and 15 or 4)         -- UNISON (lit) / PARA (dim)

  -- each row is its own keyboard: active key blinks gently while HOLD is on,
  -- so a sustaining drone still looks different from a normal held note.
  local active_level = 15
  if hold then
    active_level = (anim.phase % 12 < 6) and 15 or 9
  end
  for row = 7, 8 do
    local voice = ROW_VOICE[row]
    -- landmarks so you can navigate without perfect pitch: the root pitch
    -- class lit bright, the fifth lit medium, everything else dim. this
    -- pattern is the same regardless of octave (shifting by whole octaves
    -- doesn't change which column is the root).
    for x = 1, 15 do
      local rel = (key_to_note(x, voice) - 36) % 12
      local landmark_level
      if rel == 0 then landmark_level = 11
      elseif rel == 7 then landmark_level = 6
      else landmark_level = 2 end
      g:led(x, row, landmark_level)
    end
    -- in UNISON, the same shared column lights up on BOTH rows; in PARA,
    -- each row shows its own independently-held column.
    local held_x = unison and unison_held_x or row_held_x[row]
    if held_x then
      g:led(held_x, row, active_level)
    end
  end

  g:refresh()
end

local function grid_key(x, y, z)
  if x == 16 and y == 1 then
    if z == 1 then octave[1] = util.clamp(octave[1] + 1, -2, 2); retune_sounding(); redraw() end
  elseif x == 16 and y == 2 then
    if z == 1 then octave[1] = util.clamp(octave[1] - 1, -2, 2); retune_sounding(); redraw() end
  elseif x == 16 and y == 3 then
    if z == 1 then octave[2] = util.clamp(octave[2] + 1, -2, 2); retune_sounding(); redraw() end
  elseif x == 16 and y == 4 then
    if z == 1 then octave[2] = util.clamp(octave[2] - 1, -2, 2); retune_sounding(); redraw() end
  elseif x == 16 and y == 5 then
    if z == 1 then panic() end
  elseif x == 16 and y == 6 then
    if z == 1 then
      hold = not hold
      if not hold then panic() end
      redraw()
    end
  elseif x == 16 and y == 7 then
    if z == 1 then
      unison = not unison
      panic() -- always clear notes on a mode switch, no stuck-note risk
      redraw()
    end
  elseif (y == 7 or y == 8) and x <= 15 then
    if z == 1 then row_press(y, x) else row_release(y, x) end
  end
  -- rows 1-6, cols 1-15: reserved, intentionally does nothing yet
  grid_redraw()
end

------------------------------------------------------------ norns lifecycle

function init()
  if g.device then
    g.key = grid_key
  end
  push_all_params()
  focus_key = page_focus_list(page)[1]
  rebuild_help_lines()
  grid_redraw()
  redraw()
end

function enc(n, d)
  if help_visible then
    -- while the manual is open: E2 scrolls a line, E3 jumps a screenful,
    -- E1 does nothing -- no parameter can change underneath it by accident.
    local max_scroll = math.max(0, #help_lines_wrapped - HELP_VISIBLE_LINES)
    local step = 0
    if n == 2 then step = (d > 0 and 1 or -1)
    elseif n == 3 then step = (d > 0 and 1 or -1) * HELP_VISIBLE_LINES end
    if step ~= 0 then
      help_scroll = util.clamp(help_scroll + step, 0, max_scroll)
      redraw()
    end
    return
  end
  if n == 1 then
    page = util.clamp(page + (d > 0 and 1 or -1), 1, #PAGES)
    focus_key = page_focus_list(page)[1]
    redraw()
  elseif n == 2 then
    local list = page_focus_list(page)
    local idx = 1
    for i, k in ipairs(list) do if k == focus_key then idx = i end end
    idx = util.clamp(idx + (d > 0 and 1 or -1), 1, #list)
    focus_key = list[idx]
    redraw()
  elseif n == 3 then
    if focus_key then
      local p = PARAMS[focus_key]
      if p.zones then
        set_param(focus_key, val[focus_key] + (d > 0 and 1 or -1))
      else
        local f = frac_from_value(focus_key, val[focus_key])
        f = util.clamp(f + d * 0.004, 0, 1)
        set_param(focus_key, value_from_frac(focus_key, f))
      end
      redraw()
    end
  end
end

function key(n, z)
  if n == 1 then
    k1_down = (z == 1)
  elseif n == 2 and z == 1 then
    if help_visible then
      help_visible = false -- K2 closes the manual (and does NOT panic)
    elseif k1_down then
      help_visible = true  -- K1 held + K2: open the manual (no panic, so
      help_scroll = 0      -- drones keep playing while you read)
    else
      panic()              -- K2 alone: panic, as before
    end
  elseif n == 3 and z == 1 and not help_visible then
    hold = not hold
    if not hold then panic() end
  end
  redraw()
  grid_redraw()
end

function redraw()
  screen.clear()

  if help_visible then
    -- fixed title bar on the top line, text below it -- never overlapping.
    local last = math.min(#help_lines_wrapped, help_scroll + HELP_VISIBLE_LINES)
    screen.level(15)
    screen.move(0, 7)
    screen.text("MANUAL")
    screen.level(5)
    screen.move(128, 7)
    screen.text_right(last .. "/" .. #help_lines_wrapped)
    screen.move(0, 9)
    screen.line_rel(128, 0)
    screen.stroke()
    for i = 1 + help_scroll, last do
      local line = help_lines_wrapped[i]
      -- section headings ("== X ==") bright, body text slightly dimmer
      screen.level(line:sub(1, 2) == "==" and 15 or 10)
      screen.move(0, 16 + (i - 1 - help_scroll) * 7)
      screen.text(line)
    end
    screen.update()
    return
  end

  -- tab bar: all six pages visible at once, current one highlighted with an
  -- underline, so it's obvious at a glance that there's more to flip to.
  local tx = 0
  for i, label in ipairs(PAGE_TABS) do
    screen.level(i == page and 15 or 3)
    screen.move(tx, 7)
    screen.text(label)
    if i == page then
      screen.move(tx, 9)
      screen.line_rel(#label * 6, 0)
      screen.stroke()
    end
    tx = tx + 21
  end

  -- status line: short and all at full brightness -- root note name, each
  -- oscillator's octave for reference, and HOLD when active.
  screen.level(15)
  screen.move(0, 19)
  screen.text(PARAMS.root.zones[val.root + 1])
  screen.move(20, 19)
  screen.text("1:" .. (octave[1] >= 0 and "+" or "") .. octave[1])
  screen.move(50, 19)
  screen.text("2:" .. (octave[2] >= 0 and "+" or "") .. octave[2])
  if hold then
    screen.move(80, 19)
    screen.text("HLD")
  end
  -- keyboard mode, always shown, right-aligned
  screen.move(128, 19)
  screen.text_right(unison and "UNI" or "PARA")

  -- focused parameter list for this page -- scrolls automatically if the
  -- page has more entries than fit on screen (max 6 rows at this spacing),
  -- keeping the focused one always in view. This is what the original
  -- unreadable/clipped info screen turned into: no page can overflow the
  -- bottom edge again, no matter how many params get added later.
  local list = page_focus_list(page)
  local MAX_VISIBLE = 6
  local focus_idx = 1
  for i, k in ipairs(list) do if k == focus_key then focus_idx = i end end
  local scroll = 0
  if #list > MAX_VISIBLE then
    scroll = focus_idx - 1
    if scroll > #list - MAX_VISIBLE then scroll = #list - MAX_VISIBLE end
    if scroll < 0 then scroll = 0 end
    -- small "i/N" position indicator, top-right, only shown when scrolling
    -- is actually possible -- a short reminder that there's more below/above.
    screen.level(5)
    screen.move(128, 7)
    screen.text_right(focus_idx .. "/" .. #list)
  end

  for i = 1 + scroll, math.min(#list, scroll + MAX_VISIBLE) do
    local key = list[i]
    local p = PARAMS[key]
    local row = i - scroll
    local y = 18 + row * 7
    local focused = (key == focus_key)
    screen.level(focused and 15 or 5)
    screen.move(0, y)
    screen.text((focused and "> " or "  ") .. p.label)

    local vtext
    if p.zones then
      vtext = p.zones[val[key] + 1] or "?"
    elseif p.unit == "hz" then
      vtext = string.format("%.0f%s", val[key], p.unit)
    else
      vtext = string.format("%.2f%s", val[key], p.unit or "")
    end
    screen.move(60, y)
    screen.text(vtext)

    if key == "osc1_shape" or key == "osc2_shape" then
      draw_wave_icon(96, y - 6, 26, 7, val[key])
    elseif key == "cutoff" then
      local t = frac_from_value("cutoff", val.cutoff)
      draw_filter_curve(96, y - 6, 26, 7, val.filter_mode, t, val.resonance)
    end
  end

  screen.update()
end
