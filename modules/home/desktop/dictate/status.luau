local dir = noctalia.getenv("XDG_RUNTIME_DIR")
if dir == nil or dir == "" then
  dir = "/tmp"
end

-- The red is fixed, because "error" is a pale pink in dark wallpaper themes.
local looks = {
  idle = { glyph = "microphone", color = "on_surface_variant", tooltip = "Dictation idle" },
  recording = { glyph = "microphone", color = "#f44336", tooltip = "Dictation recording", card = "overlay" },
  processing = { glyph = "loader-2", color = "primary", tooltip = "Dictation processing", card = "overlay" },
}
-- The bar shows only the dictation.
looks.speech = table.clone(looks.idle)
looks.speech.card = "speech"
local shown = nil

local function read(path)
  return noctalia.readFile(path) or ""
end

-- Field 22 of /proc/<pid>/stat, in clock ticks since boot. The name in
-- field 2 may contain spaces, so counting starts behind its parenthesis.
local function startTime(pid)
  local index = 2
  for field in string.gmatch(string.match(read("/proc/" .. pid .. "/stat"), ".*%)(.*)") or "", "%S+") do
    index += 1
    if index == 22 then
      return tonumber(field)
    end
  end
  return nil
end

local function recordingSeconds()
  local pid = string.match(read(dir .. "/dictate.pid"), "^%d+")
  if pid == nil or read("/proc/" .. pid .. "/comm") ~= "rec\n" then
    return nil
  end
  local started = startTime(pid)
  local uptime = tonumber(string.match(read("/proc/uptime"), "^%S+"))
  if started == nil then
    return nil
  end
  return math.max(0, math.floor(uptime - started / 100)), pid
end

local function isProcessing()
  for _, name in noctalia.listDir(dir) or {} do
    local pid = string.match(name, "^dictate%.(%d+)%.busy$")
    if pid then
      local started = startTime(pid)
      if started and started == tonumber(read(dir .. "/" .. name)) then
        return true
      end
    end
  end
  return false
end

-- speak.sh runs as bash, so comm does not identify it.
local function speechPid()
  local pid = string.match(read(dir .. "/claude-speak.pid"), "^%d+")
  if pid and string.find(read("/proc/" .. pid .. "/cmdline"), "speak.sh", 1, true) then
    return pid
  end
  return nil
end

function update()
  -- The pidfile first: dictate.sh writes the marker before it removes it.
  local seconds, pid = recordingSeconds()
  local speech = speechPid()
  local state = if seconds then "recording" elseif isProcessing() then "processing" elseif speech then "speech" else "idle"
  barWidget.setText(if seconds then seconds .. "s" else "")
  -- The pid, because a quick restart between two polls is a new recording. The
  -- prefix, because a bare pid makes the overlay open the microphone.
  local published = pid or (if state == "speech" then "speech:" .. speech else state)
  if published ~= shown then
    shown = published
    barWidget.setGlyph(looks[state].glyph)
    barWidget.setGlyphColor(looks[state].color)
    barWidget.setTooltip(looks[state].tooltip)
    noctalia.state.set("state", published)
    -- Hiding a card ends its level capture, so that comes before the next one.
    local card = looks[state].card
    for _, id in { "overlay", "speech" } do
      if id ~= card then
        noctalia.layer.hide(id)
      end
    end
    if card then
      noctalia.layer.show(card)
    end
  end
end

update()
noctalia.setUpdateInterval(500)
