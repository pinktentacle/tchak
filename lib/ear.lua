-- the ear: which drum each beatboxed sound stands for.
--
-- Each onset comes from the engine with the peaks of three bands (under
-- 200 Hz, around 1.5 kHz, over 5 kHz) and of the whole over its first
-- 30 ms, and its spectral centroid and flatness weighted by loudness (and
-- how much it lifted a quiet microphone to hear it). Three numbers place a
-- sound:
--
--   c   where its energy lies: log2(centroid / 1 kHz)
--   m   the middle against the hiss: ln(mid / high), within -3..3
--   f   how noisy it is: the flatness
--
-- A "boum" sits low, its middle far above any hiss; a "pf", "k" or
-- "tchak" around 2-5 kHz with as much middle as hiss or more; a "ts"
-- high, nearly all hiss. Each sound goes to the nearest of three prototypes. The
-- prototypes start where most voices put these sounds and then learn the
-- player's: after each recording the sounds are grouped (k-means, started
-- from the prototypes, so a group keeps its drum) and the prototypes move
-- part of the way to the groups. Between two recordings the ear knows the
-- player a little better.

local E = {}

E.NAMES = { "kick", "snare", "hat" }
E.VERSION = 3   -- what the points measure (saved prototypes of another version are dropped)
E.SAY = { "boum", "tchak", "ts" }

-- where most voices put the sounds (c, m, f): measured on the demo
-- beatboxer (boum -2.7 3 0, pf 1.8 1.4 0, k 0.8 1.1 0, ts 3.3 -1.5 0.4)
-- and moved towards voices, whose "boum" is brighter than the demo's
E.DEFAULT = {
  { -1.8, 2.5, 0.1 },
  { 1.7, 0.8, 0.2 },
  { 3.1, -1.4, 0.4 },
}

local function copy(p)
  local out = {}
  for i = 1, 3 do out[i] = { p[i][1], p[i][2], p[i][3] } end
  return out
end

function E.new(protos)
  local ok = type(protos) == "table" and #protos == 3
  if ok then
    for i = 1, 3 do
      if type(protos[i]) ~= "table" or #protos[i] ~= 3 then ok = false end
    end
  end
  return { protos = ok and copy(protos) or copy(E.DEFAULT) }
end

function E.reset(ear) ear.protos = copy(E.DEFAULT) end

-- the features of a hit -> the point that places it
function E.point(h)
  local c = math.log(math.max(h.cen or 1000, 40) / 1000) / math.log(2)
  -- the bands are read at the level the ear heard them: a quiet
  -- microphone's come with the engine's lift (1 otherwise), and the small
  -- floor under them shrinks by as much, so their ratio is not flattened
  local e = 1e-4 / (h.lift or 1)
  local m = math.log(((h.mid or 0) + e) / ((h.high or 0) + e))
  local f = util.clamp(h.flat or 0.3, 0, 1)
  -- a sound mostly under 200 Hz in its first 30 ms is a boum, even under
  -- the hiss of an open hat still ringing (the hiss pulls its centroid up
  -- and its middle down: measured, a demo boum after an open hat read
  -- c 2.2, m 0.6, its lows 0.8 of its peak)
  if (h.low or 0) > 0.5 * math.max(h.peak or 0, 1e-6) then
    c = math.min(c, -1.8)
    m = math.max(m, 2)
  end
  return { c, util.clamp(m, -3, 3), f }
end

local function d2(a, b)
  local x, y, z = a[1] - b[1], a[2] - b[2], a[3] - b[3]
  return x * x + y * y + z * z
end

-- the nearest prototype: zone, and how sure (the second distance over the
-- first: 1 a toss-up, more is surer)
function E.classify(ear, pt)
  local best, bd, second = 1, math.huge, math.huge
  for i = 1, 3 do
    local d = d2(pt, ear.protos[i])
    if d < bd then best, second, bd = i, bd, d
    elseif d < second then second = d end
  end
  return best, math.sqrt(second / math.max(bd, 1e-9))
end

-- the sounds of a recording grouped (k-means from the prototypes). pts: a
-- list of points. Returns the zones, and the groups' means and sizes.
function E.group(ear, pts)
  local cen = copy(ear.protos)
  local zones = {}
  local n = {}
  for _ = 1, 6 do
    local sum = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }
    n = { 0, 0, 0 }
    for i, pt in ipairs(pts) do
      local best, bd = 1, math.huge
      for k = 1, 3 do
        local d = d2(pt, cen[k])
        if d < bd then best, bd = k, d end
      end
      zones[i] = best
      n[best] = n[best] + 1
      for j = 1, 3 do sum[best][j] = sum[best][j] + pt[j] end
    end
    for k = 1, 3 do
      if n[k] > 0 then
        for j = 1, 3 do cen[k][j] = sum[k][j] / n[k] end
      end
    end
  end
  -- the groups must stay in their order, low to high; if two crossed
  -- (a player with only two sounds), the prototypes decide
  if (n[1] > 0 and n[2] > 0 and cen[1][1] >= cen[2][1]) or (n[2] > 0 and n[3] > 0 and cen[2][1] >= cen[3][1]) then
    for i, pt in ipairs(pts) do zones[i] = (E.classify(ear, pt)) end
    return zones, nil, n
  end
  return zones, cen, n
end

-- the prototypes learn the groups of a recording (a group of two sounds or
-- more), part of the way, and stay in order
function E.learn(ear, cen, n, rate)
  if not cen then return end
  rate = rate or 0.4
  local new = copy(ear.protos)
  for k = 1, 3 do
    if n[k] >= 2 then
      for j = 1, 3 do new[k][j] = new[k][j] + rate * (cen[k][j] - new[k][j]) end
    end
  end
  if new[1][1] < new[2][1] - 0.3 and new[2][1] < new[3][1] - 0.3 then ear.protos = new end
end

-- the strength of each hit against the typical one of its drum (a "boum"
-- is louder than a "ts" by nature, not because it is accented). zones:
-- each hit's zone, or nil for one group
function E.strengths(peaks, zones)
  local by = {}
  for i, p in ipairs(peaks) do
    local z = zones and zones[i] or 1
    by[z] = by[z] or {}
    by[z][#by[z] + 1] = p
  end
  local med = {}
  for z, list in pairs(by) do
    table.sort(list)
    med[z] = list[math.max(1, math.floor(#list / 2 + 0.5))]
  end
  local out = {}
  for i, p in ipairs(peaks) do
    local m = med[zones and zones[i] or 1] or 1
    out[i] = util.clamp((p / math.max(m, 1e-6)) ^ 0.6, 0.35, 1.3)
  end
  return out
end

return E
