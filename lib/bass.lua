-- the bass player: a line for a bar, from the kick, the style and the chord.
--
-- The chords are scale degrees, one a bar over the four bars of a phrase.
-- A bass player locks to the kick drum, so most of the styles put their
-- notes where the kick is; the others have a figure of their own: the
-- octaves of disco, the offbeat of house, the walk of a shuffle, the
-- dotted figure of a bossa, the reggae bass that leaves the one empty.
-- Before a new chord, with some energy, a note leads into it.

local B = {}

B.SCALES = {
  major = { 0, 2, 4, 5, 7, 9, 11 },
  minor = { 0, 2, 3, 5, 7, 8, 10 },
  dorian = { 0, 2, 3, 5, 7, 9, 10 },
}

B.KEYS = { "E", "F", "F#", "G", "G#", "A", "A#", "B", "C", "C#", "D", "D#" }

-- the root of the key: E1 (MIDI 28) up to D#2
function B.key_note(k) return 27 + k end

-- the semitones of degree d (1-7, may go past 7) of a scale, from the tonic
local function deg(scale, d)
  local s = B.SCALES[scale] or B.SCALES.minor
  local o = math.floor((d - 1) / 7)
  local i = ((d - 1) % 7) + 1
  return s[i] + 12 * o
end

-- the chord on degree d: its root, third and fifth in semitones from the
-- tonic (the root kept in the bass's low octave)
local function chord(scale, d)
  local r = deg(scale, d)
  local third = deg(scale, d + 2) - r
  local fifth = deg(scale, d + 4) - r
  local base = r
  if base > 7 then base = base - 12 end
  return base, third, fifth
end

local function note(key, x) return B.key_note(key) + x end

-- ctx: { P, k = the kick line, style = the bass's way, scale, prog, bar
-- (1-4), key (1-12), energy, rng = a function 0..1 }
-- returns { { pos, dur (pulses), note, vel } }
function B.line(ctx)
  local P, kline, e = ctx.P, ctx.k or "", ctx.energy or 0.5
  local rnd = ctx.rng or math.random
  local prog = ctx.prog or { 1, 1, 1, 1 }
  local d = prog[((ctx.bar or 1) - 1) % #prog + 1]
  local dn = prog[((ctx.bar or 1)) % #prog + 1]
  local root, third, fifth = chord(ctx.scale, d)
  local nroot = chord(ctx.scale, dn)
  local key = ctx.key or 6
  local ppb = P // 4
  local ev = {}
  local function add(pos, x, vel, len)
    ev[#ev + 1] = { pos = pos, note = note(key, x), vel = vel, len = len }
  end
  local function kicks()
    local t = {}
    for p = 1, P do
      local ch = kline:sub(p, p)
      if ch == "x" or ch == "X" then t[#t + 1] = p - 1 end
    end
    return t
  end
  -- a note leading into the next chord: a step of the scale or a
  -- semitone towards its root, on the bar's last pulse
  local function approach()
    if dn == d or e < 0.4 then return end
    local x = nroot + ((rnd() < 0.5) and -1 or ((nroot > root) and -2 or 2))
    ev[#ev + 1] = { pos = P - ((P == 12) and 1 or 1), note = note(key, x), vel = 0.6, len = 1, lead = true }
  end
  local way = ctx.style or "kick"
  if way == "kick" or way == "funk" or way == "sub" then
    local ks = kicks()
    if #ks == 0 then ks = { 0 } end
    for i, p in ipairs(ks) do
      local x = root
      -- a second kick close behind: the fifth or the octave
      if i > 1 and p - ks[i - 1] <= ppb and rnd() < 0.5 then x = (rnd() < 0.5) and (root + fifth) or (root + 12) end
      local onbeat = (p % ppb == 0)
      if e >= 0.25 or onbeat or i == 1 then add(p, x, onbeat and 0.95 or 0.8) end
    end
    if way == "funk" and e >= 0.45 then
      -- the octave popped after the backbeat, and on the bar's last sixteenth
      local pops = { 6, 15 }
      for _, p in ipairs(pops) do
        if p < P and kline:sub(p + 1, p + 1) == "." and rnd() < 0.4 + 0.5 * e then add(p, root + 12, 0.75, 1) end
      end
    end
    if way ~= "sub" then approach() end
  elseif way == "eighths" then
    local step = (e < 0.3) and ppb or (ppb // 2)
    for p = 0, P - 1, step do
      local kick = kline:sub(p + 1, p + 1) ~= "."
      add(p, root, kick and 0.9 or 0.72)
    end
    approach()
  elseif way == "offbeat" then
    for b = 0, 3 do
      local x = root
      if b == 3 and e > 0.5 and rnd() < 0.6 then x = root + 12 end
      add(b * ppb + ppb // 2, x, 0.85)
    end
    if e > 0.65 then add(0, root, 0.6, 1) end
  elseif way == "octave" then
    for p = 0, P - 1, ppb // 2 do
      add(p, (p % ppb == 0) and root or (root + 12), (p % ppb == 0) and 0.9 or 0.75)
    end
  elseif way == "walk" then
    local tones = { root, root + third, root + fifth, root + ((third == 4) and 9 or 10) }
    for b = 0, 3 do
      local x = tones[b + 1]
      if b == 3 and dn ~= d then x = nroot + ((rnd() < 0.5) and -1 or 1) end
      add(b * ppb, x, (b == 0) and 0.95 or 0.8)
    end
    if e > 0.6 and P == 12 then
      -- the shuffle's skip: the last triplet of a beat, into the next
      add(ppb * 2 - 1, root + fifth, 0.55, 1)
    end
  elseif way == "drop" then
    -- the one left empty, the line in the rest of the bar
    local cell = (P == 16) and { 2, 4, 7, 10, 12 } or { 2, 4, 6, 8, 10 }
    local tones = { root, root, root + third, root + fifth, root + third }
    for i, p in ipairs(cell) do
      if e >= 0.3 or i <= 3 then add(p, tones[i], (i == 1) and 0.9 or 0.75) end
    end
  elseif way == "bossa" then
    local fig = (P == 16) and { { 0, 0 }, { 6, 1 }, { 8, 0 }, { 14, 1 } } or { { 0, 0 }, { 5, 1 }, { 6, 0 }, { 11, 1 } }
    for _, f in ipairs(fig) do
      add(f[1], (f[2] == 0) and root or (root + fifth - 12 + ((root + fifth - 12 < -5) and 12 or 0)), (f[2] == 0) and 0.9 or 0.75)
    end
  end
  table.sort(ev, function(a, b) return a.pos < b.pos end)
  -- one note at a time: each lasts until the next, shortened by the style
  local keep = ({ funk = 0.5, offbeat = 0.6, eighths = 0.85, walk = 0.92, sub = 1.0, drop = 0.8, bossa = 0.9, octave = 0.6, kick = 0.85 })[way] or 0.85
  local out = {}
  for i, n in ipairs(ev) do
    if not (out[#out] and out[#out].pos == n.pos) then out[#out + 1] = n end
  end
  for i, n in ipairs(out) do
    local nxt = out[i + 1] and out[i + 1].pos or P
    local gap = math.max(0.5, nxt - n.pos)
    n.dur = n.len and math.min(n.len, gap) or math.max(0.5, gap * keep)
    n.len = nil
  end
  return out
end

return B
