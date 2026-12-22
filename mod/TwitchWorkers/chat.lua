-- Twitch chat: starts the DLL, asks it for new lines and turns them into messages.
local chat = {}

local POLL_MS = 1000
local UNESCAPE = { s = " ", n = " ", r = " ", [":"] = ";", ["\\"] = "\\" }

local function parse_tags(text)
  local tags = {}
  for key, value in text:gmatch("([^;=]+)=([^;]*)") do
    tags[key] = value:gsub("\\(.)", UNESCAPE)
  end
  return tags
end

-- One IRC line -> an event, or nil if it is nothing the mod needs:
--   { type = "message", id, user_id, login, name, text, broadcaster, moderator, subscriber }
--   { type = "room", id }          we joined; the Twitch id of the channel
--   { type = "delete", id }        a moderator deleted one message
--   { type = "clear", user_id }    a user was timed out or banned; without user_id the whole chat was cleared
function chat.parse(line)
  local tags = {}
  if line:sub(1, 1) == "@" then
    local text, rest = line:match("^@(%S*) +(.*)$")
    if not text then return nil end
    tags, line = parse_tags(text), rest
  end
  local login, command, arguments = line:match("^:([^! ]+)%S* (%u+) ?(.*)$")
  if command == "PRIVMSG" then
    local text = arguments:match("^#%S+ :(.*)$")
    if not text then return nil end
    text = text:match("^\1ACTION (.-)\1?$") or text   -- "/me waves"
    local badges = "," .. (tags.badges or "")
    local broadcaster = badges:find(",broadcaster/", 1, true) ~= nil
    return {
      type = "message",
      id = tags.id,
      user_id = tags["user-id"] or login,
      login = login,
      name = tags["display-name"] ~= nil and tags["display-name"] ~= "" and tags["display-name"] or login,
      text = text,
      broadcaster = broadcaster,
      moderator = broadcaster or tags.mod == "1",
      subscriber = tags.subscriber == "1",
    }
  elseif command == "CLEARMSG" then
    return { type = "delete", id = tags["target-msg-id"] }
  elseif command == "ROOMSTATE" then
    return tags["room-id"] and { type = "room", id = tags["room-id"] } or nil
  elseif command == "CLEARCHAT" then
    return { type = "clear", user_id = tags["target-user-id"] }
  end
  return nil
end

-- handlers.state(new_state) and handlers.event(event, lib). Returns false and the reason if it can't start.
function chat.start(channel, handlers)
  channel = tostring(channel or ""):lower():gsub("^%s*#?", ""):gsub("%s+$", "")
  if channel == "" then return false, "no channel in config.json" end
  local lib, reason = DCT.dll("TwitchChat.dll")
  if not lib then return false, reason end
  local answer, failure = lib.call("start", channel)
  if answer ~= "ok" then return false, answer or failure end

  local state
  DCT.every(POLL_MS, function()
    local text = lib.call("poll", "")
    if not text then return end
    local first = true
    for line in text:gmatch("[^\n]+") do
      if first then
        first = false
        if line ~= state then
          state = line
          handlers.state(state)
        end
      else
        local event = chat.parse(line)
        if event then handlers.event(event, lib) end
      end
    end
  end)
  return true, channel
end

return chat
