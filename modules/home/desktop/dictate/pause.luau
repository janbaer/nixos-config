local noticed = 1.5
-- cava turns quiet 0.25 to 0.55 s after sox.
local lag = 0.4
local lingering = 2

local pause = {}

-- Which segment files belong to a recording and how long its pauses are, from
-- the command line of `rec`. Hold mode has no `seconds`.
function pause.parse(cmdline)
  local args = string.split(cmdline, "\0")
  local effect = table.find(args, "silence")
  for _, arg in args do
    local dir, pid = string.match(arg, "^(.*)/dictate%.(%d+)%.[^/]*$")
    if dir then
      return { dir = dir, pid = pid, seconds = effect and tonumber(string.match(args[effect + 5], "^[%d.]+")) }
    end
  end
  return nil
end

function pause.highest(names, pid)
  local highest
  for _, name in names do
    local owner, number = string.match(name, "^dictate%.(%d+)%.(%d+)%.")
    if owner == pid then
      highest = math.max(highest or 0, tonumber(number))
    end
  end
  return highest
end

-- `splitAt` is the last split, until there is speech after it. The start counts
-- as one that shows no message.
function pause.new(now)
  return { quietSince = now, splitAt = -math.huge }
end

function pause.hear(state, loud, now)
  if not loud then
    state.quietSince = state.quietSince or now
    return
  end
  -- Noise from before the split is not new speech, unless it outlasts the message.
  if state.quietSince or (state.splitAt and now - state.splitAt >= lingering) then
    state.splitAt = nil
  end
  state.quietSince = nil
end

-- A finished segment is deleted, so a split is a new highest number. The first
-- number seen is none, because the card can start in the middle of a recording.
function pause.count(state, highest, now)
  if state.highest and highest and highest > state.highest then
    state.splitAt = now
  end
  state.highest = highest or state.highest
end

-- "wave", "message", or "bar" with the seconds that are left.
function pause.view(state, seconds, now)
  if state.splitAt and now - state.splitAt < lingering then
    return "message"
  end
  if seconds and not state.splitAt and state.quietSince then
    local silent = now - state.quietSince + lag
    if silent >= noticed and silent < seconds + lingering then
      return "bar", math.max(0, seconds - silent)
    end
  end
  return "wave"
end

return pause
