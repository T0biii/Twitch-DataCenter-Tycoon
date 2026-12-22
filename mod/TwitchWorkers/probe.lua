-- Feasibility probe: can a mod name employees and show text above their heads?
-- Everything it finds goes to UE4SS.log. Enabled by "probe" in config.json; remove once the questions are answered.
local probe = {}

local TEST_NAME = "TwitchTester"
local TEST_TEXT = "Hello from chat!"
local STRUCTS = {
  "DCTStaffComponent", "DCTStaffMember", "DCTStaffCandidate", "DCTEmployee", "DCTEmployeeTagWidget",
}
local TEXT_TYPES = { StrProperty = true, NameProperty = true, TextProperty = true }

local labels = {}

local function attempt(what, fn)
  local ok, result = pcall(fn)
  if not ok then DCT.warn("%s failed: %s", what, tostring(result)) end
  return ok and result or nil
end

local function each_property(struct, fn)
  struct:ForEachProperty(function(property)
    fn(property:GetFName():ToString(), property:GetClass():GetFName():ToString(), property)
  end)
end

-- Property and function names of the classes the mod will need.
local function log_structs()
  for _, name in ipairs(STRUCTS) do
    local struct = DCT.object("/Script/AITycoon." .. name)
    if not struct then
      DCT.warn("%s not found", name)
    else
      attempt(name .. " properties", function()
        each_property(struct, function(key, kind) DCT.log("%s.%s : %s", name, key, kind) end)
      end)
      if not name:find("Member") and not name:find("Candidate") then
        attempt(name .. " functions", function()
          struct:ForEachFunction(function(fn) DCT.log("%s:%s()", name, fn:GetFName():ToString()) end)
        end)
      end
    end
  end
end

-- Every text stored in the staff lists, to see which field holds the name.
local function log_staff_texts()
  local class = DCT.object("/Script/AITycoon.DCTStaffComponent")
  local staff = DCT.find("DCTStaffComponent")
  if not class or not staff then return DCT.warn("no staff component in this world") end
  each_property(class, function(list_name, list_kind, list_property)
    if list_kind ~= "ArrayProperty" then return end
    attempt(list_name, function()
      local inner = list_property:GetInner()
      if inner:GetClass():GetFName():ToString() ~= "StructProperty" then return end
      local struct = inner:GetStruct()
      staff[list_name]:ForEach(function(index, element)
        local entry = element:get()
        each_property(struct, function(key, kind)
          if TEXT_TYPES[kind] then
            DCT.log("%s[%d].%s = %s", list_name, index, key, tostring(DCT.value(entry[key])))
          end
        end)
      end)
    end)
  end)
end

-- Way 1: write into the tag the game already has for employees, and see if the game keeps it.
local function write_game_tags()
  local class = DCT.object("/Script/AITycoon.DCTEmployeeTagWidget")
  if not class then return end
  local tags = DCT.find_all("DCTEmployeeTagWidget")
  DCT.log("employee tags in world: %d", #tags)
  for index, tag in ipairs(tags) do
    each_property(class, function(key, kind)
      if kind ~= "ObjectProperty" then return end
      attempt("tag " .. key, function()
        local block = tag[key]
        if not DCT.valid(block) or not block:IsA("/Script/UMG.TextBlock") then return end
        DCT.log("tag %d %s = %s", index, key, block:GetText():ToString())
        block:SetText(FText(TEST_TEXT))
        DCT.after(2000, function()
          if DCT.valid(block) then DCT.log("tag %d %s after 2 s = %s", index, key, block:GetText():ToString()) end
        end)
      end)
    end)
  end
end

-- Way 2: a text of our own that is attached to the employee.
local function add_label(employee)
  local class = DCT.object("/Script/Engine.TextRenderActor")
  if not class then return DCT.warn("TextRenderActor not found") end
  local at = employee:K2_GetActorLocation()
  local origin, extent = {}, {}
  employee:GetActorBounds(false, origin, extent, false)
  local height = origin.Z + extent.Z - at.Z + 25
  local above = { X = at.X, Y = at.Y, Z = at.Z + height }
  local label = DCT.world():SpawnActor(class, above, { Pitch = 0, Yaw = 0, Roll = 0 })
  if not DCT.valid(label) then return DCT.warn("could not create a label") end
  labels[#labels + 1] = label
  local text = label.TextRender
  text:SetMobility(2)
  text:K2_SetText(FText(TEST_NAME .. ": " .. TEST_TEXT))
  text:SetWorldSize(16)
  text:SetHorizontalAlignment(1)
  label:K2_AttachToActor(employee, FName("None"), 1, 1, 1, false)
  DCT.log("label added %.0f cm above the employee's origin", height)
end

local function clear_labels()
  for _, label in ipairs(labels) do
    if DCT.valid(label) then label:K2_DestroyActor() end
  end
  labels = {}
end

local function face_player()
  if #labels == 0 then return end
  local player = DCT.player()
  if not player or not DCT.valid(player.PlayerCameraManager) then return end
  local camera = player.PlayerCameraManager:GetCameraLocation()
  for _, label in ipairs(labels) do
    if DCT.valid(label) then
      local at = label:K2_GetActorLocation()
      local yaw = math.deg(math.atan(camera.Y - at.Y, camera.X - at.X))
      label:K2_SetActorRotation({ Pitch = 0, Yaw = yaw, Roll = 0 }, false)
    end
  end
end

local function run()
  if not DCT.game_state() then return DCT.warn("load a save first") end
  DCT.log("--- probe start ---")
  attempt("staff texts", log_staff_texts)
  attempt("game tags", write_game_tags)
  attempt("old labels", clear_labels)
  local employees = DCT.find_all("DCTEmployee")
  DCT.log("employees in world: %d", #employees)
  for _, employee in ipairs(employees) do
    attempt("label", function() add_label(employee) end)
  end
  DCT.toast(("Probe done, %d employees"):format(#employees), "info")
  DCT.log("--- probe end ---")
end

function probe.start()
  -- Candidates that the game creates from now on should all get this first name.
  DCT.tweak({ target = "settings:DCTStaffSettings", set = { ["FirstNames[*]"] = TEST_NAME } })
  DCT.on("map_loaded", function() labels = {} end)
  DCT.on("game_ready", function() attempt("structs", log_structs) end)
  DCT.key("F10", { "CONTROL" }, run)
  DCT.every(100, face_player)
end

return probe
