-- what was beatboxed (or tapped), put right. (cercle's correction, with the
-- open hi-hat, and a search for a lag of a whole pulse or two.)
--
-- A recording is a list of taps, each a time in beats from the start of
-- the recording (the count-in's last beat ends at 0), a zone (1 the kick,
-- 2 the snare, 3 the hi-hat), whether the hat was open, and a strength.
-- The cycle is four beats; a beat is
-- divided in 4 (16 pulses to the cycle) or in 3 (12: the ternary feel of
-- 12/8). Putting a recording right is, in order:
--
--   fit       which division, and how late the player is (an offset: the
--             time the sound takes to come out, the player's own habit)
--             and how much they drift (a slope): the grid the taps sit on
--             best. Errors are compared in units of each grid's own step,
--             so the finer grid does not win by being finer.
--   fold      each tap to its pulse, the cycles laid on each other: a
--             stroke kept if it came often enough (an accident once in two
--             cycles is dropped as the correction grows), its zone by vote
--   nearest   the groove this most resembles, said as a beatboxer says it
--             (one sound a pulse); the pattern may be turned by a pulse or
--             two first, when the whole of it came that late (a latency
--             longer than half a pulse: the grid alone cannot see it)
--   morph     towards it, the most important differences first (a missing
--             stroke on the one before an extra one between beats); all
--             of them at full correction
--
-- Patterns are tables of P entries, each nil (rest) or { z = zone,
-- v = strength, open = true for an open hat }.

local C = {}

local function frac_err(x)
  -- distance of x (in grid steps) to the nearest integer
  return math.abs(x - math.floor(x + 0.5))
end

-- the metrical weight of a pulse: the one, the beats, the rest
function C.weight(p, P)
  local ppb = P // 4
  if p == 0 then return 2.0 end
  if p % ppb == 0 then return 1.5 end
  if ppb == 4 and p % 2 == 0 then return 1.15 end
  return 1.0
end

-- how likely the taps are on a grid: each tap near one of the P pulses of
-- the cycle, scattered (a gaussian, the scatter the likeliest of a few),
-- a few anywhere. A coarser grid has fewer places to put a tap, and is
-- more likely when it explains the taps as well: so a finer grid wins only
-- when the taps ask for it.
local SCATTER = { 0.012, 0.02, 0.032, 0.05 }   -- seconds
local STRAY = 0.05
local function loglik(taps, f, bd)
  local step = 4 / f.P
  local best
  for _, sd in ipairs(SCATTER) do
    local sb = sd / bd
    local k = 1 / (sb * math.sqrt(2 * math.pi))
    local ll = 0
    for _, t in ipairs(taps) do
      local x = (t.b * (1 + f.slope) - f.offset) / step
      local d = (x - math.floor(x)) * step     -- to the pulse before, in beats
      local e = step - d                       -- to the pulse after
      local g = k * (math.exp(-d * d / (2 * sb * sb)) + math.exp(-e * e / (2 * sb * sb)))
      ll = ll + math.log((1 - STRAY) * g / f.P + STRAY / 4)
    end
    if not best or ll > best then best = ll end
  end
  return best
end

-- fit(taps, opts) -> { P, offset (beats), slope, err, ll, lls = { [P] = ll } }
-- opts.meters { 16, 12 }; opts.prior: the division playing, kept unless
-- the taps are clearly in the other (opts.keep nats, 3 by default);
-- opts.bd: a beat's duration (s); opts.yield: called now and then (a long
-- search must let the strokes waiting to be played out)
function C.fit(taps, opts)
  opts = opts or {}
  local meters = opts.meters or { 16, 12 }
  local bd = opts.bd or (60 / 110)
  local best, lls = nil, {}
  if #taps == 0 then
    return { P = opts.prior or meters[1], offset = 0, slope = 0, err = 0, ll = 0, lls = lls }
  end
  for _, P in ipairs(meters) do
    local step = 4 / P                 -- beats per pulse
    local bestP
    for si = -6, 6 do
      local slope = si * 0.005
      for oi = -22, 22 do
        local off = oi * 0.02 * step
        local e = 0
        for _, t in ipairs(taps) do
          local x = (t.b * (1 + slope) - off) / step
          local d = math.min(frac_err(x), 0.5)
          e = e + d * d
        end
        e = e / #taps
        -- a small preference for no drift and no offset: of two equal fits,
        -- the plainer
        e = e + 0.0004 * math.abs(si) + 0.0002 * math.abs(oi)
        if not bestP or e < bestP.err then bestP = { P = P, offset = off, slope = slope, err = e } end
      end
      if opts.yield then opts.yield() end
    end
    bestP.ll = loglik(taps, bestP, bd)
    lls[P] = bestP.ll
    local score = bestP.ll + ((P == opts.prior) and (opts.keep or 3) or 0)
    bestP.score = score
    if not best or score > best.score then best = bestP end
  end
  best.lls = lls
  return best
end

-- fold(taps, f, ncyc, correction) -> pattern, info
-- f: a fit. Taps snap to the nearest pulse; two on one pulse are one (the
-- stronger). A pulse is kept if it was struck in enough of the cycles.
function C.fold(taps, f, ncyc, correction)
  local P = f.P
  local step = 4 / P
  local count, votes, vsum, opens = {}, {}, {}, {}
  local seen = {}
  for _, t in ipairs(taps) do
    local x = (t.b * (1 + f.slope) - f.offset) / step
    local k = math.floor(x + 0.5)
    if k >= 0 and k < P * ncyc then
      local prev = seen[k]
      if not prev or (t.v or 1) > (prev.v or 1) then seen[k] = t end
    end
  end
  for k, t in pairs(seen) do
    local p = k % P
    count[p] = (count[p] or 0) + 1
    votes[p] = votes[p] or { 0, 0, 0 }
    votes[p][t.z] = votes[p][t.z] + (t.v or 1)
    vsum[p] = (vsum[p] or 0) + (t.v or 1)
    if t.z == 3 and t.open then opens[p] = (opens[p] or 0) + 1 end
  end
  local c = correction or 0
  -- with two cycles: a stroke struck once survives a light correction
  local need = 0.34 + 0.41 * c
  local pat, dropped = {}, 0
  for p = 0, P - 1 do
    local n = count[p] or 0
    if n > 0 then
      if n / ncyc >= need - 1e-9 then
        local vz, z = -1, 2
        for zi = 1, 3 do
          if votes[p][zi] > vz then vz, z = votes[p][zi], zi end
        end
        pat[p + 1] = { z = z, v = vsum[p] / n }
        if z == 3 and (opens[p] or 0) * 2 >= n then pat[p + 1].open = true end
      else
        dropped = dropped + 1
      end
    end
  end
  return pat, { dropped = dropped, taps = #taps }
end

-- a zone string ("1" kick, "2" snare, "3" hat, "o" open hat, "." rest)
-- -> a pattern
function C.parse(s, P)
  local pat = {}
  for i = 1, P do
    local ch = s:sub(i, i)
    if ch == "o" then pat[i] = { z = 3, v = 1, open = true }
    elseif ch == "1" or ch == "2" or ch == "3" then pat[i] = { z = tonumber(ch), v = 1 } end
  end
  return pat
end

-- how far apart two patterns are: a stroke against a rest costs the
-- pulse's weight, a stroke of another zone a third of it
function C.distance(a, b, P)
  local d = 0
  for p = 1, P do
    local x, y = a[p], b[p]
    if (x == nil) ~= (y == nil) then
      d = d + C.weight(p - 1, P)
    elseif x and y and x.z ~= y.z then
      d = d + 0.35 * C.weight(p - 1, P)
    end
  end
  return d
end

-- nearest(pat, cands, P) -> index, distance; cands: list of patterns
function C.nearest(pat, cands, P)
  local bi, bd
  for i, c in ipairs(cands) do
    local d = C.distance(pat, c, P)
    if not bd or d < bd - 1e-9 then bi, bd = i, d end
  end
  return bi, bd
end

-- morph(user, target, c, P) -> pattern
-- The differences, most important first, and the first round(c * n) of
-- them taken from the target. A stroke the target has and the player does
-- not (an anchor) comes before a stroke the player added; a different zone
-- last. Strokes taken from the target keep its symbol.
function C.morph(user, target, c, P)
  local diffs = {}
  for p = 1, P do
    local u, t = user[p], target[p]
    local w = C.weight(p - 1, P)
    if (u == nil) ~= (t == nil) then
      diffs[#diffs + 1] = { p = p, imp = w * (t and 1.25 or 1.0) }
    elseif u and t and u.z ~= t.z then
      diffs[#diffs + 1] = { p = p, imp = 0.5 * w }
    end
  end
  table.sort(diffs, function(a, b)
    if a.imp ~= b.imp then return a.imp > b.imp end
    return a.p < b.p
  end)
  local out = {}
  for p = 1, P do out[p] = user[p] end
  local n = math.floor(c * #diffs + 0.5)
  for i = 1, n do
    local p = diffs[i].p
    out[p] = target[p] and { z = target[p].z, v = (user[p] and user[p].v) or 1, open = target[p].open } or nil
  end
  return out, #diffs
end

-- a pattern back to a zone string (for showing, saving and playing)
function C.render(pat, P)
  local s = {}
  for p = 1, P do
    local e = pat[p]
    if not e then s[p] = "."
    elseif e.z == 3 and e.open then s[p] = "o"
    else s[p] = tostring(e.z) end
  end
  return table.concat(s)
end

-- a pattern turned by r pulses (r > 0: everything r pulses earlier)
function C.rotate(pat, r, P)
  local out = {}
  for p = 1, P do
    local q = ((p - 1 + r) % P) + 1
    out[p] = pat[q]
  end
  return out
end

-- the whole correction: taps -> { P, fit, user (folded), target index,
-- result (morphed) }. cands_for(P) gives the candidate patterns for a
-- division (and may give none: the folded taps are the result).
-- ROT_COST: what turning the pattern by a pulse costs, against the
-- distance it saves (a stroke on a beat weighs 1.5): turned only when the
-- whole pattern clearly fits better so
local ROT_COST = 2.5

function C.correct(taps, ncyc, c, opts, cands_for)
  local f = C.fit(taps, opts)
  local user, info = C.fold(taps, f, ncyc, c)
  local cands = cands_for and cands_for(f.P) or {}
  local ti, td
  local rot = 0
  if #cands > 0 then
    ti, td = C.nearest(user, cands, f.P)
    for _, r in ipairs({ 1, -1, 2 }) do
      local turned = C.rotate(user, r, f.P)
      local i2, d2 = C.nearest(turned, cands, f.P)
      if d2 + ROT_COST * math.abs(r) < td - 1e-9 then
        ti, td, rot = i2, d2 + ROT_COST * math.abs(r), r
      end
    end
    if rot ~= 0 then user = C.rotate(user, rot, f.P) end
  end
  local result, ndiff = user, 0
  if ti then result, ndiff = C.morph(user, cands[ti], c, f.P) end
  return {
    P = f.P, fit = f, user = user, info = info, rot = rot,
    target = ti, distance = td, result = result, ndiff = ndiff,
  }
end

return C
