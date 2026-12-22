-- Feasibility probe: can a mod name employees and make them say something?
-- Everything it finds goes to UE4SS.log. Enabled by "probe" in config.json; remove once the questions are answered.
local emotes = require("emotes")
local employees = require("employees")

local probe = {}

local TEST_NAME = "TwitchTester"
local TEST_TEXT = "Hello FeelsDankMan number %d EZ"   -- with two of 7TV's global emotes

local presses = 0

local function attempt(what, fn)
  local ok, result = pcall(fn)
  if not ok then DCT.warn("%s failed: %s", what, tostring(result)) end
  return ok and result or nil
end

local function each_member(staff, list, fn)
  staff[list]:ForEach(function(index, element) fn(index, element:get()) end)
end

local function log_names(staff, list)
  each_member(staff, list, function(index, member) DCT.log("%s[%d] = %s", list, index, DCT.value(member.Name)) end)
end

-- Renames everybody who already works here. OnRep_Staff is what the game runs when the list changes on a guest's PC.
local function rename_employees(staff)
  each_member(staff, "Employees", function(index, member) member.Name = TEST_NAME .. index end)
  staff:OnRep_Staff()
end

local function log_tag(employee)
  local tag = employee.Tag
  if not DCT.valid(tag) then return DCT.warn("employee has no tag") end
  DCT.log("tag component: %s", tag:GetFullName())
  local widget = tag:GetUserWidgetObject()
  if not DCT.valid(widget) then return DCT.warn("tag has no widget") end
  local size = tag.DrawSize
  DCT.log("tag size %s x %s, pivot %s, at desired size: %s", size.X, size.Y, tag.Pivot.Y, 
    tostring(tag.bDrawAtDesiredSize))
  DCT.log("bubble text in %s", widget.BubbleText:GetParent():GetFullName())
  DCT.log("bubble in %s", widget.BubbleBox:GetParent():GetFullName())
  for _, key in ipairs({ "NameText", "BubbleText" }) do
    if DCT.valid(widget[key]) then DCT.log("tag shows %s = '%s'", key, widget[key]:GetText():ToString()) end
  end
end

local function run(config)
  local staff = DCT.game_state() and DCT.find("DCTStaffComponent")
  if not staff then return DCT.warn("load a save first") end
  DCT.log("--- probe start ---")
  presses = presses + 1
  attempt("candidates", function() log_names(staff, "Candidates") end)
  attempt("rename", function() rename_employees(staff) end)
  attempt("employees", function() log_names(staff, "Employees") end)
  local present = DCT.find_all("DCTEmployee")
  for _, employee in ipairs(present) do
    emotes.prepare("", TEST_TEXT:format(presses), function(message)
      attempt("bubble", function() employees.say(employee, message, config) end)
    end)
    DCT.after(1000, function()
      if DCT.valid(employee) then attempt("tag", function() log_tag(employee) end) end
    end)
  end
  DCT.toast(("Probe done, %d employees"):format(#present), "info")
  DCT.log("--- probe end ---")
end

function probe.start(config)
  -- Without a channel nobody loads emotes. No channel has the id 0, so this gets the global ones only.
  if config.channel == "" and config.emotes then
    local lib, reason = DCT.dll("TwitchChat.dll")
    if lib then emotes.start(lib, "0") else DCT.warn("no DLL: %s", tostring(reason)) end
  end
  -- Candidates that the game creates from now on should all get this first name.
  DCT.tweak({ target = "settings:DCTStaffSettings", set = { ["FirstNames[*]"] = TEST_NAME } })
  DCT.key("F10", { "CONTROL" }, function() run(config) end)
end

return probe
