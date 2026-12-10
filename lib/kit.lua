-- the band's voices: what the engine plays, where each sits, and how loud.
--
-- Placed as the audience hears a kit: the hi-hat and the crash to the left,
-- the ride and the floor tom to the right, the kick and the snare in the
-- middle. The gains were set by measuring each voice alone, struck at 0.9
-- in the browser, its energy over 600 ms against the kick's; g808 is the
-- same for the 808 samples, which sit differently (their snare 9 dB under
-- the kick, their crash above it).

local K = {}

K.VOICES = {
  { id = "kick", name = "kick", index = 0, pan = 0, gain = 0.95, g808 = 0.87, gm = 36, group = "kick" },
  { id = "snare", name = "snare", index = 1, pan = 0.04, gain = 0.85, g808 = 2, gm = 38, group = "snare" },
  { id = "rim", name = "cross-stick", index = 2, pan = 0.04, gain = 0.48, g808 = 2.2, gm = 37, group = "snare" },
  { id = "hat", name = "hi-hat", index = 3, pan = -0.32, gain = 0.78, g808 = 1.55, gm = 42, group = "hats" },
  { id = "open", name = "open hat", index = 4, pan = -0.32, gain = 0.5, g808 = 1.5, gm = 46, group = "hats" },
  { id = "pedal", name = "pedal hat", index = 5, pan = -0.32, gain = 0.8, g808 = 1.35, gm = 44, group = "hats" },
  { id = "tom1", name = "high tom", index = 6, pan = -0.15, gain = 0.75, g808 = 1.25, gm = 50, group = "toms" },
  { id = "tom2", name = "mid tom", index = 7, pan = 0.1, gain = 0.75, g808 = 1.4, gm = 47, group = "toms" },
  { id = "tom3", name = "floor tom", index = 8, pan = 0.38, gain = 0.64, g808 = 1.25, gm = 41, group = "toms" },
  { id = "crash", name = "crash", index = 9, pan = -0.4, gain = 0.7, g808 = 0.66, gm = 49, group = "cymbals" },
  { id = "ride", name = "ride", index = 10, pan = 0.42, gain = 0.6, g808 = 0.85, gm = 51, group = "cymbals" },
  { id = "bell", name = "ride bell", index = 11, pan = 0.42, gain = 0.55, g808 = 1, gm = 53, group = "cymbals" },
  { id = "clap", name = "clap", index = 12, pan = 0.08, gain = 1.07, g808 = 0.5, gm = 39, group = "perc" },
  { id = "tamb", name = "tambourine", index = 13, pan = 0.5, gain = 0.28, g808 = 1.9, gm = 54, group = "perc" },
  { id = "shaker", name = "shaker", index = 14, pan = -0.5, gain = 0.45, g808 = 1.5, gm = 70, group = "perc" },
  { id = "cowbell", name = "cowbell", index = 15, pan = 0.3, gain = 0.42, g808 = 0.74, gm = 56, group = "perc" },
}
K.BY = {}
for _, v in ipairs(K.VOICES) do K.BY[v.id] = v end

K.BASS = 16
K.BASS_PAN = 0
K.BASS_GAIN = 0.8
-- the three bass sounds as loud as each other (finger, synth, sub; measured)
K.BASS_SOUND_GAIN = { 0.79, 1.58, 0.89 }

K.KITS = { "modelled", "808 samples" }
K.BASS_SOUNDS = { "finger", "synth", "sub" }

-- the mix groups, each a level
K.GROUPS = {
  { id = "kick", name = "kick" },
  { id = "snare", name = "snare" },
  { id = "hats", name = "hi-hat" },
  { id = "toms", name = "toms" },
  { id = "cymbals", name = "cymbals" },
  { id = "perc", name = "percussion" },
  { id = "bass", name = "bass" },
}

return K
