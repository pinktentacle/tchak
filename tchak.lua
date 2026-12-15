-- tchak
-- beatbox a groove: a drummer
-- and a bass player play it,
-- better
--
-- K3 record: after the count-in,
--   beatbox (boum, tchak, ts)
--   or tap (grid thirds, K2 K3)
-- K2 play; playing: a break,
--   hold: the end
-- K1+K3 a drum solo
-- K1+K2 forget your groove
-- E1 tempo  E2 correction
-- E3 energy
-- K1+E1 style  K1+E2 groove
-- K1+E3 kit
--
-- grid: the kit's lanes, a key
--   per pulse; the bottom row:
--   record, play, solo, energy,
--   mutes
--   (64 and 256: see README)

engine.name = "Tchak"

local K = include("lib/kit")
local G = include("lib/grooves")
local C = include("lib/correct")
local E = include("lib/ear")
local D = include("lib/drummer")
local B = include("lib/bass")
local View = include("lib/view")
local Splash = include("lib/splash")
local splash_t0 = nil      -- the opening plays until splash_t0 + Splash.DUR, or a key

local function splashing()
  return splash_t0 ~= nil and util.time() < splash_t0 + Splash.DUR
end
local function skip_splash()
  if splashing() then splash_t0 = nil; return true end
  return false
end

local g = grid.connect()
-- the grid's keys across and down: 8 x 8, 16 x 8 or 16 x 16
local function grid_size()
  local c, r = g.cols or 0, g.rows or 0
  return c > 0 and math.min(c, 16) or 16, r > 0 and math.min(r, 16) or 8
end
local m_in, m_out

local DATA = _path.data .. "tchak/"
local LOOK = 0.25        -- the conductor plans a bar this long before it
local HOLD = 0.4         -- a grid key held this long: play that drum
local K2_HOLD = 0.6      -- K2 held this long: the end

-- ------------------------------------------------------------------------
-- state

local P = 16
local groove = nil          -- the groove the band plays (an entry of grooves.lua)
local arr = { k = "", s = "", h = "" }   -- what the kit plays, a bar
local mine = {}             -- mine[P] = { P, user = zones, acc, target = groove id, fixed = { k, s, h } }
local ear = E.new()
local lat = { voice = 0.06, demo = 0.02, taps = 0 }   -- how late each input arrives, learned (s)
local k1 = false
local dirty, grid_dirty = true, true
local msg, msg_until = nil, 0

local playing = false
local section = "idle"      -- idle countin record count groove solo break finalfill end
local sec_i = 0             -- bars done in this section
local T_next = nil          -- the next bar's start (util.time)
local bars = 0              -- groove bars since the start
local sec_left = 0
local want_break, want_solo, want_end = false, false, false
local crash_next = false    -- a crash on the next bar's one
local variant = 1
local since_break = 0
local solo_plan, solo_i = nil, 0
local heat = 0
local HEAT_BARS = 32
local band_silent_rec = false   -- the band paused while you recorded
local cyc_start, cyc_dur = nil, 2
local cur_pp, cur_mode = nil, nil
local shown = {}            -- shown[lane][pulse] = { l, v }
local lit = {}              -- lit[lane][pulse] = time struck
local bass_shown = {}       -- this bar's bass notes, { pos, dur, note, t }
local muted = {}            -- muted[group] = true

local rec = nil
local tap_show = nil
local fit_ms = 0
local rng_seed = 1

-- the microphone
local mic_level, mic_hot = 0, 0
local heard_any = false
local sync = { buf = {}, i = 0, off = nil }
local own = {}              -- the sticks we played lately: { t, vel } (for the bleed)
local bleed = { amp = 0, lag = nil, seen = {} }
local live_avg, live_n = 0.05, 0   -- the player's usual peak, over how many hits
local pops = {}             -- the sounds just heard: { t, z, f } (they fly from the mouth)

local send_kit, send_bass_sound   -- the kit and the bass follow the style (below)
local cur_kit, cur_bass = 0, 0    -- what the engine was last told

local function say(s, dur)
  msg = s
  msg_until = util.time() + (dur or 1.6)
  dirty = true
end

local function style_of()
  local i = params:get("style")
  if i > 1 then return G.STYLES[i - 1] end
  return groove and G.STYLE_BY[groove.style] or G.STYLES[1]
end

local function warm() return heat * params:get("warm") / 100 end
local function bpm() return params:get("tempo") * (1 + 0.08 * warm()) end
local function beat_dur() return 60 / bpm() end
local function energy() return util.clamp(params:get("energy") / 100 + 0.5 * warm(), 0, 1) end
local function correction() return params:get("correction") / 100 end
local function input() return ({ "voice", "taps", "demo" })[params:get("input")] end
local function headphones() return params:get("monitor") == 1 end

local DELAY_PULSES = { 1, 2, 3, 4, 6, 8 }
local delay_sent = nil
local function delay_time(bar)
  bar = bar or 4 * beat_dur()
  local t = DELAY_PULSES[params:get("delay_time")] * bar / P
  if not delay_sent or math.abs(t - delay_sent) > 0.002 * delay_sent then
    delay_sent = t
    engine.fx("dtime", t)
  end
end

-- a generator per seed; neighbouring seeds must not start alike (a bare
-- Park-Miller is linear in its seed: seeds 1, 2, 3 draw 0.00001, 0.00002...),
-- so the seed is mixed first, with a product of its halves (all in exact
-- floats: no integer bit tricks, they differ between Lua builds)
local function rng_new(seed)
  local M = 2147483647
  local s = math.floor(math.abs(seed) * 7919 + 104729) % M
  for _ = 1, 3 do
    s = (s * 16807) % M
    local hi, lo = math.floor(s / 46341), s % 46341
    s = (hi * lo * 7 + s) % M
    if s == 0 then s = 1 end
  end
  return function()
    s = (s * 16807) % M
    return (s - 1) / (M - 1)
  end
end
local jit = rng_new(7)

-- each voice's habit: a little ahead or behind, always the same
local habit = {}
for _, v in ipairs(K.VOICES) do
  local h = 0
  for i = 1, #v.id do h = (h * 31 + v.id:byte(i)) % 1009 end
  habit[v.id] = h / 1008 * 2 - 1
end
habit.snare = 0.6   -- the backbeat sits back a little
habit.hat = -0.3

-- ------------------------------------------------------------------------
-- the dispatcher: strokes wait for their moment and are sent on the
-- script's clock, which keeps time even when the page is in the background

local queue = {}

local function sched(t, f)
  local i = #queue
  while i > 0 and queue[i].t > t do i = i - 1 end
  table.insert(queue, i + 1, { t = t, f = f })
end

local function dispatcher()
  while true do
    local e = queue[1]
    if not e then
      clock.sleep(0.004)
    else
      local w = e.t - util.time()
      if w > 0.0012 then
        clock.sleep(math.min(w - 0.0008, 0.02))
      else
        table.remove(queue, 1)
        local ok, err = pcall(e.f)
        if not ok then print("tchak: " .. tostring(err)) end
      end
    end
  end
end

-- ------------------------------------------------------------------------
-- sounding

local midi_mode = 1

local function tune_of(id)
  local st = 0
  if id == "kick" then st = params:get("tune_kick")
  elseif id == "snare" or id == "rim" then st = params:get("tune_snare")
  elseif id == "tom1" or id == "tom2" or id == "tom3" then st = params:get("tune_toms") end
  return 2 ^ (st / 12)
end

local function drum_now(id, vel, var)
  local v = K.BY[id]
  if not v then return end
  if muted[v.group] then return end
  local det = 1 + (jit() - 0.5) * 0.01
  engine.drum(v.index, util.clamp(vel, 0, 1.4), tune_of(id) * det, var or 0)
  if midi_mode == 2 and m_out then
    local n = math.floor(util.clamp(vel, 0.05, 1) * 115 + 0.5)
    m_out:note_on(v.gm, n, 10)
    sched(util.time() + 0.05, function() m_out:note_off(v.gm, 0, 10) end)
  end
end

local function bass_now(note, vel, dur)
  if muted.bass then return end
  engine.bass(440 * 2 ^ ((note - 69) / 12), util.clamp(vel, 0, 1.4), dur)
  if midi_mode == 2 and m_out then
    local ch = params:get("bass_ch")
    local n = math.floor(util.clamp(vel, 0.05, 1) * 115 + 0.5)
    m_out:note_on(note, n, ch)
    sched(util.time() + dur, function() m_out:note_off(note, 0, ch) end)
  end
end

local function click_now(vel)
  if params:get("click") == 1 then return end
  local v = vel * ((headphones() or not rec) and 1 or 0.5)
  engine.click(v)
  own[#own + 1] = { t = util.time(), vel = v }
  if #own > 16 then table.remove(own, 1) end
end

-- ------------------------------------------------------------------------
-- time inside a bar: the style's swing pushes every second sixteenth late

local function swing_amount()
  return util.clamp(style_of().swing * params:get("swing") / 50, 0, 1)
end

local function place(pos)
  if P == 16 then
    local i = math.floor(pos)
    local f = pos - i
    local function at(q) return q + ((q % 2 == 1) and swing_amount() / 3 or 0) end
    local a, b = at(i), at(i + 1)
    return (a + (b - a) * f) / 4
  end
  return pos / 3
end

-- ------------------------------------------------------------------------
-- the arrangement: what the kit plays, from the groove and from you

local function choose_groove(want)
  local st = params:get("style")
  local sid = (st > 1) and G.STYLES[st - 1].id or nil
  local list = G.for_style(sid, P)
  if #list == 0 then
    local other = (P == 16) and 12 or 16
    list = G.for_style(sid, other)
    if #list > 0 then P = other end
  end
  local gr = nil
  if want then gr = G.BY[want] end
  if not gr or gr.P ~= P or (sid and gr.style ~= sid) then
    local pick = G.LIST[params:get("groove")]
    if pick and pick.P == P and (not sid or pick.style == sid) then gr = pick end
  end
  groove = gr or list[1]
end

-- the lines a groove's kit plays, with your strokes (a zone string) in
-- them: your kicks and snares, your hats; under your kicks and snares the
-- hat the groove has there (a beatboxer cannot say both at once); if you
-- said no hat at all, the groove's
local function lines_from(line, acc, gr)
  local k, s, h = {}, {}, {}
  local said_hat = line:find("[3o]") ~= nil
  for p = 1, P do
    local z = line:sub(p, p)
    local a = acc and acc:sub(p, p) or "."
    local gk, gs, gh = gr.k:sub(p, p), gr.s:sub(p, p), gr.h:sub(p, p)
    k[p], s[p], h[p] = ".", ".", "."
    if z == "1" then
      k[p] = (a == "X") and "X" or "x"
      h[p] = gh
    elseif z == "2" then
      local cross = (gs == "r")
      s[p] = cross and "r" or ((a == "X") and "X" or ((a == "g") and "g" or "x"))
      h[p] = gh
    elseif z == "3" then
      h[p] = (gh == "X" or a == "X") and "X" or "x"
    elseif z == "o" then
      h[p] = "o"
    else
      if not said_hat then h[p] = gh end
      if gs == "g" then s[p] = "g" end
    end
  end
  return table.concat(k), table.concat(s), table.concat(h)
end

local function arrange()
  if not groove or groove.P ~= P then choose_groove() end
  local m = mine[P]
  local k, s, h = groove.k, groove.s, groove.h
  if m then
    if m.fixed then
      k, s, h = m.fixed.k, m.fixed.s, m.fixed.h
    else
      local user = C.parse(m.user, P)
      local t = C.parse(G.mouth_line(groove), P)
      local res = C.morph(user, t, correction(), P)
      k, s, h = lines_from(C.render(res, P), m.acc, groove)
    end
  end
  arr = { k = k, s = s, h = h }
  grid_dirty = true
  dirty = true
  send_kit()
  send_bass_sound()
end

-- ------------------------------------------------------------------------
-- the state on disk: what you recorded, what the ear learned of your voice

local function ser(v, ind)
  ind = ind or ""
  local t = type(v)
  if t == "number" then return string.format("%.6g", v) end
  if t == "boolean" then return tostring(v) end
  if t == "string" then return string.format("%q", v) end
  if t ~= "table" then return "nil" end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local out = { "{" }
  for _, k in ipairs(keys) do
    local ks = (type(k) == "string" and k:match("^[%a_][%w_]*$")) and k or ("[" .. ser(k) .. "]")
    out[#out + 1] = ind .. "  " .. ks .. " = " .. ser(v[k], ind .. "  ") .. ","
  end
  out[#out + 1] = ind .. "}"
  return table.concat(out, "\n")
end

local function save_state()
  util.make_dir(DATA)
  local f = io.open(DATA .. "state.lua", "w")
  if not f then return end
  f:write("return " .. ser({ version = 1, ear = E.VERSION, mine = mine, protos = ear.protos, lat = lat, seed = rng_seed }) .. "\n")
  f:close()
end

local function load_state()
  local f = io.open(DATA .. "state.lua", "r")
  if not f then return end
  local s = f:read("*a")
  f:close()
  local ok, t = pcall(function() return load(s, "state", "t", {})() end)
  if ok and type(t) == "table" and t.version == 1 then
    mine = t.mine or {}
    -- prototypes of an older ear measured other things: start again
    if t.ear == E.VERSION then ear = E.new(t.protos) end
    if type(t.lat) == "table" then
      for k, v in pairs(t.lat) do if lat[k] and tonumber(v) then lat[k] = tonumber(v) end end
    end
    rng_seed = tonumber(t.seed) or 1
  end
end

-- ------------------------------------------------------------------------
-- the conductor

local LANE = {
  crash = 1, ride = 1, bell = 1, tom1 = 1, tom2 = 1, tom3 = 1,
  hat = 2, open = 2, pedal = 2,
  snare = 3, rim = 3, clap = 3,
  kick = 4,
}

local function vary_amount(mode)
  local a = params:get("variation") / 100
  a = a * (0.5 + 0.5 * energy())
  if mode == "solo" then a = a * 0.5 end
  if rec then a = a * 0.3 end
  return a
end

local function bass_on() return params:get("bass") == 2 and energy() >= 0.1 end

local function plan_cycle(T, k, mode)
  local dur = 4 * beat_dur()
  local st = style_of()
  local pp = (sec_i % 4) + 1
  local loose = 1 - params:get("tight") / 100
  local spread = 0.24 * params:get("dynamics") / 100
  local e = energy()
  local ev, filled = {}, false
  local nshown = { {}, {}, {}, {} }
  local nbass = {}
  if mode == "metronome" or mode == "count" then
    for b = 0, 3 do
      local t = T + b * dur / 4
      local v = (b == 0) and 1.0 or 0.7
      sched(t, function() click_now(v) end)
    end
  else
    local fill = false
    if mode == "groove" then
      fill = (pp == 4) and e > 0.12 and not want_end
    end
    ev, filled = D.bar({
      P = P, arr = arr, mode = mode, pp = pp, energy = e, amount = vary_amount(mode),
      new_rng = rng_new, seed = variant, style = st,
      b = (math.floor(bars / 8) % 2 == 1), crash = crash_next and (mode == "groove" or mode == "solo"),
      fill = fill, solo = (mode == "solo" and solo_plan) and solo_plan[solo_i] or nil,
    })
    crash_next = false
  end
  for _, x in ipairs(ev) do
    local beats = place(x.pos)
    local jitter = ((jit() + jit() + jit()) / 3 - 0.5) * 2 * (0.003 + 0.014 * loose)
      + (habit[x.v] or 0) * 0.006 * loose
    local t = T + beats * dur / 4 + jitter
    local vel = x.vel * (0.82 + 0.25 * e) * (1 - spread / 2 + spread * jit())
    local id, var = x.v, x.var
    if x.flam then sched(t - 0.022, function() drum_now(id, vel * 0.45) end) end
    local lane = LANE[id]
    local p = math.floor(x.pos + 0.5) % P
    sched(t, function()
      drum_now(id, vel, var)
      if lane then
        lit[lane] = lit[lane] or {}
        lit[lane][p] = util.time()
      end
    end)
    if lane then
      local l = util.clamp(3 + 9 * x.vel, 2, 12)
      if not nshown[lane][p] or nshown[lane][p].l < l then nshown[lane][p] = { l = l, o = (id == "open") } end
    end
  end
  -- the bass
  if bass_on() and mode ~= "metronome" and mode ~= "count" then
    local notes = {}
    local key = params:get("key")
    local prog = st.progs[((variant - 1) % #st.progs) + 1]
    if mode == "groove" or mode == "solo" or mode == "finalfill" then
      local bar_i = (mode == "groove") and pp or ((sec_i % 4) + 1)
      notes = B.line({ P = P, k = arr.k, style = st.bass, scale = st.scale, prog = prog, bar = bar_i,
        key = key, energy = e, rng = rng_new(variant * 31 + bar_i * 977) })
    elseif mode == "break" and (variant % 2) == 1 then
      notes = { { pos = 0, dur = P * 0.9, note = B.key_note(key), vel = 0.95 } }
    elseif mode == "end" then
      notes = { { pos = 0, dur = P * 1.5, note = B.key_note(key), vel = 1.0 } }
    end
    for _, n in ipairs(notes) do
      local t = T + place(n.pos) * dur / 4 + (jit() - 0.5) * 0.008 * loose
      local len = n.dur * dur / P
      local note, vel = n.note, n.vel * (0.85 + 0.2 * e)
      sched(t, function() bass_now(note, vel, len) end)
      nbass[#nbass + 1] = { pos = n.pos, dur = n.dur, note = n.note, t = t }
    end
  end
  sched(T, function()
    shown = nshown
    bass_shown = nbass
    cyc_start, cyc_dur = T, dur
    cur_pp = (mode == "groove") and pp or nil
    cur_mode = mode
    grid_dirty = true
  end)
  return dur, filled
end

local function new_solo()
  local e = energy()
  local n = (e > 0.6) and 4 or 2
  local sl = params:get("solo_len")
  if sl > 1 then n = ({ 2, 4, 8 })[sl - 1] end
  rng_seed = rng_seed + 1
  solo_plan = D.solo_plan(arr, P, n, e, rng_new(rng_seed * 7919))
  solo_i = 0
  return n
end

-- what comes after this bar
local function next_section()
  if section == "countin" then
    section = "record"
    sec_left = rec.n
    return
  end
  if section == "record" then
    if playing and not band_silent_rec then
      section = "groove"
    else
      section = "count"
      sec_left = 1
    end
    band_silent_rec = false
    return
  end
  if section == "count" then
    if want_end then section = "idle"; playing = false; want_end = false; return end
    section = "groove"
    playing = true
    crash_next = true
    return
  end
  if section == "break" then
    section = "groove"
    crash_next = true
    variant = variant + 1
    return
  end
  if section == "solo" then
    section = "groove"
    crash_next = true
    solo_plan = nil
    variant = variant + 1
    return
  end
  if section == "finalfill" then
    section = "end"
    sec_left = 1
    return
  end
  if section == "end" then
    section = "idle"
    playing = false
    want_end = false
    heat = 0
    return
  end
  if section == "groove" then
    if want_end then
      section = "finalfill"
      sec_left = 1
      return
    end
    local bm = params:get("breaks")
    if (bm == 2 and since_break >= 8) or (bm == 3 and since_break >= 16) then want_break = true end
    local auto_solo = params:get("solos") == 2 and bars > 0 and bars % 16 == 0 and energy() > 0.4
    if want_break then
      want_break = false
      section = "break"
      sec_left = 1
      since_break = 0
      return
    end
    if want_solo or auto_solo then
      want_solo = false
      section = "solo"
      sec_left = new_solo()
    end
  end
end

local function process_recording() end   -- defined below

local function conductor()
  while true do
    if section == "idle" or T_next == nil then
      clock.sleep(0.02)
    else
      local wait = (T_next - LOOK) - util.time()
      if wait > 0 then clock.sleep(math.min(wait, 0.05)) end
      if section ~= "idle" and T_next and util.time() >= T_next - LOOK then
        local T = T_next
        local was = section
        if section == "solo" and (want_break or want_end) then sec_left = 0 end
        if sec_left <= 0 and section ~= "groove" then next_section() end
        if section == "groove" and was == "groove" then next_section() end
        if section ~= was then sec_i = 0 end
        if section == "idle" then
          T_next = nil
        else
          local mode = section
          if section == "countin" then mode = "metronome" end
          if section == "record" then
            mode = (playing and headphones()) and "groove" or "metronome"
            if not (playing and headphones()) then band_silent_rec = true end
            if rec then rec.state = "record" end
          end
          if section == "solo" then solo_i = solo_i + 1 end
          if section == "groove" or section == "solo" then
            since_break = since_break + 1
            if not rec then heat = math.min(1, heat + 1 / HEAT_BARS) end
          end
          local dur, filled = plan_cycle(T, bars, mode)
          if filled then crash_next = true end
          if mode == "groove" then bars = bars + 1 end
          delay_time(dur)
          if section == "countin" then rec.T0 = T + dur end
          sec_i = sec_i + 1
          sec_left = sec_left - 1
          T_next = T + dur
          if section == "record" and rec and sec_left <= 0 then
            rec.T_end = T_next
            local fin = T_next
            clock.run(function()
              local w = fin + 0.12 - util.time()
              if w > 0 then clock.sleep(w) end
              process_recording()
            end)
          end
          dirty = true
        end
      end
    end
  end
end

-- ------------------------------------------------------------------------
-- the ear: the engine's onsets, lined up with the script's clock

local function srv_to_lua(t)
  if sync.off then return t + sync.off end
  return util.time() - 0.05
end

local function on_lv(t, level, lift)
  local o = util.time() - t
  sync.i = sync.i % 40 + 1
  sync.buf[sync.i] = o
  local m = math.huge
  for _, x in pairs(sync.buf) do if x < m then m = x end end
  -- a restarted engine starts its clock again: forget the old offsets
  if sync.off and o < sync.off - 1 then sync.buf = { o }; sync.i = 1; m = o end
  sync.off = m
  -- the level as the ear hears it: a quiet microphone lifted (lift 1 with
  -- the microphone off), so the mouth opens with a phone's voice too
  mic_level = (level or 0) * (lift or 1)
  if mic_level > 0.002 then heard_any = true end
end

local function recording_view()
  return rec ~= nil and (rec.state == "record" or rec.state == "countin" or rec.state == "wait")
end

-- an onset near one of our own sticks, no louder than their echo in the
-- microphone: the room, not you
local function is_bleed(t, peak)
  if headphones() or bleed.amp <= 0 or not bleed.lag then return false end
  for _, c in ipairs(own) do
    local d = t - (c.t + bleed.lag)
    if d > -0.035 and d < 0.06 and peak < 3 * bleed.amp then return true end
  end
  return false
end

local function live_play()
  local m = params:get("live")
  if m == 1 then return false end
  if input() == "demo" then return false end
  if m == 2 then return headphones() end
  return true
end

local function add_tap(t, z, v, extra)
  if not recording_view() then return end
  local tap = { t = t, z = z, v = v }
  if extra then for k, x in pairs(extra) do tap[k] = x end end
  rec.taps[#rec.taps + 1] = tap
  if rec.T0 then
    local b = (t - rec.T0) / rec.bd
    tap.f = (b / 4) % 1
    tap_show.taps[#tap_show.taps + 1] = tap
  end
end

local function sensitivity() return params:get("sens") / 100 end

local function on_hit(a)
  local id, t, peak = a[1], a[2], a[3]
  if not (id and t and peak) then return end
  local src = input()
  if src == "taps" then return end
  -- the gate is on the level the ear heard: a quiet microphone comes
  -- lifted (a[9], 1 to 31.6), its room's floor near -48 dBFS, and what does
  -- not stand out of that floor the engine has dropped already
  local lift = a[9] or 1
  local gate = 0.02 * 10 ^ (-1.5 * sensitivity())
  if peak * lift < gate then return end
  local tl = srv_to_lua(t)
  local h = { peak = peak, low = a[4], mid = a[5], high = a[6], cen = a[7], flat = a[8], lift = lift }
  local pt = E.point(h)
  local z = E.classify(ear, pt)
  -- the count-in, in the room: what the microphone hears of our sticks
  if rec and rec.state == "countin" and not headphones() and src == "voice"
    and rec.T0 and tl < rec.T0 - 0.6 * rec.bd then
    for _, c in ipairs(own) do
      local d = tl - c.t
      if d > 0 and d < 0.4 then
        bleed.seen[#bleed.seen + 1] = d
        bleed.amp = math.max(bleed.amp, peak)
        table.sort(bleed.seen)
        bleed.lag = bleed.seen[math.max(1, math.floor(#bleed.seen / 2 + 0.5))]
        return
      end
    end
  end
  if src == "voice" and is_bleed(tl, peak) then return end
  mic_hot = util.time()
  -- the strength of a hit is against the player's own usual peak, so a far
  -- or quiet microphone plays as loud as a near one: the mean of the first
  -- hits (from the first, not from a guess), then a running average
  live_n = live_n + 1
  live_avg = live_avg + math.max(0.15, 1 / live_n) * (peak - live_avg)
  local f = 0.5
  if rec and rec.T0 then f = (((tl - (lat[src] or 0)) - rec.T0) / rec.bd / 4) % 1
  elseif cyc_start and section ~= "idle" then f = ((tl - cyc_start) / cyc_dur) % 1 end
  pops[#pops + 1] = { t = util.time(), z = z, f = f }
  if #pops > 8 then table.remove(pops, 1) end
  if live_play() and not (section ~= "idle" and not recording_view()) then
    drum_now(({ "kick", "snare", "hat" })[z], util.clamp((peak / math.max(live_avg, 1e-6)) ^ 0.5 * 0.8, 0.3, 1.2))
  end
  add_tap(tl - (lat[src] or 0) - params:get("latency") / 1000, z, nil, { pt = pt, peak = peak, id = id })
  dirty = true
end

local function on_tail(a)
  local id, hl = a[1], a[2]
  if not rec then return end
  for i = #rec.taps, math.max(1, #rec.taps - 4), -1 do
    local t = rec.taps[i]
    if t.id == id then
      t.open = (hl or 0) > 0.1   -- measured: closed 0.00-0.04, open 0.20-0.35
      return
    end
  end
end

local function osc_in(path, args)
  if path == "/tchak/lv" then on_lv(args[1], args[2], args[3])
  elseif path == "/tchak/hit" then on_hit(args)
  elseif path == "/tchak/tail" then on_tail(args) end
end

-- ------------------------------------------------------------------------
-- recording

-- the demo beatboxer: a groove of the style, said with a voice's timing
local function demo_say(r)
  local st = params:get("style")
  local list = G.for_style((st > 1) and G.STYLES[st - 1].id or nil, nil)
  rng_seed = rng_seed + 1
  local rnd = rng_new(rng_seed * 131 + 17)
  local gr = list[math.floor(rnd() * #list) + 1]
  local line = G.mouth_line(gr)
  local snare_k = rnd() < 0.3
  r.demo = { id = gr.id, line = line }
  local Pd = gr.P
  local bd = r.bd
  for c = 0, r.n - 1 do
    for p = 1, Pd do
      local ch = line:sub(p, p)
      if ch ~= "." then
        local kind = ({ ["1"] = 1, ["2"] = snare_k and 5 or 2, ["3"] = 3, o = 4 })[ch]
        local beat = ((p - 1) % (Pd // 4) == 0)
        local t = r.T0 + (c * 4 + (p - 1) * 4 / Pd) * bd + 0.008 + (rnd() * 2 - 1) * 0.01
        local vel = (beat and 0.95 or 0.78) * (0.9 + 0.2 * rnd())
        local var = rnd() * 2 - 1
        sched(t, function() engine.mouth(kind, vel, var) end)
      end
    end
  end
end

local function start_recording()
  if rec then return end
  local n = ({ 1, 2, 4 })[params:get("rec_bars")] or 2
  rec = { state = "countin", n = n, taps = {}, P = P, bd = beat_dur(), src = input() }
  tap_show = { taps = {}, t0 = nil }
  bleed.seen = {}
  if not headphones() then bleed.amp = 0; bleed.lag = nil end
  if section == "idle" then
    if params:get("countin") == 2 then
      section = "countin"
      sec_left = 1
    else
      section = "record"
      sec_left = n
      rec.state = "record"
    end
    T_next = util.time() + 0.15
    if section == "record" then rec.T0 = T_next end
    bars = 0
  else
    rec.state = "wait"
    rec.T0 = T_next
    section = "record"
    sec_left = n
  end
  if rec.src == "demo" then
    -- the demo starts when the recording does
    clock.run(function()
      while rec and not rec.T0 do clock.sleep(0.02) end
      if rec then demo_say(rec) end
    end)
  end
  say(({ voice = "beatbox!", taps = "tap!", demo = "listen to the demo" })[rec.src], 1.2)
end

-- a tap from the grid, the keys, pads or a keyboard (1 kick 2 snare 3 hat)
local function zone_tap(z, v)
  v = v or 0.9
  drum_now(({ "kick", "snare", "hat" })[z], v)
  add_tap(util.time() - params:get("latency") / 1000 - lat.taps, z, v)
  dirty = true
end

local function candidates(Pc)
  local st = params:get("style")
  local list = G.for_style((st > 1) and G.STYLES[st - 1].id or nil, Pc)
  local out = {}
  for i, gr in ipairs(list) do out[i] = C.parse(G.mouth_line(gr), Pc) end
  return out, list
end

process_recording = function()
  if not rec then return end
  local r = rec
  rec = nil
  local bd = r.bd
  -- the voice's sounds, grouped: the ear learns this voice
  local vt, pts, peaks = {}, {}, {}
  local top = 0
  for _, t in ipairs(r.taps) do if t.peak then top = math.max(top, t.peak) end end
  local keep = {}
  for _, t in ipairs(r.taps) do
    -- a breath, a lip noise: far quieter than the rest
    if not t.peak or t.peak >= 0.1 * top then keep[#keep + 1] = t end
  end
  for _, t in ipairs(keep) do
    if t.pt then vt[#vt + 1] = t; pts[#pts + 1] = t.pt; peaks[#peaks + 1] = t.peak end
  end
  if #vt >= 4 then
    local zones, cen, n = E.group(ear, pts)
    for i, t in ipairs(vt) do t.z = zones[i] end
    E.learn(ear, cen, n)
  end
  local zs = {}
  for i, t in ipairs(vt) do zs[i] = t.z end
  local vs = E.strengths(peaks, zs)
  for i, t in ipairs(vt) do t.v = vs[i] end
  local taps = {}
  for _, t in ipairs(keep) do
    local b = (t.t - r.T0) / bd
    if b >= -0.45 and b < r.n * 4 - 0.3 then taps[#taps + 1] = { b = b, z = t.z, v = t.v or 0.9, open = t.open } end
  end
  if #taps < 2 then
    local quiet = (r.src == "voice") and not heard_any
    say(quiet and "heard nothing: is the input on?" or "heard nothing", 2.2)
    if section == "count" and not playing then section = "idle"; T_next = nil; queue = {} end
    return
  end
  local meters = { 16, 12 }
  if params:get("division") == 2 then meters = { 16 } elseif params:get("division") == 3 then meters = { 12 } end
  local t_fit = util.time()
  local res = C.correct(taps, r.n, correction(), {
    meters = meters, prior = r.P, bd = bd, yield = function() clock.sleep(0) end,
  }, function(Pc) return (candidates(Pc)) end)
  fit_ms = (util.time() - t_fit) * 1000
  local _, list = candidates(res.P)
  -- learn how late this input is: the grid's offset, and the whole pulses
  -- the pattern was turned by
  local late = res.fit.offset * bd + (res.rot or 0) * (4 / res.P) * bd
  local src = r.src or "taps"
  if math.abs(res.fit.offset) < 0.3 * (4 / res.P) or (res.rot or 0) ~= 0 then
    lat[src] = util.clamp((lat[src] or 0) + 0.5 * late, -0.08, 0.4)
  end
  if res.P ~= P then P = res.P end
  local target = res.target and list[res.target] or nil
  local acc = {}
  for p = 1, res.P do
    local e = res.user[p]
    acc[p] = (e and e.v >= 1.12) and "X" or ((e and e.z == 2 and e.v <= 0.5) and "g" or ".")
  end
  mine[res.P] = { P = res.P, user = C.render(res.user, res.P), acc = table.concat(acc), target = target and target.id or nil }
  if target and params:get("groove") == 0 then groove = target end
  if not groove or groove.P ~= P then choose_groove() end
  arrange()
  save_state()
  -- the sounds slide to their places
  for _, t in ipairs(tap_show.taps) do
    local x = t.f * res.P
    local k = math.floor((x * (1 + res.fit.slope) - res.fit.offset * res.P / 4) + 0.5) - (res.rot or 0)
    t.to = (k % res.P) / res.P
    t.z = t.z
  end
  tap_show.t0 = util.time()
  say(target and ("close to " .. target.name) or "yours", 1.8)
end

-- ------------------------------------------------------------------------
-- starting, breaking, ending

local function start()
  if section ~= "idle" then return end
  section = "count"
  sec_left = 1
  playing = false
  T_next = util.time() + 0.12
  bars = 0
  heat = 0
  since_break = 0
  variant = variant + 1
  dirty = true
end

-- ------------------------------------------------------------------------
-- the mix

local function place_voice(v)
  local db = params:get("mix_" .. v.group)
  local m = (db <= -30) and 0 or 10 ^ (db / 20)
  engine.place(v.index, v.pan * params:get("width") / 100, v.gain * ((cur_kit == 1) and v.g808 or 1) * m)
end

local function place_all()
  for _, v in ipairs(K.VOICES) do place_voice(v) end
  local db = params:get("mix_bass")
  engine.place(K.BASS, K.BASS_PAN, K.BASS_GAIN * K.BASS_SOUND_GAIN[cur_bass + 1] * ((db <= -30) and 0 or 10 ^ (db / 20)))
end

local ECHO_ON = {
  { snare = true, rim = true, clap = true },
  { snare = true, rim = true, clap = true, tamb = true, shaker = true, cowbell = true, tom1 = true, tom2 = true, tom3 = true },
}
local function send_delays()
  local amt = params:get("delay") / 100
  local on = ECHO_ON[params:get("delay_on")]
  for _, v in ipairs(K.VOICES) do
    engine.send(v.index, (on == nil or on[v.id]) and amt or 0)
  end
  engine.send(K.BASS, (on == nil) and amt or 0)
end

local function kit_index()
  local k = params:get("kit")
  if k == 1 then return (style_of().kit or 1) - 1 end
  return k - 2
end
local kit_sent = nil
send_kit = function()
  local k = kit_index()
  if k ~= kit_sent then
    kit_sent = k
    cur_kit = k
    engine.kit(k)
    place_all()
  end
end

local bass_sent = nil
send_bass_sound = function()
  local b = params:get("bass_sound")
  local k = (b == 1) and ((style_of().bass == "sub") and 2 or ((style_of().id == "house") and 1 or 0)) or (b - 2)
  if k ~= bass_sent then
    bass_sent = k
    cur_bass = k
    engine.bass_sound(k)
    place_all()
  end
end

-- ------------------------------------------------------------------------
-- the screen

local SECTION_WORDS = {
  idle = "ready", countin = "count-in", record = "recording", count = "1 2 3 4",
  groove = "groove", solo = "solo", ["break"] = "break", finalfill = "the end", ["end"] = "",
}

function redraw()
  if splashing() then
    Splash.draw(util.time() - splash_t0)
    return
  end
  local now = util.time()
  if msg and now > msg_until then msg = nil end
  local lanes = { {}, {}, {}, {} }
  if section == "idle" or recording_view() then
    -- at rest the lanes show what the kit will play
    if not recording_view() then
      for p = 0, P - 1 do
        local function put(lane, l) lanes[lane][p] = { l = l } end
        local k, s, h = arr.k:sub(p + 1, p + 1), arr.s:sub(p + 1, p + 1), arr.h:sub(p + 1, p + 1)
        if k ~= "." and k ~= "" then put(4, (k == "X") and 12 or 9) end
        if s ~= "." and s ~= "" then put(3, (s == "g") and 3 or ((s == "X") and 12 or 9)) end
        if h ~= "." and h ~= "" then
          put(2, (h == "o") and 10 or ((h == "X") and 9 or 6))
          lanes[2][p].o = (h == "o")
        end
      end
    end
  else
    for lane = 1, 4 do
      for p, c in pairs(shown[lane] or {}) do
        local t = lit[lane] and lit[lane][p]
        lanes[lane][p] = { l = c.l, o = c.o, age = t and (now - t) or nil }
      end
    end
  end
  local phase
  if cyc_start and section ~= "idle" then phase = util.clamp((now - cyc_start) / cyc_dur, 0, 0.999) end
  local sec = SECTION_WORDS[section] or section
  local countin
  if (section == "countin" or section == "count") and cyc_start then
    local bf = math.max(0, (now - cyc_start) / (cyc_dur / 4))
    local b = math.floor(bf)
    if section == "countin" then
      sec = "in " .. math.max(1, 4 - b)
      countin = { n = math.max(1, 4 - b), f = bf - b }
    else
      countin = { n = math.min(4, b + 1), f = bf - b }
    end
    msg = nil
  elseif section == "record" and rec and rec.T0 then
    local c = math.floor((now - rec.T0) / (4 * rec.bd)) + 1
    sec = "rec " .. util.clamp(c, 1, rec.n) .. "/" .. rec.n
  end
  if cur_mode == "groove" and section == "groove" and cur_pp == 4 then sec = "fill" end
  local anim
  if tap_show and tap_show.t0 then anim = (now - tap_show.t0) / 0.6 end
  local bass = {}
  if section ~= "idle" then
    for _, n in ipairs(bass_shown) do
      bass[#bass + 1] = { pos = n.pos, dur = n.dur, note = n.note, age = now - n.t }
    end
  end
  local src = input()
  local pp_ = {}
  for _, x in ipairs(pops) do
    if now - x.t < 0.3 then pp_[#pp_ + 1] = { age = now - x.t, z = x.z, f = x.f } end
  end
  View.draw({
    P = P, phase = phase, lanes = lanes, bass = bass,
    rec = (recording_view() or (tap_show and anim and anim < 3)) and tap_show and { taps = tap_show.taps, anim = anim } or nil,
    groove = groove and groove.name or "", style = style_of().name,
    section = sec, bpm = bpm(),
    input = ({ voice = "voice", taps = "taps", demo = "demo" })[src],
    kit = (kit_index() == 1) and "808" or "kit",
    correction = correction(), energy = energy(), heat = warm(),
    pp = (section ~= "idle") and cur_pp or nil,
    countin = countin, msg = msg,
    cyc_age = (phase and cyc_start) and (now - cyc_start) or nil,
    bright = (cur_pp == 1) or cur_mode == "break",
    mouth = (src ~= "taps") and { level = util.clamp(mic_level * 6, 0, 1), hot = (now - mic_hot) < 0.08 } or nil,
    pops = pp_,
  }, now)
end

-- ------------------------------------------------------------------------
-- the grid: the kit's lanes, the bass, a column a pulse; then what is played
-- and muted. On 64 keys, half the cycle (eight pulses, or six of twelve). On
-- 256, rows 10 to 16 are the three pads, to play along.

local held = {}
local zone_flash = nil
local second_half = false
local MUTES = { "kick", "snare", "hats", "cymbals", "perc", "bass" }

-- by the number of keys: the bass' row, the first keys of what is played,
-- of the energy and of the mutes, the half of the cycle, the pads' first row
local LAYOUT = {
  [64] = { bass = 6, rec = { 1, 7 }, play = { 2, 7 }, solo = { 3, 7 }, energy = { 5, 7 },
    mutes = { 1, 8 }, half = { 8, 8 } },
  [128] = { bass = 7, rec = { 1, 8 }, play = { 2, 8 }, solo = { 3, 8 }, energy = { 5, 8 },
    mutes = { 10, 8 } },
  [256] = { bass = 7, rec = { 1, 8 }, play = { 2, 8 }, solo = { 3, 8 }, energy = { 5, 8 },
    mutes = { 10, 8 }, pads = 10 },
}

local function grid_layout()
  local cols, rows = grid_size()
  return LAYOUT[cols < 16 and 64 or (rows > 8 and 256 or 128)]
end

-- the pads: low, middle, high (on sixteen columns, whatever the grid's size)
local function zone_of_x(x)
  x = (x - 0.5) * 16 / grid_size() + 0.5
  if x <= 5 then return 1 end
  if x <= 11 then return 2 end
  return 3
end

-- the pulses shown: the first one less one, how many
local function pulses_shown()
  local cols = grid_size()
  if cols >= 16 then return 0, math.min(P, 16) end
  local n = math.min(P // 2, cols)
  return second_half and n or 0, n
end

local function grid_redraw()
  if not g then return end
  g:all(0)
  local now = util.time()
  local cols, rows = grid_size()
  local L = grid_layout()
  if splashing() then
    -- the opening on the grid: a ripple from the middle at each sound; drawn
    -- on sixteen by eight, whatever the grid's size
    local t = now - splash_t0
    for i = 0, 4 do
      local a = t - (0.45 + i * 0.25)
      if a >= 0 and a < 0.6 then
        local r = a * 22
        for x = 1, cols do
          for y = 1, rows do
            local gx, gy = (x - 0.5) * 16 / cols + 0.5, (y - 0.5) * 8 / rows + 0.5
            local d = math.sqrt((gx - 8.5) ^ 2 + ((gy - 4.5) * 1.6) ^ 2)
            local l = math.floor(12 * (1 - a / 0.6) * math.max(0, 1 - math.abs(d - r) / 1.5) + 0.5)
            if l > 0 then g:led(x, y, util.clamp(l, 0, 15)) end
          end
        end
      end
    end
    g:refresh()
    return
  end
  local function pads(y0, y1)
    for x = 1, cols do
      local z = zone_of_x(x)
      local l = ({ 2, 3, 4 })[z]
      if zone_flash and z == zone_flash.z and now - zone_flash.t < 0.12 then l = 12 end
      for y = y0, y1 do g:led(x, y, l) end
    end
  end
  if recording_view() then
    pads(1, L.rec[2] - 1)
  else
    local col
    if cyc_start and section ~= "idle" then
      col = math.floor(util.clamp((now - cyc_start) / cyc_dur, 0, 0.999) * P)
    end
    local p0, n = pulses_shown()
    for p = p0, p0 + n - 1 do
      local x = p + 1
      local k, s, h = arr.k:sub(x, x), arr.s:sub(x, x), arr.h:sub(x, x)
      local lv = { 0, 0, 0, 0, 0, 0, 0 }
      if h == "o" then lv[2] = 10 end
      if h ~= "." and h ~= "o" and h ~= "" then lv[3] = (h == "X") and 10 or 6 end
      if s ~= "." and s ~= "" then lv[4] = (s == "g") and 3 or ((s == "X") and 12 or 8) end
      if k ~= "." and k ~= "" then lv[5] = (k == "X") and 12 or 8 end
      local c = shown[1] and shown[1][p]
      if c then lv[1] = math.floor(c.l * 0.7) end
      for lane = 1, 4 do
        local t = lit[lane] and lit[lane][p]
        if t and now - t < 0.12 then
          local y = ({ 1, 3, 4, 5 })[lane]
          lv[y] = 15
        end
      end
      for _, b in ipairs(bass_shown) do
        if math.floor(b.pos) == p then lv[L.bass] = util.clamp(math.floor((b.note - 20) / 3), 3, 13) end
      end
      for y = 1, L.bass do
        local l = lv[y]
        if col == p and l < 2 and y <= 5 then l = 2 end
        g:led(x - p0, y, util.clamp(l, 0, 15))
      end
    end
  end
  if L.pads then pads(L.pads, rows) end
  -- what is played, what is muted
  local function led(k, dx, l) g:led(L[k][1] + dx, L[k][2], l) end
  led("rec", 0, recording_view() and 15 or 5)
  led("play", 0, (section ~= "idle") and 12 or 5)
  led("solo", 0, (section == "solo") and 15 or 4)
  local e = params:get("energy")
  for i = 1, 4 do led("energy", i - 1, (e >= i * 25 - 12) and 10 or 2) end
  for i, grp in ipairs(MUTES) do led("mutes", i - 1, muted[grp] and 2 or 9) end
  if L.half then led("half", 0, second_half and 12 or 4) end
  g:refresh()
end

local function edit_step(row, x)
  if x > P then return end
  local m = mine[P]
  local fixed = { k = arr.k, s = arr.s, h = arr.h }
  local function set(line, ch) fixed[line] = fixed[line]:sub(1, x - 1) .. ch .. fixed[line]:sub(x + 1) end
  local sound
  if row == 5 then
    local c = fixed.k:sub(x, x)
    local n = ({ ["."] = "x", x = "X", X = "." })[c] or "."
    set("k", n)
    if n ~= "." then sound = "kick" end
  elseif row == 4 then
    local c = fixed.s:sub(x, x)
    local n = ({ ["."] = "x", x = "X", X = "g", g = "r", r = "." })[c] or "."
    set("s", n)
    if n ~= "." then sound = (n == "r") and "rim" or "snare" end
  elseif row == 3 then
    local c = fixed.h:sub(x, x)
    local n = ({ ["."] = "x", x = "X", X = ".", o = ".", p = "." })[c] or "."
    set("h", n)
    if n ~= "." then sound = "hat" end
  elseif row == 2 then
    local c = fixed.h:sub(x, x)
    set("h", (c == "o") and "x" or "o")
    sound = (c == "o") and "hat" or "open"
  else
    return
  end
  m = m or { P = P, user = G.mouth_line({ P = P, k = arr.k, s = arr.s, h = arr.h }) }
  m.fixed = fixed
  mine[P] = m
  arrange()
  save_state()
  if sound then drum_now(sound, (sound == "snare" and fixed.s:sub(x, x) == "g") and 0.3 or 0.85) end
end

local function k2_press()
  if section == "idle" then
    start()
  elseif section == "groove" or section == "solo" then
    want_break = true
    say("break", 0.8)
  end
end

local function k2_hold()
  if section ~= "idle" and section ~= "finalfill" and section ~= "end" then
    want_end = true
    say("the end", 1)
  end
end

local function solo_now()
  if section == "groove" then want_solo = true; say("drum solo", 0.8)
  elseif section == "idle" then start(); want_solo = true end
end

local function grid_key(x, y, z)
  if z == 1 and skip_splash() then return end
  local key = x .. "," .. y
  local L = grid_layout()
  -- the nth key of a group of n
  local function nth(k, n)
    local i = x - L[k][1] + 1
    if y == L[k][2] and i >= 1 and i <= (n or 1) then return i end
  end
  if y >= L.rec[2] and y <= L.mutes[2] then
    if z == 1 then
      if nth("rec") then if not recording_view() then start_recording() end
      elseif nth("play") then
        held[key] = util.time()
        clock.run(function()
          clock.sleep(K2_HOLD)
          if held[key] then held[key] = nil; k2_hold() end
        end)
      elseif nth("solo") then solo_now()
      elseif nth("energy", 4) then params:set("energy", nth("energy", 4) * 25)
      elseif nth("mutes", 6) then
        local grp = MUTES[nth("mutes", 6)]
        muted[grp] = not muted[grp]
        if grp == "bass" and muted.bass then engine.bass_cut() end
      elseif L.half and nth("half") then
        second_half = not second_half
      end
    else
      if nth("play") and held[key] then held[key] = nil; k2_press() end
    end
    grid_dirty = true
    return
  end
  if y > 8 then
    -- the pads, to play along (or to record)
    if z == 1 and L.pads and y >= L.pads then
      local zn = zone_of_x(x)
      zone_flash = { z = zn, t = util.time() }
      if recording_view() then zone_tap(zn, 0.9) else drum_now(({ "kick", "snare", "hat" })[zn], 0.9) end
      grid_dirty = true
    end
    return
  end
  if recording_view() then
    if z == 1 then
      local zn = zone_of_x(x)
      zone_flash = { z = zn, t = util.time() }
      zone_tap(zn, 0.9)
      grid_dirty = true
    end
    return
  end
  if y < 2 or y > 5 then return end
  local p0, n = pulses_shown()
  if grid_size() < 16 and x > n then return end
  if z == 1 then
    held[key] = p0 + x
    clock.run(function()
      clock.sleep(HOLD)
      if held[key] then
        held[key] = nil
        drum_now(({ [2] = "open", [3] = "hat", [4] = "snare", [5] = "kick" })[y], 0.85)
      end
    end)
  else
    if held[key] then
      local at = held[key]
      held[key] = nil
      edit_step(y, at)
    end
  end
end

-- ------------------------------------------------------------------------
-- keys, encoders, MIDI, keyboard

local k2_down = nil

function key(n, z)
  if z == 1 and n > 1 and skip_splash() then return end
  if n == 1 then
    k1 = (z == 1)
    return
  end
  if recording_view() then
    if z == 1 then zone_tap(n == 2 and 1 or 2, 0.9) end
    return
  end
  if k1 and z == 1 then
    if n == 3 then
      solo_now()
    elseif n == 2 then
      if mine[P] then
        mine[P] = nil
        arrange()
        save_state()
        say("forgotten", 1.2)
      end
    end
    return
  end
  if n == 2 then
    if z == 1 then
      k2_down = util.time()
      local t0 = k2_down
      clock.run(function()
        clock.sleep(K2_HOLD)
        if k2_down == t0 then
          k2_down = nil
          k2_hold()
        end
      end)
    else
      if k2_down then
        k2_down = nil
        k2_press()
      end
    end
  elseif n == 3 and z == 1 then
    start_recording()
  end
  dirty = true
end

local function step_groove(d)
  local st = params:get("style")
  local sid = (st > 1) and G.STYLES[st - 1].id or nil
  local list = { 0 }
  for i, gr in ipairs(G.LIST) do
    if not sid or gr.style == sid then list[#list + 1] = i end
  end
  local cur = params:get("groove")
  local at = 1
  for i, x in ipairs(list) do if x == cur then at = i end end
  at = util.clamp(at + d, 1, #list)
  params:set("groove", list[at])
end

function enc(n, d)
  if skip_splash() then return end
  if k1 then
    if n == 1 then params:delta("style", d)
    elseif n == 2 then step_groove(d)
    elseif n == 3 then params:delta("kit", d) end
  else
    if n == 1 then params:delta("tempo", d)
    elseif n == 2 then params:delta("correction", d)
    elseif n == 3 then params:delta("energy", d) end
  end
  dirty = true
end

local function midi_event(data)
  local m = midi.to_msg(data)
  if m.type == "note_on" and m.vel > 0 then
    local ch = params:get("midi_in_ch")
    if ch > 1 and m.ch ~= ch - 1 then return end
    -- the General MIDI drums: kicks, snares and claps, hats; else by register
    local nt = m.note
    local zn
    if nt == 35 or nt == 36 then zn = 1
    elseif nt >= 37 and nt <= 40 then zn = 2
    elseif nt == 42 or nt == 44 or nt == 46 then zn = 3
    else zn = (nt < 40) and 1 or ((nt < 48) and 2 or 3) end
    zone_tap(zn, util.clamp(m.vel / 110, 0.15, 1.2))
  end
end

local KEYZONE = { F = 1, D = 1, S = 1, G = 2, H = 2, J = 3, K = 3, L = 3 }

local function keyboard_code(code, value)
  if value == 1 and skip_splash() then return end
  if value ~= 1 then return end
  if KEYZONE[code] then
    zone_tap(KEYZONE[code], 0.9)
  elseif code == "SPACE" then
    if recording_view() then return end
    k2_press()
  elseif code == "R" then
    if not recording_view() then start_recording() end
  end
end

-- ------------------------------------------------------------------------
-- parameters

local function groove_name(i)
  if i == 0 then return "auto (yours)" end
  local gr = G.LIST[i]
  return gr and (gr.name .. " (" .. G.STYLE_BY[gr.style].name .. ")") or "?"
end

local STYLE_NAMES = { "any" }
for _, s in ipairs(G.STYLES) do STYLE_NAMES[#STYLE_NAMES + 1] = s.name end

local function mic_on()
  engine.mic((input() == "voice") and 1 or 0)
  live_n = 0   -- another input, another level: learn it again
end

local function add_params()
  params:add_separator("tchak", "tchak")
  params:add_option("style", "style", STYLE_NAMES, 1)
  params:set_action("style", function()
    groove = nil
    choose_groove()
    arrange()
    send_kit()
    send_bass_sound()
  end)
  params:add_number("groove", "groove", 0, #G.LIST, 0, function(p) return groove_name(p:get()) end)
  params:set_action("groove", function(v)
    local gr = G.LIST[v]
    if gr then
      local st = params:get("style")
      if st > 1 and G.STYLES[st - 1].id ~= gr.style then params:set("style", G.STYLE_BY[gr.style].index + 1, true) end
      P = gr.P
      groove = gr
    else
      choose_groove()
    end
    arrange()
    send_kit()
    send_bass_sound()
  end)
  params:add_number("tempo", "tempo", 50, 200, 100)
  params:add_control("correction", "correction", controlspec.new(0, 100, "lin", 1, 60, "%"))
  params:set_action("correction", function() arrange() end)
  params:add_control("energy", "energy", controlspec.new(0, 100, "lin", 1, 50, "%"))
  params:add_control("variation", "variation", controlspec.new(0, 100, "lin", 1, 50, "%"))
  params:add_control("warm", "warm-up", controlspec.new(0, 100, "lin", 1, 25, "%"))
  params:add_control("swing", "swing (50: the style's)", controlspec.new(0, 100, "lin", 1, 50, "%"))
  params:add_option("solos", "drum solos", { "only on K1+K3", "now and then" }, 1)
  params:add_option("solo_len", "solo length", { "by energy", "2 bars", "4 bars", "8 bars" }, 1)
  params:add_option("breaks", "breaks", { "only on K2", "every 8 bars", "every 16 bars" }, 1)

  params:add_separator("tchak_you", "you")
  params:add_option("input", "you play with", { "your voice (mic)", "taps (grid, keys, pads)", "the demo beatboxer" }, 1)
  params:set_action("input", function() mic_on() end)
  params:add_option("monitor", "you listen on", { "headphones", "speakers" }, 2)
  params:add_option("live", "drums as you beatbox", { "never", "with headphones", "always" }, 2)
  params:add_control("micgain", "mic gain", controlspec.new(0.25, 8, "exp", 0, 1, "x"))
  params:set_action("micgain", function(v) engine.micgain(v); live_n = 0 end)
  params:add_control("sens", "sensitivity", controlspec.new(0, 100, "lin", 1, 60, "%"))
  params:set_action("sens", function(v) engine.thresh(0.6 - 0.45 * v / 100) end)
  params:add_option("rec_bars", "bars recorded", { "1", "2", "4" }, 2)
  params:add_option("countin", "count-in", { "no", "yes" }, 2)
  params:add_option("click", "sticks", { "no", "yes" }, 2)
  params:add_option("division", "division", { "auto", "16ths", "triplets (12)" }, 1)
  params:add_number("latency", "your latency (ms)", -100, 300, 0)
  params:add_control("demo_level", "demo voice level", controlspec.new(0, 1.5, "lin", 0.01, 0.5))
  params:set_action("demo_level", function(v) engine.mouth_level(v) end)

  params:add_separator("tchak_band", "the band")
  params:add_option("kit", "kit", { "by style", "modelled", "808 samples" }, 1)
  params:set_action("kit", function() send_kit() end)
  params:add_option("bass", "bass", { "off", "on" }, 2)
  params:set_action("bass", function(v) if v == 1 then engine.bass_cut() end end)
  params:add_option("bass_sound", "bass sound", { "by style", "finger", "synth", "sub" }, 1)
  params:set_action("bass_sound", function() send_bass_sound() end)
  params:add_option("key", "key", B.KEYS, 6)
  params:add_number("tune_kick", "kick tuning (st)", -7, 7, 0)
  params:add_number("tune_snare", "snare tuning (st)", -7, 7, 0)
  params:add_number("tune_toms", "toms tuning (st)", -7, 7, 0)
  params:add_control("tight", "tightness", controlspec.new(0, 100, "lin", 1, 75, "%"))
  params:add_control("dynamics", "dynamics", controlspec.new(0, 100, "lin", 1, 50, "%"))
  params:add_control("width", "stereo width", controlspec.new(0, 150, "lin", 1, 100, "%"))
  params:set_action("width", function() place_all() end)

  params:add_separator("tchak_mix", "mix")
  for _, gr in ipairs(K.GROUPS) do
    params:add_control("mix_" .. gr.id, gr.name, controlspec.new(-30, 6, "lin", 0.5, 0, "dB"), function(p)
      local v = p:get()
      return (v <= -30) and "off" or string.format("%+.1f dB", v)
    end)
    params:set_action("mix_" .. gr.id, function() place_all() end)
  end

  params:add_separator("tchak_fx", "effects")
  params:add_control("space", "reverb", controlspec.new(0, 1, "lin", 0.01, 0.12))
  params:set_action("space", function(v) engine.space(v) end)
  params:add_control("reverb_size", "reverb size", controlspec.new(0, 100, "lin", 1, 40, "%"))
  params:set_action("reverb_size", function(v) engine.fx("room", 0.05 + 0.9 * v / 100) end)
  params:add_control("reverb_tone", "reverb brightness", controlspec.new(0, 100, "lin", 1, 55, "%"))
  params:set_action("reverb_tone", function(v) engine.fx("damp", 1 - v / 100) end)
  params:add_control("delay", "echo", controlspec.new(0, 100, "lin", 1, 0, "%"))
  params:set_action("delay", function() send_delays() end)
  params:add_option("delay_on", "echo on", { "the snare", "snare, toms, percussion", "everything" }, 1)
  params:set_action("delay_on", function() send_delays() end)
  params:add_option("delay_time", "echo time", { "1 pulse", "2 pulses", "3 pulses", "4 pulses", "6 pulses", "8 pulses" }, 3)
  params:set_action("delay_time", function() delay_sent = nil delay_time() end)
  params:add_control("delay_fb", "echo repeats", controlspec.new(0, 90, "lin", 1, 40, "%"))
  params:set_action("delay_fb", function(v) engine.fx("dfb", v / 100) end)
  params:add_control("delay_tone", "echo brightness", controlspec.new(0, 100, "lin", 1, 50, "%"))
  params:set_action("delay_tone", function(v) engine.fx("dtone", util.clamp(600 * 2 ^ (5 * v / 100), 300, 18000)) end)
  params:add_control("comp", "compression", controlspec.new(0, 100, "lin", 1, 30, "%"))
  params:set_action("comp", function(v) engine.fx("comp", v / 100) end)
  params:add_control("drive", "drive", controlspec.new(0, 100, "lin", 1, 0, "%"))
  params:set_action("drive", function(v) engine.fx("drive", v / 100) end)
  params:add_control("bass_eq", "bass", controlspec.new(-12, 12, "lin", 0.5, 0, "dB"))
  params:set_action("bass_eq", function(v) engine.fx("bass", v) end)
  params:add_control("treble", "treble", controlspec.new(-12, 12, "lin", 0.5, 0, "dB"))
  params:set_action("treble", function(v) engine.fx("treble", v) end)
  params:add_control("level", "level", controlspec.new(0, 1.5, "lin", 0.01, 1))
  params:set_action("level", function(v) engine.level(v) end)

  params:add_separator("tchak_midi", "midi")
  params:add_number("midi_in", "midi in", 1, 16, 1)
  params:set_action("midi_in", function(v)
    m_in = midi.connect(v)
    m_in.event = midi_event
  end)
  params:add_option("midi_in_ch", "in channel", { "all", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16" }, 1)
  params:add_option("midi_out", "midi out", { "off", "drums ch 10, bass" }, 1)
  params:set_action("midi_out", function(v) midi_mode = v end)
  params:add_number("midi_out_dev", "out device", 1, 16, 1)
  params:set_action("midi_out_dev", function(v) m_out = midi.connect(v) end)
  params:add_number("bass_ch", "bass channel", 1, 16, 2)
end

-- ------------------------------------------------------------------------

function init()
  splash_t0 = util.time()
  load_state()
  add_params()
  if util.file_exists(DATA .. "params.pset") then params:read(DATA .. "params.pset") end
  params:bang()
  place_all()
  send_delays()
  mic_on()
  g.key = grid_key
  if keyboard then keyboard.code = keyboard_code end
  osc.event = osc_in
  clock.run(conductor)
  clock.run(dispatcher)
  clock.run(function()
    while true do
      clock.sleep(1 / 30)
      local ok, err = pcall(function()
        redraw()
        grid_redraw()
      end)
      if not ok then print("tchak: " .. tostring(err)) end
    end
  end)
  msg, msg_until = "K3: beatbox  K2: play", util.time() + Splash.DUR + 3
end

function cleanup()
  save_state()
  util.make_dir(DATA)
  params:write(DATA .. "params.pset")
  osc.event = nil
end
