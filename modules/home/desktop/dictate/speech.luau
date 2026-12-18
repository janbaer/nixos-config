local shared = require("./levels.luau")

local darkArc = 0.15

local left = { 0x22, 0xd3, 0xee }
local right = { 0xa8, 0x55, 0xf7 }

local voiceFile = (noctalia.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/claude-speak.voice"
local figures = { female = "speech/figure.png", male = "speech/figure-male.png" }

local levels = shared.silence()
local strength = 0
-- The pid of the speech.
local current
local speaking = false
local gender = "female"
local name

-- Keeps the last voice when there is none, because the file disappears shortly
-- before the card.
local function readVoice()
  local first, second = string.match(noctalia.readFile(voiceFile) or "", "^(%a+) (%S+)")
  if figures[first] then
    gender, name = first, second
  end
end

-- A row cannot overlap its children, so the arcs move towards the figure.
local function arc(side, number, height)
  local shift = 26 * number - 13
  return ui.image({
    path = string.format("speech/arc-%s-%d.png", side, number),
    width = 46,
    height = height,
    translateX = if side == "left" then shift else -shift,
    translateY = -8,
    opacity = darkArc + (1 - darkArc) * math.clamp(strength * 3 - number + 1, 0, 1),
  })
end

-- Both are always there, because a new path stays blank until it is loaded.
local function portrait(shown, scale)
  return ui.image({ path = figures[shown], width = 136, height = 150, scale = scale, visible = shown == gender })
end

local function figure(scale)
  return ui.row({ height = 150, align = "center", justify = "center" }, {
    arc("left", 3, 112),
    arc("left", 2, 95),
    arc("left", 1, 82),
    portrait("female", scale),
    portrait("male", scale),
    arc("right", 1, 82),
    arc("right", 2, 95),
    arc("right", 3, 112),
  })
end

local function wave()
  return shared.wave(levels, 4, 42, function(position)
    return shared.shade(left, right, (position + 1) / 2, 1)
  end)
end

local function render(breath, float)
  layer.render(ui.column({
    flexGrow = 1,
    paddingV = 15,
    align = "center",
    radius = 28,
    fill = "surface/0.72",
    border = "on_surface/0.25",
    borderWidth = 1,
  }, {
    ui.image({ path = "speech/halo.png", width = 90, height = 30, translateY = float }),
    figure(breath),
    ui.row({ height = 42, align = "center" }, {
      ui.label({
        text = if not speaking
          then "Ich bereite die Antwort vor …"
          elseif name then name .. " spricht …"
          else "Ich spreche …",
        fontSize = 18,
        color = "on_surface",
      }),
    }),
    wave(),
  }))
end

local function listen(pid)
  noctalia.runStream(noctalia.pluginDir() .. "/output-levels " .. pid, function(line)
    if current ~= pid then
      return
    end
    local heard, loudest = shared.parse(line)
    if not speaking then
      if loudest == 0 then
        return
      end
      speaking = true
      noctalia.state.set("spoken", pid)
    end
    levels = heard
    strength = shared.follow(strength, loudest)
  end)
end

-- Called once per bar, because every widget publishes the state.
local function onState(state)
  local pid = string.match(state, "^speech:(%d+)$")
  if pid == nil or pid == current then
    return
  end
  current = pid
  -- Hiding the layer ends this script, so a speech that returns after a
  -- dictation finds out here that it was already heard.
  speaking = noctalia.state.get("spoken") == pid
  strength = 0
  gender, name = "female", nil
  listen(pid)
end

function update()
  local time = os.clock()
  readVoice()
  if speaking then
    render(1, 3 * math.sin(time * 2))
    return
  end
  levels = shared.decoration(time)
  render(1 + 0.02 * math.sin(time * 2), 0)
end

onState(noctalia.state.get("state"))
noctalia.state.watch("state", onState)
update()
noctalia.setUpdateInterval(33)
