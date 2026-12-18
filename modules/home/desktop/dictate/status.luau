local dir = noctalia.getenv("XDG_RUNTIME_DIR")
if dir == nil or dir == "" then
  dir = "/tmp"
end

-- The red is fixed, because "error" is a pale pink in dark wallpaper themes.
local looks = {
  idle = { glyph = "microphone", color = "on_surface_variant", tooltip = "Dictation idle" },
  recording = { glyph = "microphone", color = "#f44336", tooltip = "Dictation recording" },
  processing = { glyph = "loader-2", color = "primary", tooltip = "Dictation processing" },
}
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
  return math.max(0, math.floor(uptime - started / 100))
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

function update()
  -- The pidfile first: dictate.sh writes the marker before it removes it.
  local seconds = recordingSeconds()
  local state = if seconds then "recording" elseif isProcessing() then "processing" else "idle"
  barWidget.setText(if seconds then seconds .. "s" else "")
  if state ~= shown then
    shown = state
    barWidget.setGlyph(looks[state].glyph)
    barWidget.setGlyphColor(looks[state].color)
    barWidget.setTooltip(looks[state].tooltip)
  end
end

update()
noctalia.setUpdateInterval(500)
