-- What the mod does with employees in the game.
local employees = {}

-- The game's own speech bubble. Its text and end time are replicated, so guests in co-op should see it too.
function employees.say(employee, text, seconds)
  employee.BubbleText = FText(text)
  employee.BubbleUntil = DCT.game_state():GetServerWorldTimeSeconds() + seconds
  employee:OnRep_Bubble()
  -- The end time should be enough for the game. Clear the bubble as well, unless a newer text has replaced ours.
  DCT.after(seconds * 1000 + 500, function()
    if not DCT.valid(employee) or DCT.value(employee.BubbleText) ~= text then return end
    employee.BubbleText = FText("")
    employee.BubbleUntil = 0
    employee:OnRep_Bubble()
  end)
end

return employees
