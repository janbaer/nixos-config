local shared = require("./levels.luau")

-- From the centre outwards.
local near = { 0x67, 0xe8, 0xf9 }
local far = { 0xa7, 0x8b, 0xfa }

local levels = shared.silence()
local strength = 0
-- The pid of the recording, "processing" or "idle".
local current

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

local function render()
  local recording = tonumber(current) ~= nil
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
      text = if recording then "Ich höre dir zu …" else "Ich bereite den Text auf …",
      fontSize = 18,
      color = "on_surface",
    }),
    wave(),
  }))
end

local function listen(pid)
  noctalia.runStream(noctalia.pluginDir() .. "/mic-levels " .. pid, function(line)
    if current ~= pid then
      return
    end
    local loudest
    levels, loudest = shared.parse(line)
    strength = shared.follow(strength, loudest)
    render()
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
    listen(state)
  end
  render()
end

function update()
  if current ~= "processing" then
    return
  end
  local time = os.clock()
  strength = 0.45 + 0.35 * math.sin(time * 4)
  levels = shared.decoration(time)
  render()
end

onState(noctalia.state.get("state"))
noctalia.state.watch("state", onState)
noctalia.setUpdateInterval(50)
