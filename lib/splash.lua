-- the opening: a mouth beatboxes the title. Each sound it makes throws out
-- a letter (a "boum" a ring, a "tchak" sparks, a "ts" a hiss) that lands
-- in its place and then nods on the beats. Silent; any key skips it.

local Title = include("lib/title")

local S = {}

S.DUR = 3.0
local BEAT = 0.25
local T0 = 0.45
-- the five sounds, one per letter of the title
local SAYS = { "boum", "ts", "tchak", "ts", "boum" }
local WORD = { "t", "c", "h", "a", "k" }
local MX, MY = 64, 15          -- the mouth
local FLY = 0.2

local function ease(x) x = util.clamp(x, 0, 1); return 1 - (1 - x) ^ 3 end

-- full lips: the upper one with its bow, the lower one rounder; open, the
-- teeth show between them
local function lips(open, l)
  local W = 15
  local g = open * 8
  local up, lo = MY - g * 0.35, MY + g * 0.65
  local function lv(x) return util.clamp(math.floor(x + 0.5), 0, 15) end
  -- the inside of the mouth, and the teeth
  if g > 1 then
    screen.level(lv(l * 0.12))
    screen.move(MX - W + 2, MY)
    screen.curve(MX - 6, up, MX + 6, up, MX + W - 2, MY)
    screen.curve(MX + 6, lo, MX - 6, lo, MX - W + 2, MY)
    screen.fill()
    if g > 2.5 then
      screen.level(lv(l * 0.7))
      screen.rect(MX - 6, math.floor(up + 0.5), 12, 1)
      screen.fill()
    end
  end
  -- the upper lip
  screen.level(lv(l))
  screen.move(MX - W, MY)
  screen.curve(MX - 11, MY - 3, MX - 7, MY - 6, MX - 3, MY - 5)
  screen.curve(MX - 1.5, MY - 4.5, MX - 0.5, MY - 3.5, MX, MY - 3.5)
  screen.curve(MX + 0.5, MY - 3.5, MX + 1.5, MY - 4.5, MX + 3, MY - 5)
  screen.curve(MX + 7, MY - 6, MX + 11, MY - 3, MX + W, MY)
  screen.curve(MX + 6, up - 0.5, MX - 6, up - 0.5, MX - W, MY)
  screen.fill()
  -- the lower lip
  screen.level(lv(l * 0.75))
  screen.move(MX - W, MY)
  screen.curve(MX - 6, lo + 0.5, MX + 6, lo + 0.5, MX + W, MY)
  screen.curve(MX + 9, lo + 7, MX - 9, lo + 7, MX - W, MY)
  screen.fill()
  -- a glint on the lower lip
  screen.level(lv(l))
  screen.rect(MX + 3, math.floor(lo + 3.5), 3, 1)
  screen.fill()
end

-- what a sound looks like as it leaves the mouth, a seconds after
local function burst(kind, a, fade)
  if kind == "boum" then
    if a > 0.35 then return end
    local r = 4 + a * 70
    screen.level(util.clamp(math.floor(12 * (1 - a / 0.35) * fade + 0.5), 0, 15))
    screen.move(MX + r, MY + 2)
    screen.circle(MX, MY + 2, r)
    screen.stroke()
  elseif kind == "tchak" then
    if a > 0.22 then return end
    local r = 8 + a * 90
    screen.level(util.clamp(math.floor(15 * (1 - a / 0.22) * fade + 0.5), 0, 15))
    for i = 0, 9 do
      local an = i / 10 * 2 * math.pi + 0.3
      local x, y = MX + math.cos(an) * r, MY + 2 + math.sin(an) * r * 0.6
      screen.move(x, y)
      screen.line(x + math.cos(an) * 3, y + math.sin(an) * 2)
      screen.stroke()
    end
  else
    if a > 0.18 then return end
    screen.level(util.clamp(math.floor(9 * (1 - a / 0.18) * fade + 0.5), 0, 15))
    for i = -2, 2 do
      local d = 16 + a * 160 + (i % 2) * 6
      screen.move(MX + d, MY + i * 2)
      screen.line(MX + d + 5, MY + i * 2)
      screen.move(MX - d, MY + i * 2)
      screen.line(MX - d - 5, MY + i * 2)
    end
    screen.stroke()
  end
end

function S.draw(t)
  screen.clear()
  local fade = 1
  if t > S.DUR - 0.35 then fade = util.clamp((S.DUR - t) / 0.35, 0, 1) end
  -- the title in block letters, three pixels a cell
  local s = 3
  local x0 = math.floor(64 - Title.cells("tchak") * s / 2)
  local offs = Title.offsets("tchak", s)
  -- the latest sound and how open the mouth is
  local open = 0
  for i = 1, #SAYS do
    local ti = T0 + (i - 1) * BEAT
    local a = t - ti
    if a >= 0 then
      open = math.max(open, math.exp(-a / 0.07))
      burst(SAYS[i], a, fade)
    end
  end
  -- after the five, the mouth keeps the beat, quietly
  local last = T0 + (#SAYS - 1) * BEAT
  local nod = 0
  if t > last + BEAT then
    local b = (t - last) / BEAT
    local f = b - math.floor(b)
    nod = math.exp(-f * BEAT / 0.06)
    open = math.max(open, 0.35 * nod)
  end
  lips(open, (6 + 9 * math.min(1, t / 0.4)) * fade)
  -- the letters fly out and land; then they nod on the beat
  for i = 1, #WORD do
    local ti = T0 + (i - 1) * BEAT
    local a = t - ti
    if a >= 0 then
      -- spat out small, it grows as it flies to its place
      local tx, ty = x0 + offs[i], 30
      local e = ease(a / FLY)
      local sz = (e < 0.35) and 1 or ((e < 0.7) and 2 or 3)
      local x = MX - 2 + (tx - MX + 2) * e
      local y = MY + 2 + (ty - MY - 2) * e - math.sin(e * math.pi) * 8
      local land = (a > FLY) and math.exp(-(a - FLY) / 0.08) or 0
      y = y + land * 2 - nod * ((i % 2 == 1) and 2 or 1)
      local l = ((a < FLY) and 15 or (12 + 3 * land)) * fade
      Title.draw(WORD[i], x, y, sz, function() return 0, 0, l end, sz == 3)
    end
  end
  -- the line under it
  if t > last + 0.35 then
    local a = util.clamp((t - last - 0.35) / 0.4, 0, 1)
    screen.font_face(1)
    screen.font_size(8)
    screen.level(util.clamp(math.floor(6 * a * fade + 0.5), 0, 15))
    screen.move(64, 61)
    screen.text_center("beatbox it, the band plays it")
  end
  screen.update()
end

return S
