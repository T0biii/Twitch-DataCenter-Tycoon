-- Run from the repository root: lua5.4 tests/chat_test.lua
package.path = "mod/TwitchWorkers/?.lua;" .. package.path

local polls = {}
local every
DCT = {   -- luacheck: ignore
  dll = function() return { call = function(name) return name == "start" and "ok" or table.remove(polls, 1) end } end,
  every = function(_, fn) every = fn end,
}
local chat = require("chat")

local function same(actual, expected, what)
  assert(actual == expected, ("%s: expected %q, got %q"):format(what, tostring(expected), tostring(actual)))
end

local message = chat.parse("@badges=broadcaster/1,subscriber/0;display-name=Some\\sName;id=m1;mod=0;subscriber=1;"
  .. "user-id=42 :somename!somename@somename.tmi.twitch.tv PRIVMSG #channel :!job a=b; c :)")
same(message.type, "message", "type")
same(message.text, "!job a=b; c :)", "text")
same(message.name, "Some Name", "name")
same(message.login, "somename", "login")
same(message.user_id, "42", "user id")
same(message.id, "m1", "message id")
same(message.broadcaster, true, "broadcaster")
same(message.moderator, true, "the broadcaster counts as moderator")

message = chat.parse("@badges=;display-name=;mod=0 :anna!anna@anna.tmi.twitch.tv PRIVMSG #channel :\1ACTION waves\1")
same(message.text, "waves", "/me text")
same(message.name, "anna", "login when there is no display name")
same(message.moderator, false, "no moderator")

same(chat.parse("@target-msg-id=m1 :tmi.twitch.tv CLEARMSG #channel :text").id, "m1", "deleted message")
same(chat.parse("@target-user-id=42 :tmi.twitch.tv CLEARCHAT #channel :somename").user_id, "42", "timeout")
same(chat.parse(":tmi.twitch.tv CLEARCHAT #channel").user_id, nil, "whole chat")
same(chat.parse(":tmi.twitch.tv NOTICE * :hello"), nil, "notice")
same(chat.parse("@emote-only=0;room-id=99 :tmi.twitch.tv ROOMSTATE #channel").id, "99", "channel id")
same(chat.parse("@slow=0 :tmi.twitch.tv ROOMSTATE #channel"), nil, "changed chat mode")
same(chat.parse("@broken"), nil, "broken line")

same(chat.start("", {}), false, "no channel")
local states, texts = {}, {}
local ok, channel = chat.start(" #SomeName ", {
  state = function(state) states[#states + 1] = state end,
  event = function(event) texts[#texts + 1] = event.text end,
})
same(ok, true, "start")
same(channel, "somename", "channel name")
polls = { "connecting", "connected\n:a!a@a PRIVMSG #c :one\n:a!a@a PRIVMSG #c :two", "connected" }
for _ = 1, 4 do every() end
same(table.concat(states, ","), "connecting,connected", "states")
same(table.concat(texts, ","), "one,two", "messages")
print("chat_test passed")
