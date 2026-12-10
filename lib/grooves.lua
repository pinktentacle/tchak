-- the grooves the drummer knows, by style.
--
-- A groove is a bar: what the kick, the snare and the hi-hat play on each
-- pulse (16 to the bar, or 12: the triplets of a shuffle). These are the
-- common patterns every drum method teaches, written here in our own
-- notation; none is taken from a record.
--
--   kick   x a stroke, X accented
--   snare  x a stroke, X accented, g a ghost note, r a cross-stick
--   hat    x closed, X accented, o open, p the foot
--
-- A style says how the band around the drums plays: the kit, the swing of
-- its sixteenths, the bass's way and its chords (scale degrees, a chord a
-- bar over the four bars of a phrase), the percussion and from which
-- energy each joins in.

local G = {}

G.STYLES = {
  { id = "rock", name = "rock / pop", kit = 1, swing = 0, bass = "eighths", scale = "major",
    progs = { { 1, 5, 6, 4 }, { 1, 4, 1, 5 }, { 1, 7, 4, 1 } }, perc = { tamb = 0.55 }, tempo = 112 },
  { id = "funk", name = "funk / soul", kit = 1, swing = 0.1, bass = "funk", scale = "dorian",
    progs = { { 1, 1, 1, 4 }, { 1, 4, 1, 4 } }, perc = { tamb = 0.6, cowbell = 0.8 }, tempo = 100 },
  { id = "hiphop", name = "hip-hop", kit = 1, swing = 0.45, bass = "kick", scale = "minor",
    progs = { { 1, 1, 6, 7 }, { 1, 4, 1, 5 } }, perc = { shaker = 0.6, clap = 0.7 }, tempo = 90 },
  { id = "house", name = "house / disco", kit = 2, swing = 0.12, bass = "offbeat", scale = "minor",
    progs = { { 1, 6, 3, 7 }, { 1, 1, 4, 4 } }, perc = { clap = 0, shaker = 0.45, tamb = 0.75 }, tempo = 122 },
  { id = "break", name = "breakbeat", kit = 1, swing = 0.12, bass = "kick", scale = "minor",
    progs = { { 1, 1, 1, 7 }, { 1, 1, 4, 5 } }, perc = { tamb = 0.6 }, tempo = 104 },
  { id = "reggae", name = "reggae", kit = 1, swing = 0.35, bass = "drop", scale = "minor",
    progs = { { 1, 4, 1, 4 }, { 1, 7, 1, 7 } }, perc = { shaker = 0.5 }, tempo = 76 },
  { id = "shuffle", name = "shuffle / blues", kit = 1, swing = 0, bass = "walk", scale = "major",
    progs = { { 1, 4, 1, 5 }, { 1, 1, 4, 1 } }, perc = { tamb = 0.6 }, tempo = 96 },
  { id = "latin", name = "latin", kit = 1, swing = 0, bass = "bossa", scale = "major",
    progs = { { 2, 5, 1, 1 }, { 1, 6, 2, 5 } }, perc = { shaker = 0.4, cowbell = 0.7 }, tempo = 120 },
  { id = "half", name = "half-time", kit = 2, swing = 0.2, bass = "sub", scale = "minor",
    progs = { { 1, 1, 6, 5 }, { 1, 1, 4, 3 } }, perc = { clap = 0.4 }, tempo = 140 },
}
G.STYLE_BY = {}
for i, s in ipairs(G.STYLES) do s.index = i; G.STYLE_BY[s.id] = s end

local E16 = "x.x.x.x.x.x.x.x."
local S16 = "XxXxXxXxXxXxXxXx"
local Q16 = "x...x...x...x..."

G.LIST = {
  -- rock / pop
  { id = "backbeat", name = "backbeat", style = "rock", P = 16,
    k = "x.......x.......", s = "....x.......x...", h = E16 },
  { id = "rock2", name = "rock", style = "rock", P = 16,
    k = "x.......x.x.....", s = "....x.......x...", h = E16 },
  { id = "pop", name = "pop", style = "rock", P = 16,
    k = "x.....x.x.......", s = "....x.......x...", h = E16 },
  { id = "rock3", name = "push", style = "rock", P = 16,
    k = "x......xx.......", s = "....x.......x...", h = E16 },
  { id = "drive", name = "driving", style = "rock", P = 16,
    k = "x.x.....x.x.....", s = "....x.......x...", h = E16 },
  -- funk / soul
  { id = "funk1", name = "funk", style = "funk", P = 16,
    k = "x.x.......x..x..", s = "....x..g.g..x..g", h = S16 },
  { id = "funk2", name = "funk two", style = "funk", P = 16,
    k = "x.....x...x..x..", s = "....x..g.g..x...", h = S16 },
  { id = "funk3", name = "open funk", style = "funk", P = 16,
    k = "x..x......x.....", s = "....x..g.g..x..g", h = "XxXxXxXoXxXxXxXo" },
  { id = "soul", name = "soul", style = "funk", P = 16,
    k = "x.....x.x.......", s = "....x.......x...", h = E16 },
  -- hip-hop
  { id = "boombap", name = "boom bap", style = "hiphop", P = 16,
    k = "x......x..x.....", s = "....x.......x...", h = E16 },
  { id = "boombap2", name = "boom bap two", style = "hiphop", P = 16,
    k = "x.........x.x...", s = "....x.......x..g", h = E16 },
  { id = "laidback", name = "laid back", style = "hiphop", P = 16,
    k = "x......x.x......", s = "....x.......x...", h = E16 },
  -- house / disco
  { id = "floor", name = "four on the floor", style = "house", P = 16,
    k = "x...x...x...x...", s = "....x.......x...", h = "..o...o...o...o." },
  { id = "disco", name = "disco", style = "house", P = 16,
    k = "x...x...x...x...", s = "....x.......x...", h = "x.o.x.o.x.o.x.o." },
  { id = "twostep", name = "two-step", style = "house", P = 16,
    k = "x......x..x.....", s = "....x.......x...", h = "..x...x...x...x." },
  -- breakbeat
  { id = "break1", name = "breakbeat", style = "break", P = 16,
    k = "x.x.......x.....", s = "....x..x.x..x...", h = E16 },
  { id = "break2", name = "breakbeat two", style = "break", P = 16,
    k = "x.x...x...xx....", s = "....x.......x..x", h = E16 },
  { id = "dnb", name = "two-step break", style = "break", P = 16,
    k = "x.........x.....", s = "....x.......x...", h = E16 },
  -- reggae
  { id = "onedrop", name = "one drop", style = "reggae", P = 16,
    k = "........x.......", s = "........r.......", h = E16 },
  { id = "steppers", name = "steppers", style = "reggae", P = 16,
    k = "x...x...x...x...", s = "........r.......", h = "..x...x...x...x." },
  { id = "rockers", name = "rockers", style = "reggae", P = 16,
    k = "x.......x.......", s = "....r.......r...", h = E16 },
  -- shuffle / blues (12 pulses: the triplets)
  { id = "shuffle", name = "shuffle", style = "shuffle", P = 12,
    k = "x.....x.....", s = "...x.....x..", h = "x.xx.xx.xx.x" },
  { id = "blues", name = "slow blues", style = "shuffle", P = 12,
    k = "x.....x.x...", s = "...x.....x..", h = "xxxxxxxxxxxx" },
  { id = "halfshuf", name = "half-time shuffle", style = "shuffle", P = 12,
    k = "x....xx.....", s = "..g..gx..g.g", h = "x.xx.xx.xx.x" },
  { id = "ballad", name = "12/8 ballad", style = "shuffle", P = 12,
    k = "x.....x.....", s = "...x.....x..", h = "xxxxxxxxxxxx" },
  -- latin
  { id = "bossa", name = "bossa", style = "latin", P = 16,
    k = "x..xx..xx..xx..x", s = "r..r..r...r..r..", h = E16 },
  { id = "afro", name = "afrobeat", style = "latin", P = 16,
    k = "x...x..x..x.x...", s = "....x..g....x..g", h = "x.xxx.xxx.xxx.xo" },
  -- half-time
  { id = "halftime", name = "half-time", style = "half", P = 16,
    k = "x.........x.....", s = "........x.......", h = E16 },
  { id = "trap", name = "trap", style = "half", P = 16,
    k = "x......x..x.....", s = "........x.......", h = "xxxxxxxxxxxxxxxx" },
  { id = "halftime2", name = "half-time two", style = "half", P = 16,
    k = "x..x......x..x..", s = "........x.......", h = Q16 },
}
G.BY = {}
for i, g in ipairs(G.LIST) do g.index = i; G.BY[g.id] = g end

-- the grooves of a style (all styles for nil) in a division
function G.for_style(style_id, P)
  local out = {}
  for _, g in ipairs(G.LIST) do
    if (style_id == nil or g.style == style_id) and (P == nil or g.P == P) then out[#out + 1] = g end
  end
  return out
end

-- the groove as a beatboxer would say it: one sound a pulse, the kick
-- first, then the snare, then the hi-hat ("boum ts tchak ts"). Ghost notes
-- are not said. Returns a string of zones: 1 kick, 2 snare, 3 hat, "."
function G.mouth_line(g)
  local out = {}
  for p = 1, g.P do
    local k, s, h = g.k:sub(p, p), g.s:sub(p, p), g.h:sub(p, p)
    if k == "x" or k == "X" then out[p] = "1"
    elseif s == "x" or s == "X" or s == "r" then out[p] = "2"
    elseif h ~= "." and h ~= "" then out[p] = (h == "o") and "o" or "3"
    else out[p] = "." end
  end
  return table.concat(out)
end

return G
