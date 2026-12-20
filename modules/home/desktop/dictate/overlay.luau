local shared = require("./levels.luau")
local pause = require("./pause.luau")
local settings = require("./settings.luau")

-- From the centre outwards.
local near = { 0x67, 0xe8, 0xf9 }
local far = { 0xa7, 0x8b, 0xfa }

local levels = shared.silence()
local strength = 0
-- The pid of the recording, "processing" or "idle".
local current
-- What pause.parse found out about the recording.
local dictation
local silence
local nextCheck = 0

local function shade(position, alpha)
  return shared.shade(near, far, position, alpha)
end

local function ring(size, position, strength, child)
  return ui.column({
    width = size,
    height = size,
    radius = size / 2,
    border = shade(position, 0.12 + strength),
    borderWidth = 2,
    scale = 1 + 0.07 * strength,
    align = "center",
    justify = "center",
  }, { child })
end

local function rings(glyph)
  local icon = ui.glyph({ name = glyph, size = 34, color = "on_surface" })
  return ring(104, 1, strength * 0.5, ring(84, 0.5, strength * 0.75, ring(64, 0, strength, icon)))
end

local function wave()
  return shared.wave(levels, 5, 44, function(position)
    local distance = math.abs(position)
    return shade(distance, 1 - 0.6 * distance)
  end)
end

-- As high as the waveform, so the card does not jump.
local function slot(child)
  return ui.row({ height = 44, align = "center", justify = "center" }, { child })
end

local function bar(progress)
  return slot(ui.progress({
    width = 300,
    height = 8,
    radius = 4,
    progress = progress,
    fill = shade(0, 1),
    track = "on_surface/0.15",
  }))
end

local function content()
  if tonumber(current) == nil then
    return "Ich bereite den Text auf …", wave()
  end
  local seconds = dictation and dictation.seconds
  local view, left = pause.view(silence, seconds, os.clock())
  if view == "bar" then
    return string.format("Pause, noch %d s …", math.ceil(left)), bar(left / seconds)
  elseif view == "message" then
    return "Ich bereite den Text auf …", slot(ui.label({
      text = "Du kannst weitersprechen.",
      fontSize = 16,
      color = "on_surface",
    }))
  end
  return "Ich höre dir zu …", wave()
end

local function render()
  local recording = tonumber(current) ~= nil
  local text, below = content()
  layer.render(ui.column({
    flexGrow = 1,
    gap = 10,
    padding = 16,
    align = "center",
    justify = "center",
    radius = 28,
    fill = "surface/0.72",
    border = "on_surface/0.25",
    borderWidth = 1,
  }, {
    rings(if recording then "microphone" else "sparkles"),
    ui.label({
      text = text,
      fontSize = 18,
      color = "on_surface",
    }),
    below,
  }))
end

local function checkSplit(now)
  nextCheck = now + 0.2
  -- Again until it is there, because `rec` may not have been started yet.
  dictation = dictation or pause.parse(noctalia.readFile("/proc/" .. current .. "/cmdline") or "")
  if dictation and dictation.seconds then
    pause.count(silence, pause.highest(noctalia.listDir(dictation.dir) or {}, dictation.pid), now)
  end
end

local function listen(pid)
  noctalia.runStream(noctalia.pluginDir() .. "/mic-levels " .. pid, function(line)
    if current ~= pid then
      return
    end
    local loudest
    levels, loudest = shared.parse(line)
    strength = shared.follow(strength, loudest)
    local now = os.clock()
    local loud = loudest > settings.quietLevel / shared.maxLevel
    -- Speech right after a split must not count as noise from before it.
    if loud and silence.quietSince then
      checkSplit(now)
    end
    pause.hear(silence, loud, now)
  end)
end

-- Called once per bar, because every widget publishes the state.
local function onState(state)
  if state == current then
    return
  end
  current = state
  if tonumber(state) then
    levels = shared.silence()
    strength = 0
    dictation = nil
    silence = pause.new(os.clock())
    checkSplit(os.clock())
    listen(state)
  end
  render()
end

function update()
  local time = os.clock()
  if tonumber(current) then
    if time >= nextCheck then
      checkSplit(time)
    end
    render()
    return
  elseif current ~= "processing" then
    return
  end
  strength = 0.45 + 0.35 * math.sin(time * 4)
  levels = shared.decoration(time)
  render()
end

onState(noctalia.state.get("state"))
noctalia.state.watch("state", onState)
noctalia.setUpdateInterval(33)
