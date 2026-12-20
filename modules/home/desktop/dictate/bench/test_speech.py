import unittest

from luau_script import DICTATE, require, run

SHIM = """
local store = {}
local watchers = {}
local streams = {}
local text
local arcs = {}
local figure
local voice
local noctalia = {
  getenv = function() return "/run" end,
  readFile = function(path) return if path == "/run/claude-speak.voice" then voice else nil end,
  pluginDir = function() return "" end,
  setUpdateInterval = function() end,
  runStream = function(command, callback) table.insert(streams, { command = command, feed = callback }) end,
  state = {
    get = function(key) return store[key] end,
    set = function(key, value)
      store[key] = value
      if watchers[key] then watchers[key](value) end
    end,
    watch = function(key, callback) watchers[key] = callback end,
  },
}
local layer = { render = function() end }
local ui = setmetatable({
  label = function(props) text = props.text end,
  image = function(props)
    local number = string.match(props.path, "arc%%-left%%-(%%d)")
    if number then arcs[tonumber(number)] = props.opacity end
    if props.visible then figure = string.match(props.path, "figure.*") end
  end,
}, { __index = function() return function() return {} end end })

%s
local function show()
%s
end

-- Noctalia ends the script and its streams with the layer.
local function hide()
  watchers = {}
  streams = {}
end

local function publish(state) noctalia.state.set("state", state) end
local function hear(level)
  for _, stream in streams do stream.feed(string.rep(level .. ";", 16)) end
end
local function look()
  update()
  local lit = 0
  for _, opacity in arcs do
    if opacity > 0.15 then lit += 1 end
  end
  print(text .. "|" .. lit .. "|" .. #streams)
end
local function see()
  update()
  print(figure .. "|" .. text .. "|" .. #streams)
end
"""

PREPARING = "Ich bereite die Antwort vor …"
SPEAKING = "Ich spreche …"
FEMALE = "figure.png"
MALE = "figure-male.png"


def card(steps):
    shim = SHIM % (require(), (DICTATE / "speech.luau").read_text())
    return [tuple(line.split("|")) for line in run(shim + 'publish("speech:5") show()\n' + steps).splitlines()]


class SpeechCard(unittest.TestCase):
    def test_silence_is_preparing_with_dark_arcs(self):
        self.assertEqual(card("hear(0) look()"), [(PREPARING, "0", "1")])

    def test_arcs_light_up_with_the_volume(self):
        looks = card("hear(20) look() hear(50) look() hear(100) look()")
        self.assertEqual(looks, [(SPEAKING, lit, "1") for lit in "123"])

    def test_pause_stays_speaking(self):
        looks = card("hear(100) for _ = 1, 200 do hear(0) end look()")
        self.assertEqual([look[0] for look in looks], [SPEAKING])

    def test_cut_off_last_line_is_drawn(self):
        looks = card('hear(100) streams[1].feed("50;3") look() streams[1].feed("") look()')
        self.assertEqual([look[0] for look in looks], [SPEAKING, SPEAKING])

    def test_several_bars_start_one_capture(self):
        self.assertEqual(card('publish("speech:5") look()'), [(PREPARING, "0", "1")])

    def test_reopened_card_goes_on_speaking(self):
        steps = 'hear(100) publish("10") hide() publish("speech:5") show() look() hear(100) look()'
        self.assertEqual(card(steps), [(SPEAKING, "0", "1"), (SPEAKING, "3", "1")])

    def test_next_answer_is_prepared_with_dark_arcs(self):
        steps = 'hear(100) look() publish("speech:6") look() streams[1].feed("100;") look()'
        self.assertEqual(card(steps), [(SPEAKING, "3", "1"), (PREPARING, "0", "2"), (PREPARING, "0", "2")])


class Voice(unittest.TestCase):
    def test_first_frame_shows_the_voice(self):
        for voice, figure in (("female Kore", FEMALE), ("male Charon", MALE)):
            steps = f'voice = "{voice}\\n" hide() show() print(figure .. "|" .. text)'
            self.assertEqual(card(steps), [(figure, PREPARING)])

    def test_without_a_voice_the_card_stays_female(self):
        for voice in ("nil", '""', '"male"', '"robot Kore\\n"'):
            looks = card(f"voice = {voice} see() hear(100) see()")
            self.assertEqual(looks, [(FEMALE, PREPARING, "1"), (FEMALE, SPEAKING, "1")])

    def test_voice_changes_within_one_speech(self):
        steps = 'voice = "female Kore\\n" hear(100) see() voice = "male Charon\\n" see() voice = "male Puck\\n" see()'
        looks = [(FEMALE, "Kore spricht …", "1"), (MALE, "Charon spricht …", "1"), (MALE, "Puck spricht …", "1")]
        self.assertEqual(card(steps), looks)

    def test_voice_stays_when_the_file_disappears(self):
        looks = card('voice = "male Charon\\n" hear(100) see() voice = nil see() voice = "" see()')
        self.assertEqual(looks, [(MALE, "Charon spricht …", "1")] * 3)

    def test_next_answer_starts_without_the_old_voice(self):
        steps = 'voice = "male Charon\\n" hear(100) see() voice = nil publish("speech:6") see() streams[2].feed("100;") see()'
        looks = [(MALE, "Charon spricht …", "1"), (FEMALE, PREPARING, "2"), (FEMALE, SPEAKING, "2")]
        self.assertEqual(card(steps), looks)


if __name__ == "__main__":
    unittest.main()
