-- Run from the repository root: lua5.4 tests/employees_test.lua
package.path = "mod/TwitchWorkers/?.lua;" .. package.path

local clock, timers = 100, {}
FText = function(text) return text end   -- luacheck: ignore
DCT = {   -- luacheck: ignore
  after = function(ms, fn) timers[#timers + 1] = { at = clock + ms / 1000, fn = fn } end,
  valid = function() return true end,
  game_state = function() return { GetServerWorldTimeSeconds = function() return clock end } end,
}
local rows = {}
package.loaded.bubble = {
  add = function(_, message) rows[message] = true; return message end,
  remove = function(row) rows[row] = nil end,
}
local employees = require("employees")

local function advance_to(time)
  while true do
    table.sort(timers, function(a, b) return a.at < b.at end)
    if not timers[1] or timers[1].at > time then break end
    local timer = table.remove(timers, 1)
    clock = timer.at
    timer.fn()
  end
  clock = time
end

local function worker(id) return { EmployeeId = id, BubbleText = "", OnRep_Bubble = function() end } end
local function shows(employee, text)
  assert(employee.BubbleText == text, ("at %.1f: expected %q, got %q"):format(clock, text, employee.BubbleText))
end

local config = { bubble_seconds = 8, bubble_messages = 3, bubble_gap = 3 }
local function say(employee, text) employees.say(employee, { text = text, parts = {} }, config) end

local anna, ben = worker(1), worker(2)
say(anna, "one")
advance_to(101)
say(anna, "two")
advance_to(102)
say(anna, "three")
shows(anna, "one\ntwo\nthree")
say(anna, "four")
say(anna, "five")
say(ben, "hi")
shows(anna, "one\ntwo\nthree")   -- full, and the last change was just now
shows(ben, "hi")                 -- the others don't wait
advance_to(105.1)
shows(anna, "two\nthree\nfive")   -- only the newest one that waited
advance_to(109.1)
shows(anna, "three\nfive")        -- each message has its own time
advance_to(110.1)
shows(anna, "five")
advance_to(114)
shows(anna, "")
assert(next(rows) == nil, "all rows are removed")

say(anna, "six")
employees.reset()
clock = 5                         -- another save: its clock starts anew
say(anna, "seven")
shows(anna, "seven")
config.bubble_messages = 1
say(ben, "a")
advance_to(9)
say(ben, "b")
shows(ben, "b")
print("employees_test passed")
