local config = DCT.config({ probe = true, bubble_seconds = 8 })

if config.probe then require("probe").start(config.bubble_seconds) end

DCT.log("Twitch Workers loaded")
