-- Draws the messages of an employee into the game's own speech bubble: one row each, with pictures for emotes.
-- The game's bubble only knows one text, so its text widget is hidden and our rows stand next to it.
local bubble = {}

local ROWS = "TwitchWorkers_rows"
local VISIBLE, HIDDEN = 3, 1              -- SelfHitTestInvisible, Collapsed
local CENTER = 2
local WIDTH, EMOTE_HEIGHT = 320, 28
local SESSION = string.format("%x", os.time())   -- widgets can outlive a restart of the Lua mods

local count = 0
local broken = false

-- The engine returns the existing object for a name that is taken, so every name is used once.
local function new(class, outer, name)
  count = count + 1
  local full = ("%s_%s_%d"):format(name or "TwitchWorkers", SESSION, count)
  local widget = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer, FName(full))
  if not DCT.valid(widget) then error("could not create " .. class, 0) end
  return widget
end

local function tag_of(employee)
  local tag = employee.Tag:GetUserWidgetObject()
  if not DCT.valid(tag) then error("the employee has no name tag", 0) end
  return tag
end

local function find_rows(label)
  local parent = label:GetParent()
  if not DCT.valid(parent) then error("the bubble has no text", 0) end
  for i = 0, parent:GetChildrenCount() - 1 do
    local child = parent:GetChildAt(i)
    if DCT.valid(child) and child:GetFName():ToString():sub(1, #ROWS) == ROWS then return child, parent end
  end
  return nil, parent
end

local function rows_of(employee, tag)
  local label = tag.BubbleText
  local rows, parent = find_rows(label)
  if rows then return rows end
  rows = new("VerticalBox", tag.WidgetTree, ROWS)
  if not DCT.valid(parent:AddChild(rows)) then
    -- The parent takes one child only: put a box in between that holds the text and our rows.
    local both = new("VerticalBox", tag.WidgetTree)
    label:RemoveFromParent()
    parent:AddChild(both)
    both:AddChild(label)
    both:AddChild(rows)
  end
  if not employee.Tag.bDrawAtDesiredSize then employee.Tag:SetDrawAtDesiredSize(true) end   -- room for more rows
  return rows
end

local function text_widget(tag, value)
  local label, text = tag.BubbleText, new("TextBlock", tag.WidgetTree)
  text.Font.FontObject = label.Font.FontObject
  text.Font.TypefaceFontName = label.Font.TypefaceFontName
  text.Font.Size = label.Font.Size
  local c = label.ColorAndOpacity.SpecifiedColor
  text:SetColorAndOpacity({ SpecifiedColor = { R = c.R, G = c.G, B = c.B, A = c.A }, ColorUseRule = 0 })
  text:SetText(FText(value))
  return text
end

local function image_widget(tag, texture)
  local image = new("Image", tag.WidgetTree)
  image:SetBrushFromTexture(texture, false)
  local ratio = texture:Blueprint_GetSizeX() / texture:Blueprint_GetSizeY()
  image:SetDesiredSizeOverride({ X = EMOTE_HEIGHT * ratio, Y = EMOTE_HEIGHT })
  return image
end

local function fill(tag, message)
  local has_image = false
  for _, part in ipairs(message.parts) do has_image = has_image or part.image ~= nil end
  if not has_image then
    local text = text_widget(tag, message.text)
    text.WrapTextAt = WIDTH
    return text
  end

  local library = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
  local row, textures = new("WrapBox", tag.WidgetTree), {}
  row.WrapSize = WIDTH
  row.bExplicitWrapSize = true
  row:SetInnerSlotPadding({ X = 4, Y = 2 })
  local function add(widget) row:AddChildToWrapBox(widget):SetVerticalAlignment(CENTER) end
  for _, part in ipairs(message.parts) do
    local texture
    if part.image then
      texture = textures[part.image] or library:ImportFileAsTexture2D(DCT.game_state(), part.image)
      if DCT.valid(texture) then textures[part.image] = texture else texture = nil end
    end
    if texture then
      add(image_widget(tag, texture))
    else
      for word in part.text:gmatch("%S+") do add(text_widget(tag, word)) end   -- the box wraps between widgets
    end
  end
  return row
end

-- If a game update changes the tag, the plain text of the game's bubble has to do.
local function try(employee, fn)
  if broken then return nil end
  local ok, result = pcall(fn)
  if ok then return result end
  broken = true
  DCT.log("speech bubbles show plain text only: %s", tostring(result))
  pcall(function()
    local label = tag_of(employee).BubbleText
    label:SetVisibility(VISIBLE)
    local rows = find_rows(label)
    if rows then rows:SetVisibility(HIDDEN) end
  end)
  return nil
end

-- Adds a row below the others and returns it, or nil if only the game's own text is available.
function bubble.add(employee, message)
  return try(employee, function()
    local tag = tag_of(employee)
    local rows = rows_of(employee, tag)
    local row = fill(tag, message)
    rows:AddChild(row)
    tag.BubbleText:SetVisibility(HIDDEN)
    return row
  end)
end

function bubble.remove(row)
  if row and DCT.valid(row) then row:RemoveFromParent() end
end

return bubble
