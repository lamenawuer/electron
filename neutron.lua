-- neutron: Behringer Neutron-inspired paraphonic synth
-- v2.0 -- the real Neutron's 56-jack patch bay on the grid, plus two
-- keyboards, presets, 2 LFOs, BBD delay, singing filter, tempo sync.
--
-- (hold K1 and press K2 on the norns itself for the full on-board manual;
-- it stays open until you press K2 again)
--
-- grid (16x8):
--   LEFT, columns 1-8 (playing):
--     row 1   : osc1 oct -, osc1 oct +, osc2 oct -, osc2 oct +,
--               HOLD, UNI/PARA, panic, clear all cables (hold 1 s)
--     row 2   : preset slots 1-8 (tap: load, hold 1 s: save)
--     rows 3-4: free for later
--     rows 5-6: osc1 keyboard, 16 notes (row 6 continues row 5)
--     rows 7-8: osc2 keyboard, 16 notes (row 8 continues row 7)
--   column 9  : empty gap
--   RIGHT, columns 10-16: the Neutron patch panel, same layout as the
--     hardware: 8 rows, each with 4 inputs (cols 10-13) and 3 outputs
--     (cols 14-16), jacks 45-100 in panel order.
--     tap an output, then an input = a cable. tap a cabled input once to
--     select it, again to unplug it. hold any jack to read about it.
--
-- KEYBOARD MODES (UNI/PARA button):
--   PARA (default): the osc1 keyboard plays osc1, the osc2 keyboard osc2.
--   UNI: either keyboard plays both oscillators, each at its own octave.
--
-- screen: tab bar OSC | FLT | FX | AMP | FEN | MOD | PAT (MOD = LFOs + utilities).
-- E1 page, E2 select, E3 change. K2 panic, K3 HOLD.
-- hold K1 + turn E2 / E3 : osc1 / osc2 octave
-- hold K1 + press K2 : the on-board manual (E2 scrolls, E3 jumps, K2 closes)
engine.name = 'Neutron'

local g = grid.connect()

local PAGES = { "OSC", "FILTER", "FX", "AMP ENV", "FLT ENV", "MOD", "PATCH" }
local PAGE_TABS = { "OSC", "FLT", "FX", "AMP", "FEN", "MOD", "PAT" }
local PATCH_PAGE = 7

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
  "== GRID: LEFT HALF ==",
  "The left 8 columns are for playing, the right 7 columns are the patch panel. Column 9 is a gap.",
  "Row 1: osc1 octave down / up, osc2 octave down / up, HOLD, UNI/PARA, panic, and clear all cables (hold it 1 second).",
  "Row 2: 8 preset slots. Tap to load. Hold 1 second to save the current sound there. Saved slots glow, the last one used is bright.",
  "Rows 5-6: osc1 keyboard, 16 notes. Row 6 continues where row 5 ends.",
  "Rows 7-8: osc2 keyboard, the same.",
  "Brightest keys are the root note, medium keys the fifth.",
  "",
  "== MODES ==",
  "PARA (default): each keyboard plays only its own oscillator. Play both keyboards for two notes at once.",
  "UNI: either keyboard plays BOTH oscillators on the same key, each at its own octave. Set osc2 one octave up for a fat stacked sound.",
  "Switching mode stops all notes.",
  "HOLD: keys stay on after release. Press the same key again to stop it.",
  "Changing an octave or the root while notes sound retunes them in place, so you can move a drone around without restarting it.",
  "",
  "== GRID: PATCH PANEL ==",
  "Columns 10-16 copy the real Neutron panel: 8 rows, each with 4 INPUTS (columns 10-13) then 3 OUTPUTS (columns 14-16).",
  "MAKE A CABLE: tap an output (it blinks, and free inputs glow), then tap an input.",
  "UNPLUG: tap a cabled input once to select it, again to pull the cable out.",
  "Each input takes one cable. An output can feed several inputs. Use MULT to split, SUM to combine.",
  "Tap the blinking output again to cancel.",
  "HOLD any jack to read its name, what it does and what it is connected to. Letting go after a hold changes nothing.",
  "Only patched jacks light up. Brighter inputs have bigger amounts, the selected cable is fully lit.",
  "",
  "== THE PANEL, ROW BY ROW ==",
  "Inputs, then outputs:",
  "1: OSC1 pitch, OSC2 pitch, OSC1+2 pitch, INVERT in | OSC1, OSC2, OSC MIX",
  "2: SHAPE 1, SHAPE 2, PW 1, PW 2 | VCF 1, VCF 2, OVERDRIVE",
  "3: VCF in, FREQ MOD, RES, OD in | VCA, OUTPUT, NOISE",
  "4: VCA in, VCA CV, DELAY in, DELAY TIME | ENV 1, ENV 2, INVERT",
  "5: E.GATE 1, E.GATE 2, S&H in, S&H CLOCK | LFO, LFO UNI, S&H",
  "6: LFO RATE, LFO SHAPE, LFO TRIG, MULT in | MULT 1, MULT 2, MIDI GATE",
  "7: ATT1 in, ATT1 CV, ATT2 in, SLEW in | ATT 1, ATT 2, SLEW",
  "8: SUM1 A, SUM1 B, SUM2 A, SUM2 B | SUM 1, SUM 2, ASSIGN",
  "",
  "== DEFAULT CONNECTIONS ==",
  "Without cables the synth is pre-wired: OSC MIX > VCF > OVERDRIVE > VCA > DELAY > out. The LFO goes to FREQ MOD (set mod depth on the FILTER page), noise to S&H in, the keys to E.GATE 1 and 2.",
  "Patching into one of those inputs REPLACES its default, like on the real synth. Example: a cable into VCF in takes the oscillators out of the filter.",
  "The PATCH page tells you what each input replaces.",
  "",
  "== THE PATCH PAGE ==",
  "Left: a map of the panel, with your cables drawn as lines. Right: the selected cable, then a list of all cables.",
  "E2 goes through your cables, then through every jack by name: the jack's grid key blinks so you can find it.",
  "E3 sets the selected cable's amount, from -1 to +1. Cables start at full strength. Negative flips the signal.",
  "Full strength into a pitch input is +-12 semitones, so turn it down, or patch through ATT 1 or 2, for vibrato.",
  "Amounts are finer near zero, and pitch cables show their depth in cents or semitones.",
  "dsp in the corner shows how busy the sound engine is.",
  "",
  "== THE MODULES ==",
  "OSC1, OSC2: the raw oscillators, always running. OSC MIX: both oscillators with their envelopes, plus noise.",
  "VCF 1: the filter. VCF 2: the opposite response (LP gives HP, HP gives LP, BP gives notch).",
  "ENV 1: the amp envelope. ENV 2: the filter envelope.",
  "VCA: normally fully open, because each oscillator already has its own amp envelope. Patch ENV 1 or LFO UNI into VCA CV to control it.",
  "LFO: -1..+1. LFO UNI: 0..1, best for VCA CV and tremolo.",
  "S&H: samples S&H in (noise by default) at the S&H rate, or at each S&H CLOCK pulse. Glide smooths the steps.",
  "INVERT: flips a signal upside down. MULT: one input copied to two outputs.",
  "ATT 1, ATT 2: turn a signal down (MOD page). ATT1 CV can move ATT 1's level.",
  "SLEW: smooths a signal. SUM 1, SUM 2: add two signals.",
  "MIDI GATE: on while a key is held. ASSIGN: the second LFO (LFO2).",
  "E.GATE 1/2: play the envelopes from a signal instead of the keys, e.g. LFO into E.GATE 1 for a pulsing sound with no key held.",
  "",
  "== PATCH RECIPES ==",
  "VIBRATO: LFO > ATT1 in, ATT 1 > OSC1+2 pitch. MOD page: att1 about 0.10. LFO rate about 5 hz.",
  "TREMOLO: LFO UNI > VCA CV.",
  "CHORUS: LFO > ATT1 in, ATT 1 > DELAY TIME. Short delay time, delay mix 0.5, att1 low.",
  "NOTCH FILTER: VCF 1 > SUM1 A, VCF 2 > SUM1 B, SUM 1 > OD in. Filter mode LP.",
  "RANDOM FILTER: S&H > FREQ MOD. FILTER page: mod depth 1-2 oct. MOD page: s&h glide for smooth steps.",
  "OPPOSITE PWM: both oscillators square. LFO > MULT in, MULT 1 > PW 1, MULT 2 > INVERT in, INVERT > PW 2.",
  "FM: OSC 2 > OSC1 pitch, amount about 0.3. Change osc2's octave to change the tone.",
  "SLOW DETUNE: ASSIGN > ATT2 in, ATT 2 > OSC2 pitch. lfo2 shape RND, lfo2 rate 0.05 hz, att2 about 0.1.",
  "SKIP THE FILTER: OSC MIX > OD in.",
  "PULSING DRONE: LFO > E.GATE 1, no key held. LFO rate sets the speed.",
  "",
  "== PRESETS ==",
  "Grid row 2 holds 8 quick slots. Everything is also in the norns PARAMS menu, grouped like the pages, where PSET saves and loads more.",
  "Presets include the patch cables, octaves and keyboard mode. The last session comes back when you start the script.",
  "",
  "== CONTROLS ==",
  "E1: change page. E2: select. E3: change value.",
  "K2: panic. K3: HOLD on/off.",
  "K1 + E2 / E3: osc1 / osc2 octave.",
  "K1+K2: open this manual.",
  "MODULATED SETTINGS: a setting that a cable (or mod depth, the filter envelope, key track or > pitch) is moving gets a ~ before its name. On the right, a bar shows it live: the dim tick is where your knob is, the bright block is where the sound really is right now. Shapes and cutoff show it in their little pictures instead. A page tab is underlined when something on that page is moving.",
  "Second line of the screen: root note, octave of osc 1 and 2, HLD, a pulsing dot while notes sound, and the mode.",
  "",
  "== OSC PAGE ==",
  "root: transposes both keyboards (default C).",
  "osc1/osc2 shape: morphs sine, triangle, saw, square.",
  "osc mix: left is only osc1, right is only osc2.",
  "osc1/osc2 pw: pulse width, only audible on the square shape.",
  "osc2 sync: osc2 restarts its wave every cycle of osc1: osc1's pitch, osc2's note changes the tone.",
  "drift: slow analog-style pitch wander in cents. 0 is perfectly still.",
  "osc1/osc2 fine: fine tune in cents.",
  "noise: noise level in the mix. glide: slide between notes.",
  "",
  "== FILTER PAGE ==",
  "cutoff, resonance (near maximum the filter sings a tone at the cutoff), mode (LP, BP, HP), key track.",
  "mod depth: how far FREQ MOD moves the cutoff, in octaves. FREQ MOD gets the LFO unless something is patched into it.",
  "",
  "== FX PAGE ==",
  "drive, tone, delay time, delay feedback, delay mix, delay type (BBD or CLEAN), output.",
  "",
  "== ENVELOPES ==",
  "AMP (ENV 1) and FEN (ENV 2): attack, decay, sustain, release. Up to 20 s, release 30 s.",
  "FEN env amount sends ENV 2 to the cutoff, and can be negative.",
  "retrig: FULL restarts the envelopes from zero on every new key, SOFT from where they are, OFF not at all.",
  "",
  "== MOD PAGE: LFOs ==",
  "lfo1 rate (0.001 hz up to audio rate; slow rates show the cycle length), shape, sync to tempo.",
  "> pitch: a built-in vibrato on both oscillators, besides the patch panel.",
  "lfo2: rate, shape (adds S&H and RND), sync. It comes out of the ASSIGN jack.",
  "For MIDI tempo: PARAMS > CLOCK > source = midi.",
  "",
  "== MOD PAGE: utilities ==",
  "Below the LFOs: att1, att2 (levels of the two attenuators), slew (smoothing time), s&h rate and s&h glide.",
  "",
  "If the screen ever says NO SOUND ENGINE: SYSTEM > RESTART, and check that only one Engine_Neutron.sc exists in dust.",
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
-- defined in the LFO sync section; declared here so the sync setters can use it
local lfo_sync_restart

-- every norns PARAMS id is prefixed, so nothing can collide with norns' own
-- parameters (the clock ones live in the same list)
local function pid(key) return "neu_" .. key end
local params_ready = false -- true once the PARAMS menu entries exist
local function screen_dirty() if params_ready and redraw then redraw() end end

-- manual: hold K1 and press K2 to open it. It then STAYS open with both
-- hands free (so E2/E3 can scroll it) until K2 is pressed again.
local k1_down = false

-- engine status: the engine reports its server DSP load once a second
-- (poll "neutron_cpu"). if that poll doesn't exist, or stops arriving, the
-- engine isn't running and the screen says so -- no maiden needed.
local dsp_load = nil      -- percent, last value from the engine
local engine_poll = nil   -- the poll object, nil if the engine never registered it
local last_poll_t = 0     -- util.time() of the last poll value
local start_t = 0         -- util.time() at init, for a short grace period
local engine_ok = true
local status_metro = nil
local help_visible = false

------------------------------------------------------------ parameter metadata

-- LFO tempo sync: "free" uses the rate knob; anything else follows norns'
-- clock (internal, MIDI or Link -- set in PARAMS > CLOCK), one full LFO
-- cycle per division, restarted exactly on the beat.
local SYNC_NAMES = { "free", "64 bars", "32 bars", "16 bars", "8 bars", "4 bars",
  "2 bars", "1 bar", "1/2", "1/2T", "1/4.", "1/4", "1/4T", "1/8.", "1/8", "1/8T",
  "1/16.", "1/16", "1/16T", "1/32", "1/32T", "1/64" }
-- length of one LFO cycle in beats (quarter notes), same order; false = free
local SYNC_BEATS = { false, 256, 128, 64, 32, 16, 8, 4, 2, 4 / 3, 1.5, 1, 2 / 3,
  0.75, 0.5, 1 / 3, 0.375, 0.25, 1 / 6, 0.125, 1 / 12, 0.0625 }

local PARAMS = {
  root        = { label = "root",        lo = 0,     hi = 11,
                  zones = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" } },
  osc1_shape  = { label = "osc1 shape",  lo = 0,     hi = 3 },
  osc2_shape  = { label = "osc2 shape",  lo = 0,     hi = 3 },
  osc_balance = { label = "osc mix",     lo = 0,     hi = 1 },
  osc1_pw     = { label = "osc1 pw",     lo = 0.02,  hi = 0.98 },
  osc2_pw     = { label = "osc2 pw",     lo = 0.02,  hi = 0.98 },
  osc2_sync   = { label = "osc2 sync",   lo = 0,     hi = 1,     zones = { "OFF", "ON" } },
  drift       = { label = "drift",       lo = 0,     hi = 10,    unit = "ct" },
  osc1_fine   = { label = "osc1 fine",   lo = -100,  hi = 100,   unit = "ct" },
  osc2_fine   = { label = "osc2 fine",   lo = -100,  hi = 100,   unit = "ct" },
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
  delay_type  = { label = "delay type",  lo = 0,     hi = 1,     zones = { "CLEAN", "BBD" } },
  output_level= { label = "output",      lo = 0,     hi = 1 },

  amp_attack  = { label = "attack",      lo = 0.001, hi = 20,    unit = "s", scale = "log" },
  amp_decay   = { label = "decay",       lo = 0.001, hi = 20,    unit = "s", scale = "log" },
  amp_sustain = { label = "sustain",     lo = 0,     hi = 1 },
  amp_release = { label = "release",     lo = 0.001, hi = 30,    unit = "s", scale = "log" },
  retrig      = { label = "retrig",      lo = 0,     hi = 2,     zones = { "OFF", "SOFT", "FULL" } },

  filt_attack = { label = "attack",      lo = 0.001, hi = 20,    unit = "s", scale = "log" },
  filt_decay  = { label = "decay",       lo = 0.001, hi = 20,    unit = "s", scale = "log" },
  filt_sustain= { label = "sustain",     lo = 0,     hi = 1 },
  filt_release= { label = "release",     lo = 0.001, hi = 30,    unit = "s", scale = "log" },
  filt_env_amt= { label = "env amount",  lo = -8000, hi = 8000,  unit = "hz" },

  lfo_rate    = { label = "lfo1 rate",   lo = 0.001, hi = 3000,  unit = "hz", scale = "log" },
  lfo1_sync   = { label = "lfo1 sync",   lo = 0,     hi = #SYNC_NAMES - 1, zones = SYNC_NAMES },
  lfo_shape   = { label = "lfo1 shape",  lo = 0,     hi = 4,     zones = { "SIN", "TRI", "SAW", "SQR", "RMP" } },
  lfo2_rate   = { label = "lfo2 rate",   lo = 0.001, hi = 50,    unit = "hz", scale = "log" },
  lfo2_sync   = { label = "lfo2 sync",   lo = 0,     hi = #SYNC_NAMES - 1, zones = SYNC_NAMES },
  lfo2_shape  = { label = "lfo2 shape",  lo = 0,     hi = 6,     zones = { "SIN", "TRI", "SAW", "SQR", "RMP", "S&H", "RND" } },
  lfo_to_pitch= { label = "> pitch",     lo = 0,     hi = 12,    unit = "st" },
  mod_depth   = { label = "mod depth",   lo = -4,    hi = 4,     unit = "oct" },
  att1        = { label = "att1",        lo = 0,     hi = 1 },
  att2        = { label = "att2",        lo = 0,     hi = 1 },
  slew_time   = { label = "slew",        lo = 0.001, hi = 20,    unit = "s", scale = "log" },
  sh_rate     = { label = "s&h rate",    lo = 0.01,  hi = 50,    unit = "hz", scale = "log" },
  sh_glide    = { label = "s&h glide",   lo = 0,     hi = 5,     unit = "s" },
}

-- which params show up on each page, in order -- this list is the only
-- thing driving both the encoder focus cycle and the on-screen list, since
-- parameters are not laid out on the grid at all.
local PAGE_PARAMS = {
  { "root", "osc1_shape", "osc2_shape", "osc_balance", "osc1_pw", "osc2_pw",
    "osc2_sync", "drift", "osc1_fine", "osc2_fine", "noise_level", "glide" },
  { "cutoff", "resonance", "filter_mode", "key_track_amt", "mod_depth" },
  { "drive", "drive_tone", "delay_time", "delay_fb", "delay_mix", "delay_type", "output_level" },
  { "amp_attack", "amp_decay", "amp_sustain", "amp_release", "retrig" },
  { "filt_attack", "filt_decay", "filt_sustain", "filt_release", "filt_env_amt" },
  { "lfo_rate", "lfo_shape", "lfo1_sync", "lfo_to_pitch",
    "lfo2_rate", "lfo2_shape", "lfo2_sync",
    "att1", "att2", "slew_time", "sh_rate", "sh_glide" }, -- MOD: LFOs + utilities
  {}, -- PATCH page: drawn and edited by its own code, not a param list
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
  osc1_fine = 0, osc2_fine = 0, -- fine tune in cents (e.g. osc2 +7 for a classic detune)
  noise_level = 0, glide = 0,

  cutoff = 1500, resonance = 0.2, filter_mode = 0, key_track_amt = 0,

  drive = 0, drive_tone = 0.7, delay_time = 0.3, delay_fb = 0.2, delay_mix = 0, delay_type = 1, output_level = 0.7,

  amp_attack = 0.01, amp_decay = 0.15, amp_sustain = 0.8, amp_release = 0.2,
  retrig = 2, -- FULL: every new key restarts the envelopes from zero, even legato

  filt_attack = 0.01, filt_decay = 0.2, filt_sustain = 0, filt_release = 0.2, filt_env_amt = 0,

  lfo_rate = 2, lfo_shape = 0, lfo_to_pitch = 0, mod_depth = 0,
  att1 = 1, att2 = 1, slew_time = 0.5, sh_rate = 4, sh_glide = 0,
  lfo2_rate = 0.5, lfo2_shape = 0,
  lfo1_sync = 0, lfo2_sync = 0, -- 0 = free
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
local function set_delay_type(v) val.delay_type = v; engine.delayType(v) end
local function set_output_level(v) val.output_level = v; engine.outputLevel(v) end

local function set_amp_attack(v) val.amp_attack = v; engine.ampAttack(v) end
local function set_amp_decay(v) val.amp_decay = v; engine.ampDecay(v) end
local function set_amp_sustain(v) val.amp_sustain = v; engine.ampSustain(v) end
local function set_amp_release(v) val.amp_release = v; engine.ampRelease(v) end
-- Lua-only: decides whether a new key press also sends engine.retrig
local function set_retrig(v) val.retrig = v end

local function set_filt_attack(v) val.filt_attack = v; engine.filterAttack(v) end
local function set_filt_decay(v) val.filt_decay = v; engine.filterDecay(v) end
local function set_filt_sustain(v) val.filt_sustain = v; engine.filterSustain(v) end
local function set_filt_release(v) val.filt_release = v; engine.filterRelease(v) end
local function set_filt_env_amt(v) val.filt_env_amt = v; engine.filterEnvAmount(v) end

-- while synced, the clock sets the engine rate; the knob value is kept for
-- when sync goes back to "free"
local function set_lfo_rate(v) val.lfo_rate = v; if val.lfo1_sync == 0 then engine.lfoRate(v) end end
local function set_lfo_shape(v) val.lfo_shape = v; engine.lfoShape(v) end
local function set_lfo2_rate(v) val.lfo2_rate = v; if val.lfo2_sync == 0 then engine.lfo2Rate(v) end end
local function set_lfo1_sync(v) val.lfo1_sync = v; if lfo_sync_restart then lfo_sync_restart(1) end end
local function set_lfo2_sync(v) val.lfo2_sync = v; if lfo_sync_restart then lfo_sync_restart(2) end end
local function set_lfo2_shape(v) val.lfo2_shape = v; engine.lfo2Shape(v) end
-- fine tune is applied in the script when each note's hz is computed, and
-- sounding notes are retuned at once (retune_sounding is declared above)
local function set_osc1_fine(v) val.osc1_fine = v; if retune_sounding then retune_sounding() end end
local function set_osc2_fine(v) val.osc2_fine = v; if retune_sounding then retune_sounding() end end
local function set_lfo_to_pitch(v) val.lfo_to_pitch = v; engine.lfoToPitch(v) end
local function set_mod_depth(v) val.mod_depth = v; engine.modDepth(v) end
local function set_att1(v) val.att1 = v; engine.att1(v) end
local function set_att2(v) val.att2 = v; engine.att2(v) end
local function set_slew_time(v) val.slew_time = v; engine.slewTime(v) end
local function set_sh_rate(v) val.sh_rate = v; engine.shRate(v) end
local function set_sh_glide(v) val.sh_glide = v; engine.shGlide(v) end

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
  delay_mix = set_delay_mix, delay_type = set_delay_type, output_level = set_output_level,
  amp_attack = set_amp_attack, amp_decay = set_amp_decay,
  amp_sustain = set_amp_sustain, amp_release = set_amp_release,
  retrig = set_retrig,
  filt_attack = set_filt_attack, filt_decay = set_filt_decay,
  filt_sustain = set_filt_sustain, filt_release = set_filt_release,
  filt_env_amt = set_filt_env_amt,
  lfo_rate = set_lfo_rate, lfo_shape = set_lfo_shape,
  lfo2_rate = set_lfo2_rate, lfo2_shape = set_lfo2_shape,
  lfo1_sync = set_lfo1_sync, lfo2_sync = set_lfo2_sync,
  osc1_fine = set_osc1_fine, osc2_fine = set_osc2_fine,
  lfo_to_pitch = set_lfo_to_pitch, mod_depth = set_mod_depth,
  att1 = set_att1, att2 = set_att2, slew_time = set_slew_time,
  sh_rate = set_sh_rate, sh_glide = set_sh_glide,
}

-- every change goes through norns' PARAMS, whose action then calls the
-- setter -- so the script's pages, the PARAMS menu, presets and MIDI
-- mapping always agree. (options are 1-based in PARAMS, 0-based here.)
local function set_param(key, v)
  local p = PARAMS[key]
  if p.zones then
    v = util.clamp(util.round(v), 0, #p.zones - 1)
    params:set(pid(key), v + 1)
  else
    params:set(pid(key), util.clamp(v, p.lo, p.hi))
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
-- (default C) that shifts both keyboards together. k is the key's position
-- on its 16-note keyboard, 0-15 (two grid rows of 8). both keyboards map
-- positions to pitch classes identically -- only the octave differs.
local function key_to_note(k, voice)
  return 36 + val.root + (octave[voice] * 12) + k
end

------------------------------------------------------------ animation (breathing dot + hold blink + noise/filter-env gate)
-- driven by a metro that only runs while at least one oscillator is
-- sounding, so it costs nothing when the synth is idle.

local anim = { on = false, phase = 0 }
local anim_metro = nil
local grid_redraw -- forward declaration; defined in the grid section below

------------------------------------------------------------ keyboard: PARA or UNISON
-- two 16-note keyboards on the left half of the grid: rows 5-6 (osc1) and
-- rows 7-8 (osc2), 8 keys per row, the lower row continuing the upper one.
-- PARA (default): each keyboard drives only its own oscillator, and
-- remembers which key it is sounding (release matching, HOLD latching).
-- UNISON: either keyboard drives BOTH oscillators at the same key (each
-- still at its own octave), so one shared "sounding key" is tracked.
-- Switching modes always panics first, so no stuck notes cross over.

local KBD_ROW_VOICE = { [5] = 1, [6] = 1, [7] = 2, [8] = 2 }
local KBD_ROW_OFFSET = { [5] = 0, [6] = 8, [7] = 0, [8] = 8 }
local held_k = { nil, nil }  -- key (0-15) sounding per keyboard (PARA)
local unison = false
local unison_held_k = nil    -- key sounding on both oscillators (UNISON)

-- grid position -> (voice, key), and back
local function kbd_key(x, y) return KBD_ROW_VOICE[y], KBD_ROW_OFFSET[y] + (x - 1) end
local function kbd_pos(voice, k)
  local top = (voice == 1) and 5 or 7
  return (k % 8) + 1, top + math.floor(k / 8)
end

local function any_voice_active()
  if unison then return unison_held_k ~= nil end
  return held_k[1] ~= nil or held_k[2] ~= nil
end

local function note_on_voice(voice, note)
  -- NOTE: no velocity/level argument here on purpose -- level is governed
  -- exclusively by oscLevel/osc_balance. See the engine file header for why.
  local fine = (voice == 1) and val.osc1_fine or val.osc2_fine
  local hz = note_to_hz(note) * (2 ^ (fine / 1200))
  engine.noteOn(voice, hz)
  -- filter key tracking follows whichever note was most recently played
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

local function retrig_voice(voice)
  -- a NEW key restarts the envelopes, so a legato key change gets a proper
  -- attack. in-place octave/root retunes (retune_sounding) don't do this.
  if val.retrig == 1 then engine.retrig(voice)          -- SOFT: from current level
  elseif val.retrig == 2 then engine.retrigFull(voice) end -- FULL: from zero
end

local function unison_press(k)
  if hold and unison_held_k == k then
    unison_held_k = nil
    note_off_voice(1)
    note_off_voice(2)
    return
  end
  unison_held_k = k
  note_on_voice(1, key_to_note(k, 1))
  note_on_voice(2, key_to_note(k, 2))
  retrig_voice(1); retrig_voice(2)
end

local function unison_release(k)
  if hold then return end
  if unison_held_k == k then
    unison_held_k = nil
    note_off_voice(1)
    note_off_voice(2)
  end
end

-- press: with HOLD on, pressing the latched key again stops it; otherwise
-- the keyboard's single voice moves to the new key (monophonic per osc).
local function kbd_press(voice, k)
  if unison then unison_press(k); return end
  if hold and held_k[voice] == k then
    held_k[voice] = nil
    note_off_voice(voice)
    return
  end
  held_k[voice] = k
  note_on_voice(voice, key_to_note(k, voice))
  retrig_voice(voice)
end

-- release: ignored with HOLD on. a rolled finger (new key down before the
-- old one is up) must not cut the newer note, so only the sounding key acts.
local function kbd_release(voice, k)
  if unison then unison_release(k); return end
  if hold then return end
  if held_k[voice] == k then
    held_k[voice] = nil
    note_off_voice(voice)
  end
end

-- re-send the pitch of every sounding note after an octave/root/fine change.
-- noteOn while the gate is already open doesn't retrigger the envelopes, so
-- the note keeps sustaining and just moves (with glide, if set).
retune_sounding = function()
  if unison then
    if unison_held_k then
      note_on_voice(1, key_to_note(unison_held_k, 1))
      note_on_voice(2, key_to_note(unison_held_k, 2))
    end
  else
    for v = 1, 2 do
      if held_k[v] then note_on_voice(v, key_to_note(held_k[v], v)) end
    end
  end
end

local function panic()
  held_k = { nil, nil }
  unison_held_k = nil
  engine.noteOff(1)
  engine.noteOff(2)
  ensure_anim()
end

------------------------------------------------------------ short messages
-- a one-line message across the bottom of the screen for a moment

local toast_text, toast_until = nil, 0
local toast_short = nil -- shown instead if the message is too wide
local function toast(txt, secs, short)
  toast_text = txt
  toast_short = short
  toast_until = util.time() + (secs or 1.5)
  screen_dirty()
end

------------------------------------------------------------ patch bay: the jacks
-- the real Neutron's patch panel, numbered as on the hardware: inputs 45-76,
-- outputs 77-100. on the grid it sits in columns 10-16, 8 rows like the
-- panel: per row 4 inputs (cols 10-13) then 3 outputs (cols 14-16).
-- input index i = jack - 44 (1-32), output index o = jack - 76 (1-24);
-- the engine counts both from 0.

local JACK = {
  -- inputs
  [45] = { "OSC1 PITCH", "O1 P", "bends osc1's pitch" },
  [46] = { "OSC2 PITCH", "O2 P", "bends osc2's pitch" },
  [47] = { "OSC1+2 PITCH", "O12 P", "bends both oscillators" },
  [48] = { "INVERT IN", "INV", "signal to flip upside down" },
  [49] = { "SHAPE 1", "SHP1", "morphs osc1's waveform" },
  [50] = { "SHAPE 2", "SHP2", "morphs osc2's waveform" },
  [51] = { "PW 1", "PW1", "osc1 pulse width (square)" },
  [52] = { "PW 2", "PW2", "osc2 pulse width (square)" },
  [53] = { "VCF IN", "VCF", "audio into the filter" },
  [54] = { "FREQ MOD", "FM", "moves the cutoff, by mod depth (FLT page)" },
  [55] = { "RES", "RES", "moves the resonance" },
  [56] = { "OD IN", "OD", "audio into the overdrive" },
  [57] = { "VCA IN", "VCA", "audio into the VCA" },
  [58] = { "VCA CV", "VCACV", "VCA volume: 0 silent, 1 open" },
  [59] = { "DELAY IN", "DLY", "audio into the delay" },
  [60] = { "DELAY TIME", "DTIME", "moves the delay time" },
  [61] = { "E.GATE 1", "EG1", "plays ENV 1 (amp env)" },
  [62] = { "E.GATE 2", "EG2", "plays ENV 2 (filter env)" },
  [63] = { "S&H IN", "SH", "what S&H samples" },
  [64] = { "S&H CLOCK", "SHCLK", "each pulse takes a sample" },
  [65] = { "LFO RATE", "LRATE", "speeds up or slows the LFO" },
  [66] = { "LFO SHAPE", "LSHP", "morphs the LFO's shape" },
  [67] = { "LFO TRIG", "LTRIG", "restarts the LFO's cycle" },
  [68] = { "MULT IN", "MULT", "copied to MULT 1 and 2" },
  [69] = { "ATT1 IN", "ATT1", "signal to turn down (att1)" },
  [70] = { "ATT1 CV", "A1CV", "moves ATT 1's level" },
  [71] = { "ATT2 IN", "ATT2", "signal to turn down (att2)" },
  [72] = { "SLEW IN", "SLEW", "signal to smooth out" },
  [73] = { "SUM1 A", "S1A", "added to SUM1 B" },
  [74] = { "SUM1 B", "S1B", "added to SUM1 A" },
  [75] = { "SUM2 A", "S2A", "added to SUM2 B" },
  [76] = { "SUM2 B", "S2B", "added to SUM2 A" },
  -- outputs
  [77] = { "OSC 1", "OSC1", "raw osc1, always on" },
  [78] = { "OSC 2", "OSC2", "raw osc2, always on" },
  [79] = { "OSC MIX", "MIX", "both oscs with envs, + noise" },
  [80] = { "VCF 1", "VCF1", "the filter's output" },
  [81] = { "VCF 2", "VCF2", "opposite filter response" },
  [82] = { "OVERDRIVE", "OD", "after the overdrive" },
  [83] = { "VCA", "VCA", "after the VCA" },
  [84] = { "OUTPUT", "OUT", "final sound, after delay" },
  [85] = { "NOISE", "NOISE", "white noise" },
  [86] = { "ENV 1", "ENV1", "amp envelope, 0 to 1" },
  [87] = { "ENV 2", "ENV2", "filter envelope, 0 to 1" },
  [88] = { "INVERT", "INV", "INVERT IN upside down" },
  [89] = { "LFO", "LFO", "LFO, -1 to +1" },
  [90] = { "LFO UNI", "LFOU", "LFO, 0 to 1" },
  [91] = { "S&H", "S&H", "sample & hold steps" },
  [92] = { "MULT 1", "MLT1", "copy of MULT IN" },
  [93] = { "MULT 2", "MLT2", "copy of MULT IN" },
  [94] = { "MIDI GATE", "GATE", "1 while a key is held" },
  [95] = { "ATT 1", "ATT1", "ATT1 IN turned down" },
  [96] = { "ATT 2", "ATT2", "ATT2 IN turned down" },
  [97] = { "SLEW", "SLEW", "SLEW IN smoothed" },
  [98] = { "SUM 1", "SUM1", "SUM1 A + SUM1 B" },
  [99] = { "SUM 2", "SUM2", "SUM2 A + SUM2 B" },
  [100] = { "ASSIGN", "ASGN", "LFO2 (set on the MOD page)" },
}

-- what an input gets with no cable (the hardware's "normals")
local NORMAL = {
  [53] = "OSC MIX", [54] = "LFO", [56] = "VCF 1", [57] = "OVERDRIVE",
  [58] = "fully open", [59] = "VCA", [61] = "keys", [62] = "keys",
  [63] = "NOISE", [64] = "s&h rate",
}

local FREQ_MOD_IN = 54 - 44
local LFO_OUT, LFO_UNI_OUT, ASSIGN_OUT = 89 - 76, 90 - 76, 100 - 76

local function is_input(jack) return jack >= 45 and jack <= 76 end
local function jack_name(jack) return JACK[jack][1] end

-- jack number <-> grid key
local function jack_pos(jack)
  if is_input(jack) then
    local i = jack - 45
    return 10 + (i % 4), 1 + math.floor(i / 4)
  end
  local o = jack - 77
  return 14 + (o % 3), 1 + math.floor(o / 3)
end
local function pos_jack(x, y)
  if y < 1 or y > 8 then return nil end
  if x >= 10 and x <= 13 then return 45 + (y - 1) * 4 + (x - 10) end
  if x >= 14 and x <= 16 then return 77 + (y - 1) * 3 + (x - 14) end
  return nil
end

-- patch[i] = { o = output index, amt = -1..1 } for each plugged input.
-- one cable per input; an output can feed any number of inputs.
-- cables start at full strength (amt 1). the amount knob is squared on the
-- way to the engine, so small amounts are fine-grained.
local patch = {}
local PATCH_DEFAULT_AMT = 1.0

-- what you're doing on the patch panel right now
local pending_out = nil -- output tapped, waiting for an input (it blinks)
local sel_in = nil      -- the selected cable (by its input)
local armed = nil       -- input whose next tap unplugs it (it was just tapped)
local browse = nil      -- jack picked with E2 on the PATCH page (its key blinks)
local held_jack = nil   -- { jack, press time } while a jack key is down

local function patch_effective(a) return a * math.abs(a) end

local function patch_send(i)
  local c = patch[i]
  if c then engine.jack(i - 1, c.o - 1, patch_effective(c.amt))
  else engine.jack(i - 1, -1, 1) end -- back to its normal
end

local function cable_list() -- inputs with a cable, in panel order
  local out = {}
  for i = 1, 32 do if patch[i] then table.insert(out, i) end end
  return out
end

local function out_targets(o) -- inputs fed by output o
  local out = {}
  for i = 1, 32 do if patch[i] and patch[i].o == o then table.insert(out, i) end end
  return out
end

local function out_used(o) return #out_targets(o) > 0 end

-- the real effect of a cable, where it has a unit (nil otherwise)
local function cable_depth_text(i)
  local c = patch[i]
  if not c then return nil end
  local e = math.abs(patch_effective(c.amt))
  local jack = i + 44
  if jack == 45 or jack == 46 or jack == 47 then
    local st = e * 12
    if st < 1 then return string.format("+-%d ct", math.floor(st * 100 + 0.5)) end
    return string.format("+-%.1f st", st)
  elseif jack == 54 then
    if val.mod_depth == 0 then return "mod depth is 0" end
    return string.format("+-%.2f oct", e * math.abs(val.mod_depth))
  elseif jack == 60 then
    return string.format("+-%.2f oct", e * 2)
  elseif jack == 65 then
    return string.format("+-%.1f oct", e * 4)
  end
  return nil
end

local function amt_text(a) return string.format("%+d%%", math.floor(a * 100 + (a >= 0 and 0.5 or -0.5))) end

-- saved with presets as "in:out:amt;..." using the panel's jack numbers
local function patch_encode()
  local parts = {}
  for _, i in ipairs(cable_list()) do
    table.insert(parts, string.format("%d:%d:%.2f", i + 44, patch[i].o + 76, patch[i].amt))
  end
  return table.concat(parts, ";")
end

local function patch_store()
  if params_ready then params:set(pid("jacks"), patch_encode(), true) end
end

local function patch_load_string(str)
  patch = {}
  sel_in, pending_out, browse, armed = nil, nil, nil, nil
  engine.jackClear(0)
  for ji, jo, a in string.gmatch(str or "", "(%d+):(%d+):([%-%d%.]+)") do
    ji, jo, a = tonumber(ji), tonumber(jo), tonumber(a)
    if ji and jo and a and is_input(ji) and jo >= 77 and jo <= 100 then
      patch[ji - 44] = { o = jo - 76, amt = util.clamp(a, -1, 1) }
      patch_send(ji - 44)
    end
  end
end

local function patch_clear_all()
  patch = {}
  sel_in, pending_out, browse, armed = nil, nil, nil, nil
  engine.jackClear(0)
  patch_store()
end

-- a blink timer for the patch panel, running only while something blinks
local blink_metro = nil
-- an output key is being held down right now (before it's a tap or a hold)
local function output_down() return held_jack ~= nil and not is_input(held_jack[1]) end
-- "free inputs glow": from the moment an output is pressed until its cable
-- is made or cancelled
local function guiding() return pending_out ~= nil or output_down() end
local function blink_needed() return guiding() or browse ~= nil end
local function ensure_blink()
  if blink_needed() then
    if not blink_metro then
      blink_metro = metro.init(function()
        if grid_redraw then grid_redraw() end
        screen_dirty()
      end, 0.1, -1)
    end
    blink_metro:start()
  elseif blink_metro then
    blink_metro:stop()
  end
end
local function blink_on() return (util.time() * 4) % 1 < 0.5 end
-- the glow of free inputs: a slow pulse between levels 3 and 9, so it's
-- visible on any grid and can't be mistaken for a plugged input (steady)
local function glow_level()
  return 3 + math.floor(6 * (0.5 + 0.5 * math.sin(util.time() * 2 * math.pi * 1.2)) + 0.5)
end

-- tap an OUTPUT: start a cable from it (tap it again to cancel)
local function tap_output(o)
  armed = nil
  if pending_out == o then
    pending_out = nil
    toast("cable cancelled")
  else
    pending_out = o
    sel_in = nil
    browse = nil
  end
end

-- tap an INPUT: finish the pending cable here; otherwise select its cable,
-- and a second tap on the selected cable unplugs it
local function tap_input(i)
  local jack = i + 44
  if pending_out then
    local old = patch[i]
    patch[i] = { o = pending_out, amt = PATCH_DEFAULT_AMT }
    patch_send(i)
    patch_store()
    local msg = JACK[pending_out + 76][2] .. " > " .. JACK[jack][2]
    local short = msg
    if old and old.o ~= pending_out then
      msg = msg .. ", was " .. JACK[old.o + 76][2]
    end
    sel_in = i
    armed = nil -- a fresh cable needs two more taps to come out again
    pending_out = nil
    browse = nil
    if i == FREQ_MOD_IN and val.mod_depth == 0 then
      toast("now set mod depth (FLT)", 3)
    else
      toast(msg, 1.5, short)
    end
  elseif patch[i] then
    if armed == i then
      local what = JACK[patch[i].o + 76][2] .. " > " .. JACK[jack][2]
      toast("unplugged " .. what, 1.5, "off: " .. what)
      patch[i] = nil
      patch_send(i)
      patch_store()
      sel_in = nil
      armed = nil
    else
      sel_in = i
      armed = i
      browse = nil
    end
  else
    -- empty input, nothing pending: just show what it is
    browse = jack
    sel_in = nil
    armed = nil
  end
end

-- the cable E3 changes: a held or browsed plugged input, else the selected one
local function current_cable()
  if held_jack and is_input(held_jack[1]) and patch[held_jack[1] - 44] then return held_jack[1] - 44 end
  if browse and is_input(browse) and patch[browse - 44] then return browse - 44 end
  return sel_in
end

local function patch_adjust(delta)
  local i = current_cable()
  if not i then return end
  local v = util.clamp(patch[i].amt + delta, -1, 1)
  patch[i].amt = math.floor(v * 100 + 0.5) / 100
  patch_send(i)
  patch_store()
end

-- E2 on the PATCH page: your cables first, then every jack by name
local function patch_browse(dir)
  local items = {}
  for _, i in ipairs(cable_list()) do table.insert(items, { cable = i }) end
  for j = 45, 100 do table.insert(items, { jack = j }) end
  local idx = 0
  for n, it in ipairs(items) do
    if (it.cable and browse == nil and sel_in == it.cable) or (it.jack and browse == it.jack) then
      idx = n
      break
    end
  end
  idx = util.clamp(idx + dir, 1, #items)
  armed = nil
  local it = items[idx]
  if it.cable then sel_in = it.cable; browse = nil
  else browse = it.jack; sel_in = nil end
  ensure_blink()
end

------------------------------------------------------------ patch bay: grid keys, clear all, preset slots

-- hold a jack to READ about it: the screen shows what it is and what it's
-- connected to; letting go after a long hold changes nothing. a quick tap
-- (under 0.4 s) patches, selects or unplugs.
local PREVIEW_TAP = 0.4

local function jack_key(jack, z)
  if z == 1 then
    held_jack = { jack, util.time() }
    page = PATCH_PAGE
    focus_key = nil
  elseif held_jack and held_jack[1] == jack then
    local held = util.time() - held_jack[2]
    held_jack = nil
    if held < PREVIEW_TAP then
      if is_input(jack) then tap_input(jack - 44) else tap_output(jack - 76) end
    end
  end
  ensure_blink()
end

-- row 1, col 8: hold for 1 second to remove every cable (a tap does
-- nothing, so a patch can't be wiped by accident)
local clear_held = false
local clear_clock = nil

local function clear_key(z)
  if z == 1 then
    clear_held = true
    toast("hold: clear cables", 2)
    clear_clock = clock.run(function()
      clock.sleep(1)
      clear_clock = nil
      if clear_held then
        patch_clear_all()
        ensure_blink()
        toast("all cables cleared", 1.5)
        grid_redraw()
      end
    end)
  else
    clear_held = false
    if clear_clock then clock.cancel(clear_clock); clear_clock = nil end
  end
end

-- row 2: preset slots 1-8 = the PSETs 1-8 of the PARAMS menu.
-- tap = load, hold 1 second = save.
local preset_exists = {}
local preset_last = nil
local preset_held = nil -- { slot, saved, clock } while a slot key is down

local function preset_file(n)
  return norns.state.data .. norns.state.shortname .. string.format("-%02d.pset", n)
end

local function preset_scan()
  for n = 1, 8 do preset_exists[n] = util.file_exists(preset_file(n)) end
end

local function preset_key(n, z)
  if z == 1 then
    local h = { slot = n, saved = false }
    preset_held = h
    h.clock = clock.run(function()
      clock.sleep(1)
      h.clock = nil
      if preset_held == h then
        params:write(n, "grid slot " .. n)
        h.saved = true
        preset_exists[n] = true
        preset_last = n
        toast("saved slot " .. n)
        grid_redraw()
      end
    end)
  elseif preset_held and preset_held.slot == n then
    local h = preset_held
    preset_held = nil
    if h.clock then clock.cancel(h.clock); h.clock = nil end
    if not h.saved then
      preset_exists[n] = util.file_exists(preset_file(n)) -- may have changed in PARAMS > PSET
      if preset_exists[n] then
        params:read(n)
        preset_last = n
        toast("loaded slot " .. n)
      else
        toast("slot " .. n .. " empty: hold to save", 2)
      end
    end
  end
end

------------------------------------------------------------ LFO tempo sync
-- one clock coroutine per synced LFO: it sets the rate from the current
-- tempo, waits for the next division boundary, and restarts the LFO there.
-- changing the division or the tempo restarts the coroutine immediately.

local sync_clocks = {}

local function lfo_sync_beats(n)
  local idx = (n == 1) and val.lfo1_sync or val.lfo2_sync
  return SYNC_BEATS[idx + 1]
end

local function lfo_sync_loop(n)
  while true do
    local beats = lfo_sync_beats(n)
    if not beats then return end
    local hz = 1 / (beats * clock.get_beat_sec())
    if n == 1 then engine.lfoRate(hz) else engine.lfo2Rate(hz) end
    clock.sync(beats)
    engine.lfoReset(n)
  end
end

lfo_sync_restart = function(n)
  if sync_clocks[n] then clock.cancel(sync_clocks[n]); sync_clocks[n] = nil end
  if lfo_sync_beats(n) then
    sync_clocks[n] = clock.run(lfo_sync_loop, n)
  elseif n == 1 then
    engine.lfoRate(val.lfo_rate)   -- back to free: the rate knob takes over
  else
    engine.lfo2Rate(val.lfo2_rate)
  end
end

------------------------------------------------------------ PARAMS menu + presets
-- every parameter also lives in norns' PARAMS menu, grouped like the pages,
-- which is what makes presets (PSET save/load), MIDI mapping and the
-- last-session restore work. the script's own pages are unchanged.

local LAST_SESSION = "last_session.pset" -- in the script's data folder

local function change_octave(n, d)
  params:set(pid("osc" .. n .. "_oct"), util.clamp(octave[n] + d, -2, 2))
end

local function toggle_mode()
  params:set(pid("kbd_mode"), unison and 1 or 2)
end

local PARAM_GROUPS = { { "OSC", PAGE_PARAMS[1] }, { "FILTER", PAGE_PARAMS[2] },
  { "FX", PAGE_PARAMS[3] }, { "AMP ENV", PAGE_PARAMS[4] }, { "FILT ENV", PAGE_PARAMS[5] },
  { "LFO", { "lfo_rate", "lfo_shape", "lfo1_sync", "lfo_to_pitch", "lfo2_rate", "lfo2_shape", "lfo2_sync" } },
  { "UTIL", { "att1", "att2", "slew_time", "sh_rate", "sh_glide" } } }

local function build_params()
  params:add_separator(pid("title"), "NEUTRON")
  for gi, grp in ipairs(PARAM_GROUPS) do
    local keys = grp[2]
    params:add_group(pid("group_" .. gi), grp[1], #keys)
    for _, key in ipairs(keys) do
      local p = PARAMS[key]
      if p.zones then
        params:add_option(pid(key), p.label, p.zones, val[key] + 1)
        params:set_action(pid(key), function(i) SET[key](i - 1); screen_dirty() end)
      else
        local warp = (p.scale == "log") and "exp" or "lin"
        params:add_control(pid(key), p.label,
          controlspec.new(p.lo, p.hi, warp, 0, val[key], p.unit or ""))
        params:set_action(pid(key), function(v) SET[key](v); screen_dirty() end)
      end
    end
  end
  params:add_group(pid("group_kbd"), "KEYBOARD", 3)
  params:add_number(pid("osc1_oct"), "osc1 octave", -2, 2, 0)
  params:set_action(pid("osc1_oct"), function(v)
    octave[1] = v; retune_sounding(); screen_dirty(); grid_redraw()
  end)
  params:add_number(pid("osc2_oct"), "osc2 octave", -2, 2, 0)
  params:set_action(pid("osc2_oct"), function(v)
    octave[2] = v; retune_sounding(); screen_dirty(); grid_redraw()
  end)
  params:add_option(pid("kbd_mode"), "mode", { "PARA", "UNI" }, 1)
  params:set_action(pid("kbd_mode"), function(i)
    unison = (i == 2); panic(); screen_dirty(); grid_redraw()
  end)
  -- the patch cables: saved with every preset, hidden from the menu
  params:add_text(pid("jacks"), "patch cables", "")
  params:set_action(pid("jacks"), function(str)
    patch_load_string(str); ensure_blink(); screen_dirty(); grid_redraw()
  end)
  params:hide(pid("jacks"))
  params_ready = true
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

local function text_width(str)
  local ok, w = pcall(screen.text_extents, str)
  if ok and type(w) == "number" then return w end
  return #str * 5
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
-- left half (cols 1-8): buttons, preset slots, two keyboards.
-- right half (cols 10-16): the patch panel. column 9 stays dark.
-- parameter editing lives on the screen.

function grid_redraw()
  g:all(0)

  -- row 1: octave buttons (dim at the end of their range), HOLD, mode,
  -- panic, clear-all-cables
  g:led(1, 1, octave[1] > -2 and 8 or 2)
  g:led(2, 1, octave[1] < 2 and 8 or 2)
  g:led(3, 1, octave[2] > -2 and 8 or 2)
  g:led(4, 1, octave[2] < 2 and 8 or 2)
  g:led(5, 1, hold and 15 or 4)
  g:led(6, 1, unison and 15 or 4)
  g:led(7, 1, 6)
  g:led(8, 1, clear_held and 15 or 3)

  -- row 2: preset slots. saved = dim, last loaded/saved = bright, held = full
  for n = 1, 8 do
    local lvl = 0
    if preset_exists[n] then lvl = 4 end
    if preset_last == n then lvl = 11 end
    if preset_held and preset_held.slot == n then lvl = 15 end
    g:led(n, 2, lvl)
  end

  -- keyboards: the root bright, the fifth medium, the rest dim -- the same
  -- in every octave. the sounding key is full, and blinks gently with HOLD.
  local active_level = 15
  if hold then active_level = (anim.phase % 12 < 6) and 15 or 9 end
  for voice = 1, 2 do
    for k = 0, 15 do
      local rel = k % 12
      local x, y = kbd_pos(voice, k)
      g:led(x, y, (rel == 0 and 11) or (rel == 7 and 6) or 2)
    end
    local k = unison and unison_held_k or held_k[voice]
    if k then
      local x, y = kbd_pos(voice, k)
      g:led(x, y, active_level)
    end
  end

  -- patch panel: only patched jacks light up.
  --   plugged input: brighter with its amount, full when selected
  --   output with cables: medium, brighter when it feeds the selected cable
  --   while an output waits for its input it blinks, and free inputs glow
  --   a jack picked with E2 blinks; a held jack is bright
  local blink = blink_on()
  for jack = 45, 100 do
    local x, y = jack_pos(jack)
    local lvl = 0
    if is_input(jack) then
      local i = jack - 44
      if patch[i] then
        lvl = 4 + math.floor(math.abs(patch[i].amt) * 7 + 0.5)
        if sel_in == i then lvl = 15 end
      elseif guiding() then
        lvl = glow_level()
      end
    else
      local o = jack - 76
      if out_used(o) then lvl = 6 end
      if sel_in and patch[sel_in] and patch[sel_in].o == o then lvl = 11 end
      if pending_out == o then lvl = blink and 15 or 3 end
    end
    if browse == jack then lvl = blink and 13 or 1 end
    if held_jack and held_jack[1] == jack then lvl = 13 end
    g:led(x, y, lvl)
  end

  g:refresh()
end

local function grid_key(x, y, z)
  if x <= 8 and y == 1 then
    if z == 1 then
      if x == 1 then change_octave(1, -1)
      elseif x == 2 then change_octave(1, 1)
      elseif x == 3 then change_octave(2, -1)
      elseif x == 4 then change_octave(2, 1)
      elseif x == 5 then
        hold = not hold
        if not hold then panic() end
      elseif x == 6 then
        toggle_mode() -- (the mode change panics: no stuck notes across it)
      elseif x == 7 then
        panic()
      end
    end
    if x == 8 then clear_key(z) end
    redraw()
  elseif x <= 8 and y == 2 then
    preset_key(x, z)
    redraw()
  elseif x <= 8 and y >= 5 then
    local voice, k = kbd_key(x, y)
    if z == 1 then kbd_press(voice, k) else kbd_release(voice, k) end
  elseif x >= 10 then
    local jack = pos_jack(x, y)
    if jack then jack_key(jack, z) end
    redraw()
  end
  grid_redraw()
end

------------------------------------------------------------ norns lifecycle

function init()
  g.key = grid_key
  build_params()
  preset_scan()
  -- keep the grid's slot lights right when presets are saved or deleted
  -- in PARAMS > PSET (the file removal runs in the background, so a
  -- deleted slot is marked empty directly)
  params.action_write = function(_, _, number)
    local n = tonumber(number)
    if n and n >= 1 and n <= 8 then preset_exists[n] = true; grid_redraw() end
  end
  params.action_delete = function(_, _, number)
    local n = tonumber(number)
    if n and n >= 1 and n <= 8 then
      preset_exists[n] = false
      if preset_last == n then preset_last = nil end
      grid_redraw()
    end
  end
  -- restore the last session if there is one (values only, quietly), then
  -- push every value to the engine once
  local last = norns.state.data .. LAST_SESSION
  if util.file_exists(last) then params:read(last, true) end
  params:bang()
  -- a tempo change re-times any synced LFO straight away
  clock.tempo_change_handler = function()
    if lfo_sync_beats(1) then lfo_sync_restart(1) end
    if lfo_sync_beats(2) then lfo_sync_restart(2) end
  end
  focus_key = page_focus_list(page)[1]
  rebuild_help_lines()

  start_t = util.time()
  last_poll_t = start_t
  engine_poll = poll.set("neutron_cpu", function(v)
    dsp_load = v
    last_poll_t = util.time()
  end)
  if engine_poll then
    engine_poll.time = 1
    engine_poll:start()
  end
  -- once a second: is the engine still talking? (4 s grace after loading)
  status_metro = metro.init(function()
    local now = util.time()
    local ok = engine_poll ~= nil and (now - last_poll_t) < 3.5
    if now - start_t < 4 then ok = true end
    local changed = ok ~= engine_ok
    engine_ok = ok
    if toast_text and now >= toast_until then toast_text = nil; changed = true end
    if changed or page == PATCH_PAGE then redraw() end
  end, 1)
  status_metro:start()

  grid_redraw()
  redraw()
end

-- leaving the script: remember everything for next time
function cleanup()
  if params_ready then params:write(norns.state.data .. LAST_SESSION, "last session") end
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
  if k1_down and (n == 2 or n == 3) then
    -- hold K1: E2 = osc1 octave, E3 = osc2 octave (same as the grid's
    -- row 1 octave buttons; sounding notes move with it)
    change_octave(n - 1, d > 0 and 1 or -1)
    redraw()
    return
  end
  if page == PATCH_PAGE and (n == 2 or n == 3) then
    -- E2 goes through your cables, then every jack by name; E3 sets the
    -- selected cable's amount (0.01 per click)
    if n == 2 then patch_browse(d > 0 and 1 or -1) else patch_adjust(d * 0.01) end
    redraw()
    grid_redraw()
    return
  end
  if n == 1 then
    page = util.clamp(page + (d > 0 and 1 or -1), 1, #PAGES)
    focus_key = page_focus_list(page)[1]
    if page ~= PATCH_PAGE and browse then
      browse = nil -- the "find a jack" blink belongs to the PATCH page
      ensure_blink()
      grid_redraw()
    end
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

------------------------------------------------------------ live modulation view
-- a parameter that something is moving (a cable, or a built-in modulation
-- like mod depth or the filter envelope) is marked "~" on its page, its
-- page tab is underlined, and a bar on the right shows the engine's real
-- value 15 times a second: dim tick = where the knob is, bright = live.

local live = { val = {}, polls = {}, metro = nil }
live.IDX = { lfo_rate = 1, lfo_shape = 2, att1 = 3,
  osc1_fine = 4, osc1_shape = 5, osc1_pw = 6,
  osc2_fine = 7, osc2_shape = 8, osc2_pw = 9,
  cutoff = 10, resonance = 11, delay_time = 12, output_level = 13 }
live.POLL = { "neutron_mod_lrate", "neutron_mod_lshape", "neutron_mod_att1",
  "neutron_mod_pitch1", "neutron_mod_shape1", "neutron_mod_pw1",
  "neutron_mod_pitch2", "neutron_mod_shape2", "neutron_mod_pw2",
  "neutron_mod_cutoff", "neutron_mod_res", "neutron_mod_dtime", "neutron_mod_vca" }

function live.plugged(jack) return patch[jack - 44] ~= nil end

-- is this parameter being moved right now? (and by what kind of thing)
function live.modulated(key)
  if key == "cutoff" then
    -- FREQ MOD always has a source (the LFO, or its cable) once mod depth
    -- isn't 0; the filter envelope and key tracking move it too
    return val.mod_depth ~= 0 or val.filt_env_amt ~= 0 or val.key_track_amt ~= 0
  elseif key == "osc1_fine" then return live.plugged(45) or live.plugged(47) or val.lfo_to_pitch > 0
  elseif key == "osc2_fine" then return live.plugged(46) or live.plugged(47) or val.lfo_to_pitch > 0
  elseif key == "osc1_shape" then return live.plugged(49)
  elseif key == "osc2_shape" then return live.plugged(50)
  elseif key == "osc1_pw" then return live.plugged(51)
  elseif key == "osc2_pw" then return live.plugged(52)
  elseif key == "resonance" then return live.plugged(55)
  elseif key == "delay_time" then return live.plugged(60)
  elseif key == "output_level" then return live.plugged(58) -- VCA CV moves the volume
  elseif key == "lfo_rate" then return live.plugged(65)
  elseif key == "lfo_shape" then return live.plugged(66)
  elseif key == "att1" then return live.plugged(70)
  end
  return false
end

function live.page_modulated(p)
  for _, key in ipairs(PAGE_PARAMS[p] or {}) do
    if live.modulated(key) then return true end
  end
  return false
end

-- start the polls the current page needs, stop the rest
function live.live_sync(show)
  local want = {}
  if show then
    for _, key in ipairs(PAGE_PARAMS[page] or {}) do
      if live.IDX[key] and live.modulated(key) then want[live.IDX[key]] = true end
    end
  end
  local any = false
  for i = 1, #live.POLL do
    if want[i] and not live.polls[i] then
      local p = poll.set(live.POLL[i], function(v) live.val[i] = v end)
      if p then
        p.time = 1 / 15
        p:start()
        live.polls[i] = p
      end
    elseif live.polls[i] and not want[i] then
      live.polls[i]:stop()
      live.polls[i] = nil
      live.val[i] = nil
    end
    if live.polls[i] then any = true end
  end
  if any then
    if not live.metro then
      live.metro = metro.init(function() if redraw then redraw() end end, 1 / 15, -1)
    end
    live.metro:start()
  elseif live.metro then
    live.metro:stop()
  end
end

-- 0..1 position on the bar: fine-tune rows show the pitch offset over
-- +-2 semitones (the knob's cents on the same scale), output shows the
-- VCA CV level times the output knob, the rest use the knob's own range
function live.knob_frac(key)
  if key == "osc1_fine" or key == "osc2_fine" then return util.clamp(0.5 + (val[key] / 100) / 4, 0, 1) end
  return util.clamp(frac_from_value(key, val[key]), 0, 1)
end
function live.live_frac(key, v)
  if key == "osc1_fine" or key == "osc2_fine" then return util.clamp(0.5 + v / 4, 0, 1) end
  if key == "output_level" then v = val.output_level * v end
  local p = PARAMS[key]
  return util.clamp(frac_from_value(key, util.clamp(v, p.lo, p.hi)), 0, 1)
end

function live.draw_live_bar(key, y)
  local x0, w = 100, 24
  screen.level(2)
  screen.rect(x0, y - 3, w, 1)
  screen.fill()
  screen.level(6)
  screen.rect(x0 + math.floor(live.knob_frac(key) * (w - 1) + 0.5), y - 5, 1, 5)
  screen.fill()
  local v = live.val[live.IDX[key]]
  if v then
    screen.level(15)
    screen.rect(x0 + math.floor(live.live_frac(key, v) * (w - 2) + 0.5), y - 6, 2, 7)
    screen.fill()
  end
end

------------------------------------------------------------ PATCH page
-- left: a map of the panel (dots = jacks, lines = cables), laid out like the
-- grid's columns 10-16. right: words -- the jack you hold, pick or are
-- patching from, or the selected cable, or a short how-to.

local MAP_X, MAP_Y, MAP_STEP = 2, 23, 5 -- top-left dot, spacing in pixels
local INFO_X, INFO_W = 41, 87            -- text pane to the right of the map
local INFO_Y, INFO_LINE, INFO_LINES = 26, 7, 6

local function map_xy(jack)
  local gx, gy = jack_pos(jack)
  local col = gx - 10
  if col >= 4 then col = col + 0.4 end -- small gap between inputs and outputs
  return MAP_X + math.floor(col * MAP_STEP + 0.5), MAP_Y + (gy - 1) * MAP_STEP
end

-- pick the long name if it fits the pane, else the short one
local function fit(long, short, w)
  if text_width(long) <= (w or INFO_W) then return long end
  return short
end

local function cable_text(i)
  local o = patch[i].o
  local long = jack_name(o + 76) .. " > " .. jack_name(i + 44)
  local short = JACK[o + 76][2] .. " > " .. JACK[i + 44][2]
  return fit(long, short)
end

-- the lines of the text pane: { text, level, prio }. if the wrapped text
-- doesn't fit, the highest prio numbers are dropped first (1 = keep always)
local function info_for_jack(jack, lines)
  local name, desc = JACK[jack][1], JACK[jack][3]
  if is_input(jack) then
    local i = jack - 44
    local c = patch[i]
    table.insert(lines, { name .. " (in)", 15, 1 })
    table.insert(lines, { desc, 6, 3 })
    if c then
      local a = " " .. amt_text(c.amt)
      table.insert(lines, { "from " .. fit(jack_name(c.o + 76) .. a, JACK[c.o + 76][2] .. a), 12, 2 })
      local d = cable_depth_text(i)
      if d then table.insert(lines, { d, 12, 4 }) end
      if NORMAL[jack] then table.insert(lines, { "replaces " .. NORMAL[jack], 6, 6 }) end
    else
      table.insert(lines, { NORMAL[jack] and ("normal: " .. NORMAL[jack]) or "no cable", 8, 2 })
    end
    local hint
    if pending_out then hint = c and "tap: replace it" or "tap: plug in here"
    elseif c and armed == i then hint = "tap again: unplug"
    elseif c then hint = "2 taps: unplug"
    else hint = "tap an output first" end
    table.insert(lines, { hint, pending_out and 15 or 4, 5 })
  else
    local o = jack - 76
    table.insert(lines, { name .. " (out)", 15, 1 })
    table.insert(lines, { desc, 6, 3 })
    local t = out_targets(o)
    if #t == 0 then
      table.insert(lines, { "no cables", 8, 2 })
    else
      local names = {}
      for _, i in ipairs(t) do table.insert(names, JACK[i + 44][2]) end
      table.insert(lines, { "to " .. table.concat(names, ", "), 12, 2 })
    end
    if pending_out == o then
      table.insert(lines, { "tap a glowing input", 15, 1 })
      table.insert(lines, { "(here again: cancel)", 4, 5 })
    else
      table.insert(lines, { "tap: start a cable", 4, 5 })
    end
  end
end

local function info_lines()
  local lines = {}
  local focus = (held_jack and held_jack[1]) or (pending_out and pending_out + 76) or browse
  if focus then
    info_for_jack(focus, lines)
  elseif sel_in and patch[sel_in] then
    local c = patch[sel_in]
    local jack = sel_in + 44
    table.insert(lines, { cable_text(sel_in), 15, 1 })
    table.insert(lines, { "amount " .. amt_text(c.amt), 12, 1 })
    local d = cable_depth_text(sel_in)
    table.insert(lines, { d or "", 12, 2, bar = (d == nil) })
    if NORMAL[jack] then table.insert(lines, { "replaces " .. NORMAL[jack], 6, 4 }) end
    table.insert(lines, { "E3 amt  E2 next", 4, 3 })
    if armed == sel_in then table.insert(lines, { "tap again: unplug", 15, 1 })
    else table.insert(lines, { "2 taps: unplug", 4, 3 }) end
  else
    local n = #cable_list()
    table.insert(lines, { n .. (n == 1 and " cable" or " cables") .. "  dsp " ..
      (dsp_load and string.format("%d%%", math.floor(dsp_load + 0.5)) or "--"), 10, 1 })
    table.insert(lines, { "tap an output,", 6, 1 })
    table.insert(lines, { "then an input", 6, 1 })
    table.insert(lines, { "hold jack: info", 6, 2 })
    table.insert(lines, { "E2: find a jack", 6, 2 })
  end
  return lines
end

-- wrap every line to the pane, then drop low-priority lines until it fits
local function info_rows()
  local lines = info_lines()
  while true do
    local rows, worst, worst_n = {}, 0, nil
    for n, l in ipairs(lines) do
      if l.bar then
        table.insert(rows, l)
      else
        for _, w in ipairs(wrap_text_line(l[1], INFO_W)) do table.insert(rows, { w, l[2] }) end
      end
      if l[3] > 1 and l[3] >= worst then worst, worst_n = l[3], n end
    end
    if #rows <= INFO_LINES or not worst_n then return rows end
    table.remove(lines, worst_n)
  end
end

local function draw_patch_page()
  local blink = blink_on()
  local focus = (held_jack and held_jack[1]) or browse

  -- faint guide between the inputs and the outputs
  screen.level(1)
  screen.move(MAP_X + 18, MAP_Y - 2)
  screen.line_rel(0, 8 * MAP_STEP)
  screen.stroke()

  -- cables first, so the jacks draw on top of their ends
  for _, i in ipairs(cable_list()) do
    local x1, y1 = map_xy(i + 44)
    local x2, y2 = map_xy(patch[i].o + 76)
    screen.level(sel_in == i and 15 or (3 + math.floor(math.abs(patch[i].amt) * 4 + 0.5)))
    screen.move(x1 + 0.5, y1 + 0.5)
    screen.line(x2 + 0.5, y2 + 0.5)
    screen.stroke()
  end

  for jack = 45, 100 do
    local x, y = map_xy(jack)
    local used = (is_input(jack) and patch[jack - 44]) or ((not is_input(jack)) and out_used(jack - 76))
    if jack == focus or (pending_out and jack == pending_out + 76) then
      if jack ~= focus and not blink then
        screen.level(4)
      else
        screen.level(15)
      end
      screen.rect(x - 1, y - 1, 3, 3)
      screen.fill()
    elseif used then
      screen.level(12)
      screen.rect(x, y, 2, 2)
      screen.fill()
    elseif guiding() and is_input(jack) then
      screen.level(5) -- free inputs glow while a cable waits for its end
      screen.rect(x, y, 1, 1)
      screen.fill()
    else
      screen.level(2)
      screen.rect(x, y, 1, 1)
      screen.fill()
    end
  end

  -- the text pane, every line wrapped to the measured width
  local rows = info_rows()
  for n = 1, math.min(#rows, INFO_LINES) do
    local r = rows[n]
    local y = INFO_Y + (n - 1) * INFO_LINE
    if r.bar then
      -- amount bar for a cable without a unit: grows right for +, left for -
      local a = patch[sel_in].amt
      local cx, half = INFO_X + 40, 38
      screen.level(3)
      screen.rect(cx - half, y - 3, half * 2, 2)
      screen.fill()
      screen.level(15)
      local w = math.max(1, math.floor(math.abs(a) * half + 0.5))
      screen.rect(a >= 0 and cx or (cx - w), y - 4, w, 4)
      screen.fill()
    else
      screen.level(r[2])
      screen.move(INFO_X, y)
      screen.text(r[1])
    end
  end
end

local function draw_toast()
  if toast_text and util.time() < toast_until then
    screen.level(15)
    screen.rect(0, 55, 128, 9)
    screen.fill()
    screen.level(0)
    screen.move(64, 62)
    local t = toast_text
    if toast_short and text_width(t) > 124 then t = toast_short end
    screen.text_center(t)
  end
end

-- drawn over every page (except the manual) when the engine isn't responding
local function draw_engine_warning()
  if engine_ok then return end
  screen.level(0)
  screen.rect(6, 24, 116, 32)
  screen.fill()
  screen.level(15)
  screen.rect(6.5, 24.5, 115, 31)
  screen.stroke()
  screen.move(64, 34)
  screen.text_center("NO SOUND ENGINE")
  screen.level(10)
  screen.move(64, 43)
  screen.text_center("restart norns:")
  screen.move(64, 51)
  screen.text_center("SYSTEM > RESTART")
end

function redraw()
  screen.clear()
  -- live values only for the parameter pages (not the manual or PATCH)
  live.live_sync(not help_visible and page ~= PATCH_PAGE)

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

  -- top bar: a solid white strip with dark text (the look of the early
  -- versions), every page visible as a tab, the current one inverted (dark
  -- block, white text). tab spacing is computed from MEASURED text widths.
  screen.level(15)
  screen.rect(0, 0, 128, 10)
  screen.fill()
  local widths, total = {}, 0
  for i, label in ipairs(PAGE_TABS) do
    widths[i] = text_width(label)
    total = total + widths[i]
  end
  -- if the real font is wider than expected and the tabs wouldn't fit,
  -- fall back to one-letter tabs rather than running off the edge
  local tabs = PAGE_TABS
  if total + #tabs * 2 > 128 then
    tabs = { "O", "F", "X", "A", "E", "M", "P" }
    total = 0
    for i, label in ipairs(tabs) do widths[i] = text_width(label); total = total + widths[i] end
  end
  local gap = math.max(0, math.floor((128 - total) / #tabs))
  local tx = math.floor(gap / 2)
  for i, label in ipairs(tabs) do
    if i == page then
      screen.level(0)
      screen.rect(tx - math.floor(gap / 2), 0, widths[i] + gap, 10)
      screen.fill()
      screen.level(15)
    else
      screen.level(0)
    end
    screen.move(tx, 8)
    screen.text(label)
    if live.page_modulated(i) then
      -- underlined tab: something on that page is being modulated
      screen.rect(tx, 9, widths[i], 1)
      screen.fill()
    end
    tx = tx + widths[i] + gap
  end

  -- status line: root note, each oscillator's octave, HLD, a small
  -- breathing dot while notes sound, and the keyboard mode (UNI / PARA).
  screen.level(15)
  screen.move(0, 18)
  screen.text(PARAMS.root.zones[val.root + 1])
  screen.move(20, 18)
  screen.text("1:" .. (octave[1] >= 0 and "+" or "") .. octave[1])
  screen.move(50, 18)
  screen.text("2:" .. (octave[2] >= 0 and "+" or "") .. octave[2])
  if hold then
    screen.move(80, 18)
    screen.text("HLD")
  end
  if anim.on then
    local r = 1 + (math.sin(anim.phase * 0.3) + 1) * 0.6
    screen.circle(101, 15, r)
    screen.fill()
  end
  screen.move(128, 18)
  screen.text_right(unison and "UNI" or "PARA")

  if page == PATCH_PAGE then
    draw_patch_page()
    draw_toast()
    draw_engine_warning()
    screen.update()
    return
  end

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
    -- thin scrollbar on the right edge (the top bar is white now, so no
    -- text counter up there): dim track, bright thumb.
    local top, h = 21, 42
    screen.level(2)
    screen.rect(126, top, 2, h)
    screen.fill()
    local th = math.max(4, math.floor(h * MAX_VISIBLE / #list))
    local ty = top + math.floor((h - th) * scroll / (#list - MAX_VISIBLE))
    screen.level(15)
    screen.rect(126, ty, 2, th)
    screen.fill()
  end

  for i = 1 + scroll, math.min(#list, scroll + MAX_VISIBLE) do
    local key = list[i]
    local p = PARAMS[key]
    local row = i - scroll
    local y = 18 + row * 7
    local focused = (key == focus_key)
    local moving = live.modulated(key)
    screen.level((focused and 15) or (moving and 10) or 5)
    screen.move(0, y)
    screen.text((focused and ">" or " ") .. (moving and "~" or " ") .. p.label)

    local vtext
    local synced = (key == "lfo_rate" and val.lfo1_sync > 0) or (key == "lfo2_rate" and val.lfo2_sync > 0)
    if synced then
      -- the clock sets this rate: show the division instead of the knob
      vtext = "=" .. SYNC_NAMES[(key == "lfo_rate" and val.lfo1_sync or val.lfo2_sync) + 1]
    elseif p.zones then
      vtext = p.zones[val[key] + 1] or "?"
    elseif p.unit == "hz" then
      local v = val[key]
      if (key == "lfo_rate" or key == "lfo2_rate") and v < 0.05 then
        -- very slow: show how long one cycle takes, easier to read than 0.004hz
        local sec = 1 / v
        vtext = (sec < 100) and string.format("%.0fs", sec) or string.format("%.1fm", sec / 60)
      else
        local av = math.abs(v)
        local fmt = (av < 10 and "%.2f%s") or (av < 100 and "%.1f%s") or "%.0f%s"
        vtext = string.format(fmt, v, p.unit)
      end
    else
      vtext = string.format("%.2f%s", val[key], p.unit or "")
    end
    screen.move(64, y)
    screen.text(vtext)

    local lv = moving and live.IDX[key] and live.val[live.IDX[key]]
    if key == "osc1_shape" or key == "osc2_shape" then
      -- the wave morphs live when a cable moves the shape
      draw_wave_icon(100, y - 6, 24, 7, lv and util.clamp(lv, 0, 3) or val[key])
    elseif key == "cutoff" then
      -- the filter curve follows the real, modulated cutoff
      local c = lv and util.clamp(lv, PARAMS.cutoff.lo, PARAMS.cutoff.hi) or val.cutoff
      local r = (live.val[live.IDX.resonance] and live.modulated("resonance")) and live.val[live.IDX.resonance] or val.resonance
      draw_filter_curve(100, y - 6, 24, 7, val.filter_mode, frac_from_value("cutoff", c), r)
    elseif moving and live.IDX[key] then
      live.draw_live_bar(key, y)
    elseif key == "lfo_rate" or key == "lfo2_rate" then
      -- the LFOs always run, but one with no depth and no cable can't be
      -- heard: mark it "idle" next to its rate instead of looking broken
      local idle
      if key == "lfo_rate" then
        -- heard through: the > pitch depth, FREQ MOD's normal (when nothing
        -- is plugged into it and mod depth isn't 0), or a cable from LFO/LFO UNI
        idle = val.lfo_to_pitch == 0
          and not (patch[FREQ_MOD_IN] == nil and val.mod_depth ~= 0)
          and not out_used(LFO_OUT) and not out_used(LFO_UNI_OUT)
      else
        idle = not out_used(ASSIGN_OUT) -- LFO2 only comes out of ASSIGN
      end
      if idle then
        screen.level(4)
        screen.move(124, y)
        screen.text_right("idle")
      end
    end
  end

  draw_toast()
  draw_engine_warning()
  screen.update()
end
