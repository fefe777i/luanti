-- Workshop 47: it is always light, day and night. No sun, moon, stars or clouds.
-- Disable with ws47_always_day = false.

if not core.settings:get_bool("ws47_always_day", true) then
	return
end

local SKY = {
	type = "plain",
	base_color = "#9ccdf5",
	clouds = false,
}

local function apply(player)
	player:override_day_night_ratio(1)
	player:set_sky(SKY)
	player:set_sun({ visible = false, sunrise_visible = false })
	player:set_moon({ visible = false })
	player:set_stars({ visible = false })
	player:set_clouds({ density = 0 })
end

core.register_on_joinplayer(apply)
core.register_on_respawnplayer(function(player) core.after(0, apply, player) end)

-- Other mods (or world changes) may change the sky again: re-apply regularly.
local timer = 0
core.register_globalstep(function(dtime)
	timer = timer + dtime
	if timer < 5 then return end
	timer = 0
	for _, player in ipairs(core.get_connected_players()) do
		local sky = player:get_sky(true)
		if sky.type ~= "plain" or (sky.clouds ~= false) then
			apply(player)
		end
	end
end)
