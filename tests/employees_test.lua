-- Run from the repository root: lua5.4 tests/employees_test.lua
package.path = "mod/TwitchWorkers/?.lua;" .. package.path

local clock, timers = 100, {}
FText = function(text) return text end   -- luacheck: ignore
DCT = {   -- luacheck: ignore
  after = function(ms, fn) timers[#timers + 1] = { at = clock + ms / 1000, fn = fn } end,
  valid = function() return true end,
  game_state = function() return { GetServerWorldTimeSeconds = function() return clock end } end,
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

local anna, ben = worker(1), worker(2)
employees.say(anna, "one", 8, 3)
shows(anna, "one")
advance_to(101)
employees.say(anna, "two", 8, 3)
employees.say(anna, "three", 8, 3)
employees.say(ben, "hi", 8, 3)
shows(anna, "one")
shows(ben, "hi")           -- the others don't wait
advance_to(103.1)
shows(anna, "three")       -- only the newest
advance_to(109)
shows(anna, "three")       -- the first text's timer does not clear it
advance_to(112)
shows(anna, "")
employees.say(anna, "four", 8, 3)
shows(anna, "four")
clock = 5                  -- another save: its clock starts anew
employees.say(anna, "five", 8, 3)
shows(anna, "five")
print("employees_test passed")
