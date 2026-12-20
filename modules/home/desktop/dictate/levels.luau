local bars = 16
local idleBar = 4

local shared = { maxLevel = 100 }

function shared.silence()
  return table.create(bars, 0)
end

-- The levels of a cava line and the loudest of them, from 0 to 1. The last
-- line can be cut off, because cava is killed.
function shared.parse(line)
  local levels = shared.silence()
  local index = 0
  local loudest = 0
  for value in string.gmatch(line, "%d+") do
    index += 1
    levels[index] = tonumber(value) / shared.maxLevel
    loudest = math.max(loudest, levels[index])
  end
  return levels, loudest
end

-- Rises at once and fades slowly, so the card does not flicker between words.
function shared.follow(strength, loudest)
  return math.max(loudest, strength * 0.9)
end

function shared.decoration(time)
  local levels = {}
  for index = 1, bars do
    levels[index] = 0.12 + 0.1 * math.sin(time * 5 - index * 0.5)
  end
  return levels
end

function shared.shade(from, to, position, alpha)
  local rgb = {}
  for i = 1, 3 do
    rgb[i] = math.floor(from[i] + (to[i] - from[i]) * position + 0.5)
  end
  return string.format("#%02x%02x%02x%02x", rgb[1], rgb[2], rgb[3], math.floor(math.clamp(alpha, 0, 1) * 255))
end

-- `fill` gets the position of a bar, from -1 on the left to 1 on the right.
function shared.wave(levels, width, tallest, fill)
  local children = {}
  for offset = 1 - bars, bars - 1 do
    table.insert(children, ui.box({
      width = width,
      height = idleBar + (tallest - idleBar) * levels[math.abs(offset) + 1],
      radius = width / 2,
      fill = fill(offset / (bars - 1)),
    }))
  end
  return ui.row({ height = tallest, gap = 4, align = "center", justify = "center" }, children)
end

return shared
