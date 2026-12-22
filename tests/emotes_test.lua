-- Run from the repository root: lua5.4 tests/emotes_test.lua
package.path = "mod/TwitchWorkers/?.lua;" .. package.path

local timers = {}
DCT = {   -- luacheck: ignore
  after = function(_, fn) timers[#timers + 1] = fn end,
  log = function() end,
}
local emotes = require("emotes")

local function tick()
  local due = timers
  timers = {}
  for _, fn in ipairs(due) do fn() end
end

local list
local images = {}
local lib = { call = function(name, text)
  if name == "emotes" then return "ok" end
  if name == "emote_list" then return list end
  return images[text]
end }

local function prepare(text)
  local result
  emotes.prepare("anna: ", text, function(message) result = message end)
  return function() return result end
end

-- "anna:|hello|[omE]": parts with a picture stand in brackets
local function describe(message)
  local out = {}
  for i, part in ipairs(message.parts) do out[i] = part.image and "[" .. part.image .. "]" or part.text end
  return table.concat(out, "|")
end
local function same(actual, expected) assert(actual == expected, ("expected %q, got %q"):format(expected, actual)) end

same(describe(prepare("omE before the list")()), "anna: |omE before the list")

emotes.start(lib, "42")
tick()
list = "A1 omE\nB2 D:\nC3 D:\n"
tick()
local message = prepare("hello  omE you D: ome")
assert(message() == nil, "waits for the pictures")
images = { A1 = "ome.png", C3 = "failed" }
tick()
same(describe(message()), "anna: |hello|[ome.png]|you|D:|ome")
same(message().text, "anna: hello  omE you D: ome")
same(describe(prepare("omE omE")()), "anna: |[ome.png]|[ome.png]")

list = "D4 slow\n"
emotes.start(lib, "43")
tick()
message = prepare("slow")
for _ = 1, 20 do tick() end
same(describe(message()), "anna: |slow")           -- not forever

assert(utf8.len(prepare(("ä"):rep(500))().text) == #"anna: " + 141, "long messages are cut")
prepare("\255" .. ("x"):rep(500))
print("emotes_test passed")
