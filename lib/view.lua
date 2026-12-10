-- the screen: the kit's bar on the left, the words on the right.
--
-- Four lanes, a column a pulse: the cymbals on top, the hi-hat, the snare,
-- the kick; under them the bass, a dash per note, higher for a higher
-- note. A stroke is a dot that flashes as it sounds and fades back. While
-- you beatbox, a mouth opens with your voice, and each sound it hears is
-- drawn where it fell in the bar, in the lane of the drum it stands for;
-- when the recording ends they slide to where they were put right.

local Title = include("lib/title")

local V = {}

local X0 = 8
local LANE_Y = { 15, 23, 31, 39 }   -- cymbals and toms, hat, snare, kick
local BASS_TOP, BASS_BOT = 46, 61
local FLASH = 0.28

local function col_x(p, P)
  local ppb = P // 4
  local w = (P == 16) and 4 or 5
  return X0 + p * w + (p // ppb)
end

local function dot(x, y, l, size)
  size = size or 2
  local h = size // 2
  screen.level(util.clamp(math.floor(l + 0.5), 0, 15))
  screen.rect(math.floor(x + 0.5) - h, math.floor(y + 0.5) - h, size, size)
  screen.fill()
end

local function bar(x, y, w, v, label, flames)
  screen.level(4)
  screen.move(x, y)
  screen.text(label)
  screen.level(2)
  screen.rect(x + 16, y - 4, w, 3)
  screen.fill()
  local fw = math.max(1, math.floor(w * v + 0.5))
  screen.level(12)
  screen.rect(x + 16, y - 4, fw, 3)
  screen.fill()
  if flames and flames > 0.02 then
    local xe = x + 16 + fw
    for i = 1, 3 do
      local h = math.floor(math.random() * (1 + 3 * flames) + 0.5)
      if h > 0 then
        screen.level(math.min(15, 4 + math.floor(math.random() * 9 * flames)))
        screen.rect(xe - i * 2, y - 4 - h, 1, h)
        screen.fill()
      end
    end
  end
end

-- the mouth: full lips (the opening's), parting with the voice; x is its
-- left corner
local function mouth(x, y, open, hot)
  local k = 0.55
  local cx = x + 15 * k
  local l = hot and 15 or 8
  local g = util.clamp(open, 0, 1) * 8
  local function P(dx, dy) return cx + dx * k, y + dy * k end
  local up, lo = -g * 0.35, g * 0.65
  if g > 1.5 then
    screen.level(1)
    screen.move(P(-13, 0))
    local a, b = P(-6, up); local c, d = P(6, up); local e, f = P(13, 0)
    screen.curve(a, b, c, d, e, f)
    a, b = P(6, lo); c, d = P(-6, lo); e, f = P(-13, 0)
    screen.curve(a, b, c, d, e, f)
    screen.fill()
  end
  screen.level(l)
  screen.move(P(-15, 0))
  local pts = {
    { -11, -3, -7, -6, -3, -5 }, { -1.5, -4.5, -0.5, -3.5, 0, -3.5 },
    { 0.5, -3.5, 1.5, -4.5, 3, -5 }, { 7, -6, 11, -3, 15, 0 }, { 6, up - 0.5, -6, up - 0.5, -15, 0 },
  }
  for _, q in ipairs(pts) do
    local a, b = P(q[1], q[2]); local c, d = P(q[3], q[4]); local e, f = P(q[5], q[6])
    screen.curve(a, b, c, d, e, f)
  end
  screen.fill()
  screen.level(math.max(1, l - 4))
  screen.move(P(-15, 0))
  for _, q in ipairs({ { -6, lo + 0.5, 6, lo + 0.5, 15, 0 }, { 9, lo + 7, -9, lo + 7, -15, 0 } }) do
    local a, b = P(q[1], q[2]); local c, d = P(q[3], q[4]); local e, f = P(q[5], q[6])
    screen.curve(a, b, c, d, e, f)
  end
  screen.fill()
end

-- a text cut to fit a width
local function fit(str, w)
  str = str or ""
  if screen.text_extents(str) <= w then return str end
  while #str > 1 and screen.text_extents(str .. ".") > w do str = str:sub(1, -2) end
  return str .. "."
end

-- the drums, drawn small at the head of their lanes; lit as they sound
local function glyph(lane, y, l)
  screen.level(l)
  if lane == 1 then
    screen.move(1, y - 1)
    screen.line(6, y - 2)
    screen.stroke()
    screen.pixel(3, y)
    screen.pixel(3, y + 1)
    screen.fill()
  elseif lane == 2 then
    screen.rect(1, y - 2, 5, 1)
    screen.rect(1, y, 5, 1)
    screen.fill()
  elseif lane == 3 then
    screen.rect(1.5, y - 1.5, 5, 3)
    screen.stroke()
  else
    screen.move(6, y)
    screen.circle(3.5, y, 2.5)
    screen.stroke()
  end
end

-- s: { P, phase (0-1 or nil), lanes = { [lane] = { [pulse] = { l = level, age = s since struck } } },
--      bass = { { pos, dur, note, age } }, rec = { taps = { { f, z, to } }, anim, level },
--      groove, style, section, bpm, input, kit, correction, energy, heat, pp,
--      countin = { n, f }, msg, cyc_age, bright }
function V.draw(s, now)
  screen.clear()
  screen.aa(0)
  screen.line_width(1)
  local P = s.P
  local ppb = P // 4

  -- the beats, faint, under the lanes
  for b = 0, 3 do
    local x = col_x(b * ppb, P)
    screen.level((b == 0) and 3 or 1)
    screen.rect(x, 44, 1, 1)
    screen.fill()
  end

  -- the playhead
  local col
  if s.phase then
    col = math.floor(s.phase * P)
    local x = col_x(col, P)
    screen.level(2)
    screen.rect(x - 1, 11, 3, 31)
    screen.fill()
  end

  -- the one: the lanes' rail brightens
  if s.cyc_age and s.cyc_age < 0.25 then
    local f = 1 - s.cyc_age / 0.25
    screen.level(math.max(1, math.floor((s.bright and 8 or 4) * f + 0.5)))
    screen.move(X0 - 2, 11)
    screen.line(X0 - 2, 42)
    screen.stroke()
  end

  -- the lanes
  local rec = s.rec
  for lane = 1, 4 do
    local y = LANE_Y[lane]
    local row = s.lanes and s.lanes[lane] or {}
    local hot = 0
    for p = 0, P - 1 do
      local x = col_x(p, P) + 1
      local c = row[p]
      if c then
        local l, size = c.l, (lane == 4) and 3 or 2
        local young = c.age and c.age < FLASH
        if young then
          local f = 1 - c.age / FLASH
          l = l + (15 - l) * f * f
          if c.age < 0.06 then size = size + 2 end
          hot = math.max(hot, f)
        end
        if c.o and not young then
          -- an open hat: a hollow square
          screen.level(math.floor(l + 0.5))
          screen.rect(math.floor(x) - 1.5, y - 1.5, 3, 3)
          screen.stroke()
        else
          dot(x, y, l, size)
        end
        if young and lane == 4 and c.age < 0.18 then
          -- the kick's thump spreads out
          local r = 3 + c.age * 40
          screen.level(math.max(1, math.floor(8 * (1 - c.age / 0.18) + 0.5)))
          screen.move(math.floor(x) + r, y)
          screen.circle(math.floor(x), y, r)
          screen.stroke()
        elseif young and lane == 3 and c.age < 0.09 then
          -- the snare's crack: sparks
          local r = 2 + c.age * 50
          screen.level(math.max(1, math.floor(12 * (1 - c.age / 0.09) + 0.5)))
          for _, d in ipairs({ { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }) do
            screen.pixel(math.floor(x + d[1] * r), math.floor(y + d[2] * r * 0.7))
          end
          screen.fill()
        end
      elseif not rec then
        screen.level(1)
        screen.pixel(math.floor(x), y)
        screen.fill()
      end
    end
    glyph(lane, y, 3 + math.floor(12 * hot + 0.5))
  end

  -- what you beatboxed: raw, then sliding to its places
  if rec and rec.taps then
    local slide = rec.anim or 0
    for _, t in ipairs(rec.taps) do
      local f = t.f
      if t.to and slide > 0 then f = t.f + (t.to - t.f) * math.min(1, slide) end
      local lane = ({ 4, 3, 2 })[t.z] or 3
      local x = X0 + f * (col_x(P - 1, P) - X0 + 2) + 1
      local y = LANE_Y[lane]
      screen.level((t.to and slide >= 1) and 7 or 13)
      screen.move(math.floor(x + 0.5), y - 3)
      screen.line(math.floor(x + 0.5), y + 3)
      screen.stroke()
    end
  end

  -- the bass
  if s.bass then
    for _, n in ipairs(s.bass) do
      local x1 = col_x(math.floor(n.pos), P) + 1
      local x2 = math.max(x1 + 1, col_x(math.min(P - 1, math.floor(n.pos + n.dur)), P))
      local y = BASS_BOT - util.clamp((n.note - 26) * 0.6, 0, BASS_BOT - BASS_TOP)
      local l = 4
      if n.age and n.age >= 0 and n.age < FLASH then l = 4 + 11 * (1 - n.age / FLASH) end
      screen.level(math.floor(l + 0.5))
      screen.move(x1, math.floor(y + 0.5))
      screen.line(x2, math.floor(y + 0.5))
      screen.stroke()
    end
  end

  -- the mouth, with your voice; what it says flies to its lane
  if s.mouth then
    mouth(2, 5, s.mouth.level or 0, s.mouth.hot)
    for _, pp in ipairs(s.pops or {}) do
      local f = util.clamp(pp.age / 0.3, 0, 1)
      local lane = ({ 4, 3, 2 })[pp.z] or 3
      local tx = X0 + (pp.f or 0.5) * (col_x(P - 1, P) - X0 + 2) + 1
      local x = 18 + (tx - 18) * f
      local y = 6 + (LANE_Y[lane] - 6) * f * f
      dot(x, y, 15 - 8 * f, 2)
    end
  end

  -- the count-in: the beat, big, on a dark tile
  if s.countin then
    local d = tostring(s.countin.n)
    local sz = 3
    local w = Title.cells(d) * sz
    local pop = math.max(0, 1 - s.countin.f * 4)
    screen.level(0)
    screen.rect(36 - w // 2 - 4, 13, w + 8, 27)
    screen.fill()
    screen.level(math.floor(2 + 4 * pop + 0.5))
    screen.rect(36 - w // 2 - 4, 13, w + 8, 27)
    screen.stroke()
    local l = math.max(4, math.floor(15 * (1 - 0.6 * s.countin.f) + 0.5))
    Title.draw(d, 36 - w // 2, 14 - pop * 2, sz, function() return 0, 0, l end, true)
  end

  -- the phrase: four bars
  if s.pp then
    for i = 1, 4 do
      screen.level((i == s.pp) and 12 or ((i < s.pp) and 4 or 1))
      screen.rect(52 + (i - 1) * 4, 2, 3, 2)
      screen.fill()
    end
  end

  -- the words
  local x = 76
  screen.level(15)
  screen.move(x, 8)
  screen.text(fit(s.groove, 127 - x))
  screen.level(4)
  screen.move(x, 16)
  screen.text(fit(s.style, 127 - x))
  screen.level(10)
  screen.move(x, 27)
  screen.text(s.section or "")
  screen.level(6)
  screen.move(127, 27)
  screen.text_right(s.bpm and (math.floor(s.bpm + 0.5) .. "") or "")
  screen.level(5)
  screen.move(x, 36)
  screen.text(s.input or "")
  screen.move(127, 36)
  screen.text_right(s.kit or "")
  bar(x, 50, 35, s.correction or 0, "fix")
  bar(x, 59, 35, s.energy or 0, "fire", s.heat)

  if s.msg then
    screen.level(0)
    screen.rect(0, 22, 128, 16)
    screen.fill()
    screen.level(15)
    screen.rect(0, 22, 128, 16)
    screen.stroke()
    screen.move(64, 33)
    screen.text_center(s.msg)
  end
  screen.update()
end

return V
