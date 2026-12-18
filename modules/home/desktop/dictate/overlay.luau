local bars = 16
local maxLevel = 100
local idleBar = 4
local tallestBar = 44

-- From the centre outwards.
local near = { 0x67, 0xe8, 0xf9 }
local far = { 0xa7, 0x8b, 0xfa }

local levels = table.create(bars, 0)
local strength = 0
-- The pid of the recording, "processing" or "idle".
local current

local function shade(position, alpha)
  local rgb = {}
  for i = 1, 3 do
    rgb[i] = math.floor(near[i] + (far[i] - near[i]) * position + 0.5)
  end
  return string.format("#%02x%02x%02x%02x", rgb[1], rgb[2], rgb[3], math.floor(math.clamp(alpha, 0, 1) * 255))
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
  local children = {}
  for offset = 1 - bars, bars - 1 do
    local distance = math.abs(offset)
    local position = distance / (bars - 1)
    table.insert(children, ui.box({
      width = 5,
      height = idleBar + (tallestBar - idleBar) * levels[distance + 1] / maxLevel,
      radius = 2.5,
      fill = shade(position, 1 - 0.6 * position),
    }))
  end
  return ui.row({ height = tallestBar, gap = 4, align = "center", justify = "center" }, children)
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
    local index = 0
    local loudest = 0
    for value in string.gmatch(line, "%d+") do
      index += 1
      levels[index] = tonumber(value)
      loudest = math.max(loudest, levels[index])
    end
    -- Rises at once and fades slowly, so the rings do not flicker between words.
    strength = math.max(loudest / maxLevel, strength * 0.9)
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
    levels = table.create(bars, 0)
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
  for index = 1, bars do
    levels[index] = 12 + 10 * math.sin(time * 5 - index * 0.5)
  end
  render()
end

onState(noctalia.state.get("state"))
noctalia.state.watch("state", onState)
noctalia.setUpdateInterval(50)
