-- 7TV emotes: finds them in a message and gets their pictures through the DLL.
local emotes = {}

local MAX_CHARS = 140
local CHECK_MS, MAX_CHECKS = 250, 12     -- a message waits up to 3 seconds for its pictures

local lib                                -- nil: no emotes
local ids = {}                           -- emote name -> 7TV id
local paths = {}                         -- 7TV id -> path of the picture, or false if there is none

local function shorten(text)
  local length = utf8.len(text)
  if not length then return (text:sub(1, MAX_CHARS):gsub("[\128-\255]+", "")) end   -- broken UTF-8
  if length <= MAX_CHARS then return text end
  return text:sub(1, utf8.offset(text, MAX_CHARS + 1) - 1) .. "…"
end

-- Loads the emotes of the channel with this Twitch id. Until they are there, messages are plain text.
function emotes.start(dll, channel_id)
  lib = dll
  local answer, failure = lib.call("emotes", channel_id)
  if answer ~= "ok" then
    DCT.log("no 7TV emotes: %s", tostring(answer or failure))
    return
  end
  local checks = 0
  local function check()
    local list = lib.call("emote_list", "")
    if not list then
      checks = checks + 1
      if checks < 60 then DCT.after(1000, check) end
      return
    end
    local count = 0
    ids = {}
    for id, name in list:gmatch("(%w+) ([^\n]+)") do
      ids[name] = id
      count = count + 1
    end
    DCT.log("%d 7TV emotes", count)
  end
  DCT.after(1000, check)
end

-- "hello omE you" -> { { text = "hello" }, { text = "omE", id = "..." }, { text = "you" } }
function emotes.split(text)
  local parts, words = {}, {}
  local function flush()
    if #words > 0 then parts[#parts + 1] = { text = table.concat(words, " ") } end
    words = {}
  end
  for word in text:gmatch("%S+") do
    if ids[word] then
      flush()
      parts[#parts + 1] = { text = word, id = ids[word] }
    else
      words[#words + 1] = word
    end
  end
  flush()
  return parts
end

-- Calls done({ text, parts }) once the pictures are there. A part with a picture has its path in `image`.
-- An emote whose picture can't be loaded stays text.
function emotes.prepare(prefix, text, done)
  text = shorten(text)
  local message = { text = prefix .. text, parts = emotes.split(text) }
  if prefix ~= "" then table.insert(message.parts, 1, { text = prefix }) end

  local checks = 0
  local function check()
    local missing, asked = false, {}
    for _, part in ipairs(message.parts) do
      local id = part.id
      if id then
        if paths[id] == nil and not asked[id] then
          asked[id] = true
          local path, failure = lib.call("image", id)
          if path == "failed" or failure then paths[id] = false elseif path then paths[id] = path end
        end
        if paths[id] == nil then missing = true end
        part.image = paths[id] or nil
      end
    end
    checks = checks + 1
    if missing and checks <= MAX_CHECKS then DCT.after(CHECK_MS, check) else done(message) end
  end
  check()
end

return emotes
