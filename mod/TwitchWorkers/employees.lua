-- What the mod does with employees in the game.
local bubble = require("bubble")

local employees = {}

local stacks = {}   -- employee id -> { messages shown, oldest first; waiting = newest message without a place yet }

local function now() return DCT.game_state():GetServerWorldTimeSeconds() end

-- The game's own speech bubble. Its text and end time are replicated, so guests in co-op should see the text too.
local function update(employee, stack, seconds)
  local texts = {}
  for i, message in ipairs(stack) do texts[i] = message.text end
  employee.BubbleText = FText(table.concat(texts, "\n"))
  -- We clear the bubble ourselves; the half second keeps the game from being faster.
  employee.BubbleUntil = #stack > 0 and stack[#stack].at + seconds + 0.5 or 0
  employee:OnRep_Bubble()
end

local function remove(stack, message)
  for i, shown in ipairs(stack) do
    if shown == message then
      table.remove(stack, i)
      bubble.remove(message.row)
      return true
    end
  end
  return false
end

-- Shows a message { text, parts } (see emotes.lua) below the employee's other ones, for `bubble_seconds`.
-- With `bubble_messages` on display a new one replaces the oldest, but at most every `bubble_gap` seconds.
-- Of several messages that come in meanwhile only the newest is shown.
function employees.say(employee, message, config)
  local id = employee.EmployeeId
  local stack = stacks[id] or {}
  stacks[id] = stack
  if #stack >= math.max(1, config.bubble_messages) then
    local wait = stack[#stack].at + config.bubble_gap - now()
    if wait > 0 then
      if not stack.waiting then
        DCT.after(math.ceil(wait * 1000), function()
          local newest = stack.waiting
          stack.waiting = nil
          if newest and stacks[id] == stack and DCT.valid(employee) then employees.say(employee, newest, config) end
        end)
      end
      stack.waiting = message
      return
    end
    remove(stack, stack[1])
  end

  message.at = now()
  stack[#stack + 1] = message
  update(employee, stack, config.bubble_seconds)
  message.row = bubble.add(employee, message)
  DCT.after(config.bubble_seconds * 1000, function()
    if stacks[id] == stack and DCT.valid(employee) and remove(stack, message) then
      update(employee, stack, config.bubble_seconds)
    end
  end)
end

-- Another save: other employees, and the game's clock starts anew.
function employees.reset() stacks = {} end

return employees
