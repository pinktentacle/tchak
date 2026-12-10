-- the drummer: what the kit plays in a bar.
--
-- The groove (kick, snare, hi-hat) is the player's, put right; around it
-- the drummer plays as drummers do. Phrases are four bars: the fourth ends
-- with a fill (longer with more energy), and the bar after a fill opens
-- with a crash. With the energy come ghost notes on the snare, a kick
-- that pushes into the next beat, an open hat at the end of a bar, the
-- sixteenths on the hat, the percussion. Every other eight bars, if the
-- band is warm, the right hand moves from the hi-hat to the ride. The
-- ornaments are drawn from a generator seeded by the variant and the bar's
-- place in the phrase, so they come back the same until something new
-- happens (a break, a solo) and the variant changes.
--
-- An event: { pos (pulses from the bar's start), v = voice id, vel, var }

local D = {}

-- fills, a symbol a pulse: S snare, s soft snare, F a flam, 1 2 3 the toms
-- (high to low), K kick, B kick and snare together, . nothing
local FILLS = {
  [16] = {
    [1] = { "SSSS", "S.SS", "SS1.", "1233", "SS33", "F.S.", "..SS", "S1S3" },
    [2] = { "SSSSSSSS", "S.S.SSSS", "SS112233", "S.1.2.3.", "SSS1SS2S", "1.1.2233", "SSSS1133", "F.S.1.3." },
    [4] = { "SSSSSSSS11112233", "S.S.S.S.SSSSSSSS", "SS11SS22SS33SSSS", "1.1.2.2.3.3.SSSS",
      "sSsSsSSS11223333", "B..B..B.SSSS1133", "S.SS.SS.SS112233", "1111222233332233" },
  },
  [12] = {
    [1] = { "SSS", "S.S", "S13", "123", "SS3" },
    [2] = { "SSSSSS", "S12S23", "SS1SS3", "S.SS.S", "112233" },
    [4] = { "SSSSSS112233", "S.SS.SS.SSSS", "SS1SS2SS3333", "111222333SSS", "sSSsSSSSS123" },
  },
}
local FILL_V = { S = "snare", s = "snare", F = "snare", ["1"] = "tom1", ["2"] = "tom2", ["3"] = "tom3", K = "kick", B = "snare" }

local function at(s, p) return s:sub(p + 1, p + 1) end

-- the fill's length in beats, by energy
function D.fill_beats(e, rnd)
  if e < 0.3 then return 1 end
  if e < 0.65 then return (rnd() < 0.7) and 1 or 2 end
  if e < 0.85 then return (rnd() < 0.6) and 2 or 4 end
  return (rnd() < 0.5) and 2 or 4
end

-- a fill over the last n beats of a bar
function D.fill(P, n, rnd, e, feet)
  local ppb = P // 4
  local list = FILLS[P][n]
  local f = list[math.floor(rnd() * #list) + 1]
  local start = P - n * ppb
  local ev = {}
  local len = #f
  for i = 1, len do
    local ch = f:sub(i, i)
    if ch ~= "." then
      local pos = start + i - 1
      local vel = 0.62 + 0.38 * (i - 1) / math.max(1, len - 1)
      if (pos % ppb) == 0 then vel = vel + 0.08 end
      if ch == "s" then vel = vel * 0.55 end
      ev[#ev + 1] = { pos = pos, v = FILL_V[ch], vel = vel, flam = (ch == "F") }
      if ch == "B" then ev[#ev + 1] = { pos = pos, v = "kick", vel = vel } end
    end
  end
  -- the feet keep the time under a fill: the kick on its beats
  if feet then
    for b = 4 - n, 3 do ev[#ev + 1] = { pos = b * ppb, v = "kick", vel = 0.7 } end
  end
  return ev, start
end

local function hat_line(h, e, P)
  -- quiet: the hat on the beats only
  if e >= 0.2 then return h end
  local ppb = P // 4
  local out = {}
  for p = 0, P - 1 do
    local ch = at(h, p)
    out[p + 1] = (p % ppb == 0 and ch ~= ".") and ch or ((ch == "o") and "o" or ".")
  end
  return table.concat(out)
end

-- the bar. ctx: { P, arr = { k, s, h }, mode, pp (1-4), energy, amount (the
-- variation), new_rng(seed), seed, style (a style of grooves.lua), b (the
-- ride's eight bars), crash (a crash on the one), fill = true to end with a
-- fill, solo = this bar's solo events }
function D.bar(ctx)
  local P, a, e = ctx.P, ctx.arr, ctx.energy or 0.5
  local ppb = P // 4
  local amt = ctx.amount or 0.5
  local ev = {}
  local function add(pos, v, vel, x) ev[#ev + 1] = { pos = pos, v = v, vel = vel, var = x } end
  local mode = ctx.mode or "groove"

  if mode == "end" then
    add(0, "crash", 1.0)
    add(0, "kick", 1.05)
    add(0, "snare", 1.0, 0.6)
    add(0, "tom3", 0.9)
    return ev
  end

  if mode == "break" then
    local stop = ((ctx.seed or 1) % 2) == 1
    if stop then
      -- everyone on the one, then the foot counts
      add(0, "crash", 0.95)
      add(0, "kick", 1.0)
      add(0, "snare", 0.95, 0.4)
      for b = 1, 3 do add(b * ppb, "pedal", 0.55) end
    else
      -- the kick drops out: the snare and the hat alone, a roll into the one
      for p = 0, P - 1 do
        local s, h = at(a.s, p), at(a.h, p)
        if p < P - ppb then
          if s == "x" or s == "X" then add(p, "snare", (s == "X") and 1.0 or 0.85) end
          if s == "r" then add(p, "rim", 0.8) end
        end
        if h ~= "." then add(p, (h == "o") and "open" or "hat", (p % ppb == 0) and 0.65 or 0.5) end
      end
      for i = 0, ppb - 1 do add(P - ppb + i, "snare", 0.55 + 0.4 * i / math.max(1, ppb - 1)) end
    end
    return ev
  end

  if mode == "solo" then
    for _, x in ipairs(ctx.solo or {}) do ev[#ev + 1] = { pos = x.pos, v = x.v, vel = x.vel, flam = x.flam } end
    -- the foot keeps the hat on two and four
    add(ppb, "pedal", 0.5)
    add(3 * ppb, "pedal", 0.5)
    return ev
  end

  local rng = ctx.new_rng((ctx.seed or 1) * 7919 + (ctx.pp or 1) * 104729)
  local pp = ctx.pp or 1

  -- the fill: where it starts, the groove stops
  local fill_ev, fill_from = nil, P
  if ctx.fill or mode == "finalfill" then
    local n = (mode == "finalfill") and 4 or D.fill_beats(e, rng)
    fill_ev, fill_from = D.fill(P, n, rng, e, e > 0.5)
  end

  -- the right hand: the hi-hat, or the ride in the second eight bars
  local ride = ctx.b and e > 0.45
  local h = hat_line(a.h, e, P)
  local sixteenths = (P == 16) and e > 0.72 and ctx.style and ctx.style.id ~= "reggae" and h == "x.x.x.x.x.x.x.x."
    and rng() < 0.4 + amt * 0.6
  for p = 0, fill_from - 1 do
    local ch = at(h, p)
    local beat = (p % ppb == 0)
    if ch ~= "." then
      local vel = ((ch == "X") and 0.8 or 0.6) + (beat and 0.1 or 0)
      if ride then
        add(p, (beat and e > 0.8 and rng() < 0.3) and "bell" or "ride", vel * 0.95)
      elseif ch == "o" then add(p, "open", 0.7)
      elseif ch == "p" then add(p, "pedal", 0.55)
      else add(p, "hat", vel) end
    elseif sixteenths and not ride then
      add(p, "hat", 0.36)
    end
  end
  if ride and e > 0.3 then
    add(ppb, "pedal", 0.5)
    if 3 * ppb < fill_from then add(3 * ppb, "pedal", 0.5) end
  end
  -- an open hat at the end of the second and fourth bar
  if not ride and (pp == 2 or pp == 4) and fill_from == P and rng() < amt * 0.8 then
    local p = P - ppb // 2
    if P == 12 then p = P - 1 end
    for i = #ev, 1, -1 do if ev[i].pos == p and ev[i].v == "hat" then table.remove(ev, i) end end
    add(p, "open", 0.72)
  end

  -- kick and snare, as played
  for p = 0, fill_from - 1 do
    local k, s = at(a.k, p), at(a.s, p)
    if k == "x" or k == "X" then add(p, "kick", (k == "X") and 1.05 or ((p % ppb == 0) and 0.95 or 0.85)) end
    if s == "x" or s == "X" then add(p, "snare", (s == "X") and 1.0 or 0.88)
    elseif s == "g" and e >= 0.3 then add(p, "snare", 0.22 + 0.08 * rng())
    elseif s == "r" then add(p, "rim", 0.85) end
  end

  -- ghost notes, around the backbeats
  local has_rim = a.s:find("r") ~= nil
  if P == 16 and e > 0.38 and not has_rim then
    local spots = { 3, 6, 7, 9, 10, 14, 15 }
    local n = math.floor(amt * e * 4 + 0.5)
    for _ = 1, n do
      local p = spots[math.floor(rng() * #spots) + 1]
      if p < fill_from and at(a.s, p) == "." and at(a.k, p) == "." then add(p, "snare", 0.18 + 0.12 * rng()) end
    end
  elseif P == 12 and e > 0.45 and not has_rim then
    for _, p in ipairs({ 2, 5, 8, 11 }) do
      if p < fill_from and at(a.s, p) == "." and rng() < amt * e * 0.8 then add(p, "snare", 0.2 + 0.1 * rng()) end
    end
  end

  -- a kick that pushes into the next beat
  if (pp == 2 or pp == 4) and e > 0.5 and rng() < amt * e then
    local p = (P == 16) and ((rng() < 0.5) and 7 or 14) or 5
    if p < fill_from and at(a.k, p) == "." and at(a.s, p) == "." then add(p, "kick", 0.75) end
  end

  -- the percussion of the style, from its energy
  local perc = ctx.style and ctx.style.perc or {}
  if perc.tamb and e >= perc.tamb then
    add(ppb, "tamb", 0.75)
    add(3 * ppb, "tamb", 0.75)
    if e > perc.tamb + 0.25 then
      for b = 0, 3 do add(b * ppb + ppb // 2, "tamb", 0.4) end
    end
  end
  if perc.shaker and e >= perc.shaker then
    local step = (e > 0.8 and P == 16) and 1 or (ppb // 2)
    if P == 12 then step = 1 end
    for p = 0, P - 1, math.max(1, step) do
      if p < fill_from then add(p, "shaker", (p % ppb == 0) and 0.45 or 0.6) end
    end
  end
  if perc.cowbell and e >= perc.cowbell then
    for b = 0, 3 do if b * ppb < fill_from then add(b * ppb, "cowbell", (b == 0) and 0.75 or 0.6) end end
  end
  if perc.clap and e >= perc.clap then
    for p = 0, fill_from - 1 do
      local s = at(a.s, p)
      if s == "x" or s == "X" then add(p, "clap", 0.8) end
    end
  end

  -- a crash on the one, after a fill or a beginning
  if ctx.crash then add(0, "crash", 0.92) end

  if fill_ev then
    for _, x in ipairs(fill_ev) do ev[#ev + 1] = x end
  end
  return ev, fill_ev ~= nil
end

-- a drum solo of n bars, from the player's groove: its figure on the snare
-- and toms, then moved by half a beat, then broken into runs round the
-- toms, rising, and a roll into the band's return
function D.solo_plan(arr, P, n, e, rnd)
  local ppb = P // 4
  local plan = {}
  local toms = { "tom1", "tom2", "tom3" }
  local function figure(shift, on_toms)
    local ev = {}
    for p = 0, P - 1 do
      local q = (p - shift) % P
      local k, s = at(arr.k, q), at(arr.s, q)
      if k == "x" or k == "X" then
        ev[#ev + 1] = { pos = p, v = "kick", vel = 0.95 }
        if on_toms then ev[#ev + 1] = { pos = p, v = "tom3", vel = 0.85 } end
      end
      if s == "x" or s == "X" then
        ev[#ev + 1] = { pos = p, v = on_toms and toms[(p // ppb) % 2 + 1] or "snare", vel = 1.0 }
      end
    end
    return ev
  end
  local function runs(density)
    local ev = {}
    for p = 0, P - 1 do
      if p % ppb == 0 then ev[#ev + 1] = { pos = p, v = "kick", vel = 0.8 } end
      if rnd() < density then
        local g = (p // 2) % 4
        local v = (g == 0) and "snare" or toms[g]
        ev[#ev + 1] = { pos = p, v = v, vel = ((p % ppb == 0) and 0.95 or 0.65) + 0.1 * rnd(), flam = (p % P == 0) and rnd() < 0.3 }
      end
    end
    return ev
  end
  for i = 1, n do
    local last = (i == n)
    local ev
    if last then
      ev = (D.fill(P, 4, rnd, 1, true))
    elseif i == 1 then
      ev = figure(0, false)
      -- the toms answer in the gaps
      for p = 0, P - 1 do
        if at(arr.k, p) == "." and at(arr.s, p) == "." and rnd() < 0.25 + 0.3 * e then
          ev[#ev + 1] = { pos = p, v = toms[math.floor(rnd() * 3) + 1], vel = 0.6 + 0.2 * rnd() }
        end
      end
    elseif i % 3 == 2 then
      ev = figure(ppb // 2, true)
    else
      ev = runs(0.45 + 0.5 * (i / n) * (0.6 + 0.4 * e))
    end
    plan[i] = ev
  end
  return plan
end

return D
