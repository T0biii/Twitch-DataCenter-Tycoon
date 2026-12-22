local chat = require("chat")
local emotes = require("emotes")
local employees = require("employees")

local config = DCT.config({
  channel = "",
  bubble_seconds = 8,
  bubble_messages = 3,
  bubble_gap = 3,
  emotes = true,
  probe = true,
})

if config.probe then require("probe").start(config) end

-- Until chatters get their own employee, the first one in the world says every message.
local function on_event(event, lib)
  if event.type == "room" and config.emotes then emotes.start(lib, event.id) end
  if event.type ~= "message" then return end
  DCT.log("chat: %s: %s", event.name, event.text)
  emotes.prepare(event.name .. ": ", event.text, function(message)
    local employee = DCT.game_state() and DCT.has_authority() and DCT.find("DCTEmployee")
    if employee then employees.say(employee, message, config) end
  end)
end

local function on_state(state)
  DCT.log("Twitch: %s", state)
  if DCT.game_state() then DCT.toast("Twitch: " .. state, state == "connected" and "success" or "info") end
end

DCT.on("map_loaded", employees.reset)

local ok, info = chat.start(config.channel, { state = on_state, event = on_event })
DCT.log(ok and "reading the chat of %s" or "Twitch is off: %s", tostring(info))
