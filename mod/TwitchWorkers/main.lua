local config = DCT.config({ probe = true })

if config.probe then require("probe").start() end

DCT.log("Twitch Workers loaded")
