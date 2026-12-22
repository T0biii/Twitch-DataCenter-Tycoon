-- What the mod does with employees in the game.
local employees = {}

local bubbles = {}   -- employee id -> { at = when the last text appeared, waiting = newest text not shown yet }

local function now() return DCT.game_state():GetServerWorldTimeSeconds() end

-- The game's own speech bubble. Its text and end time are replicated, so guests in co-op should see it too.
local function show(employee, text, seconds)
  employee.BubbleText = FText(text)
  employee.BubbleUntil = now() + seconds
  employee:OnRep_Bubble()
end

-- One bubble per employee: a new text replaces the old one, but not before that was up for `gap` seconds.
-- Of several texts that come in meanwhile only the newest is shown.
function employees.say(employee, text, seconds, gap)
  local id = employee.EmployeeId
  local bubble = bubbles[id]
  if not bubble then
    bubble = {}
    bubbles[id] = bubble
  end
  local wait = bubble.at and bubble.at + gap - now() or 0
  if wait > 0 and wait <= gap then   -- a longer wait means the clock started anew with another save
    if not bubble.waiting then
      DCT.after(math.ceil(wait * 1000), function()
        local newest = bubble.waiting
        bubble.waiting = nil
        if newest and DCT.valid(employee) then
          bubble.at = nil
          employees.say(employee, newest, seconds, gap)
        end
      end)
    end
    bubble.waiting = text
    return
  end
  bubble.at = now()
  bubble.waiting = nil
  local shown = bubble.at
  show(employee, text, seconds)
  -- The end time should be enough for the game. Clear the bubble as well, unless a newer text has replaced ours.
  DCT.after(seconds * 1000 + 500, function()
    if bubble.at == shown and DCT.valid(employee) then show(employee, "", 0) end
  end)
end

function employees.reset() bubbles = {} end

return employees
