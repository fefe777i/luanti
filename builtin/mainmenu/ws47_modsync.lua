-- Workshop 47: mods download and update themselves, no game reinstall needed.
--
-- On every start of the main menu the manifest (mods.json) is fetched from
-- `ws47_mods_url`. Every mod whose "version" differs from what is installed
-- (or whose folder is missing) is downloaded as a zip into a hidden cache and
-- copied into every world as worldmods/<name> (always loaded, hidden from the
-- Content tab).
--
-- mods.json:
--   { "mods": [ { "name": "human_fortress", "version": "<hash>",
--                 "url": "human_fortress.zip" }, ... ] }
-- "url" may be relative to the manifest. Build it with tools/build_mods_manifest.py.

ws47_modsync = {}

local STATE_FILE = core.get_user_path() .. DIR_DELIM .. "ws47_mods_state.json"

local function read_state()
	local f = io.open(STATE_FILE, "r")
	if not f then return {} end
	local data = core.parse_json(f:read("*a") or "")
	f:close()
	return type(data) == "table" and data or {}
end

local function write_state(state)
	local f = io.open(STATE_FILE, "w")
	if f then
		f:write(core.write_json(state))
		f:close()
	end
end

-- Runs in the async thread: fetch manifest, download + unpack changed mods.
local function fetch_updates(params)
	local http = core.get_http_api()
	local res = http.fetch_sync({ url = params.url, timeout = 15 })
	if not res.succeeded then
		return { error = "manifest" }
	end
	local manifest = core.parse_json(res.data)
	if type(manifest) ~= "table" or type(manifest.mods) ~= "table" then
		return { error = "manifest" }
	end

	local base = params.url:match("^(.*/)[^/]*$") or ""
	local out = {}
	for _, mod in ipairs(manifest.mods) do
		local name, version = mod.name, tostring(mod.version or "")
		if type(name) == "string" and name:match("^[%w_]+$") and mod.url then
			local have = params.state[name]
			if have ~= version or not params.present[name] then
				local url = mod.url
				if not url:match("^%a+://") then url = base .. url end
				local zip = core.get_temp_path(true)
				if zip ~= "" and core.download_file(url, zip) then
					local dir = core.get_temp_path()
					if dir ~= "" and core.extract_zip(zip, dir) then
						out[#out + 1] = { name = name, version = version, path = dir,
								is_new = (have == nil) }
					end
				end
				if zip ~= "" then os.remove(zip) end
			end
		end
	end
	return { updates = out }
end

-- Mods live in a hidden cache (not in the Content tab) and are copied into
-- every world as worldmods/<name>, which Luanti always loads.
local CACHE = core.get_user_path() .. DIR_DELIM .. "ws47_mods_cache"
local MARK = "ws47_version.txt"

local function read_file(path)
	local f = io.open(path, "r")
	if not f then return nil end
	local d = f:read("*a"); f:close()
	return d
end

-- names of the mods (also inside modpacks) in a folder
local function mod_names_in(path, out)
	for _, dir in ipairs(core.get_dir_list(path, true)) do
		local sub = path .. DIR_DELIM .. dir
		if read_file(sub .. DIR_DELIM .. "modpack.conf") ~= nil
				or read_file(sub .. DIR_DELIM .. "modpack.txt") ~= nil then
			mod_names_in(sub, out)
		else
			out[dir] = sub
		end
	end
	return out
end

function ws47_modsync.deploy()
	local state = read_state()
	local cached = core.get_dir_list(CACHE, true)
	if #cached == 0 then return end
	local all_cached = {}
	for _, name in ipairs(cached) do mod_names_in(CACHE .. DIR_DELIM .. name, all_cached) end
	for _, world in ipairs(core.get_worlds()) do
		local game_mods = {}
		pkgmgr.get_game_mods(pkgmgr.find_by_gameid(world.gameid), game_mods)
		local available = {}
		for _, m in ipairs(game_mods) do available[m.name] = true end
		for n in pairs(all_cached) do available[n] = true end
		local wm = world.path .. DIR_DELIM .. "worldmods"
		for _, name in ipairs(cached) do
			local src = CACHE .. DIR_DELIM .. name
			local ok = true
			local hard = pkgmgr.get_dependencies(src)
			for _, dep in ipairs(hard) do
				if not available[dep] then ok = false end
			end
			local dst = wm .. DIR_DELIM .. name
			if ok and read_file(dst .. DIR_DELIM .. MARK) ~= tostring(state[name]) then
				core.create_dir(wm)
				core.delete_dir(dst)
				if core.copy_dir(src, dst, false) then
					local f = io.open(dst .. DIR_DELIM .. MARK, "w")
					if f then f:write(tostring(state[name])); f:close() end
					core.log("action", "[ws47_modsync] " .. name .. " -> " .. world.path)
				end
			end
		end
	end
end

function ws47_modsync.run()
	if not core.settings:get_bool("ws47_mods_autoupdate") then return end
	core.create_dir(CACHE)
	ws47_modsync.deploy() -- mods downloaded earlier go into new worlds at once

	if not core.get_http_api then return end
	local url = core.settings:get("ws47_mods_url") or ""
	if url == "" then return end

	local state, present = read_state(), {}
	for _, name in ipairs(core.get_dir_list(CACHE, true)) do
		present[name] = true
	end

	core.handle_async(fetch_updates, { url = url, state = state, present = present },
	function(result)
		if not result or not result.updates then
			core.log("warning", "[ws47_modsync] could not fetch " .. url)
			return
		end
		local changed = false
		for _, u in ipairs(result.updates) do
			local target = CACHE .. DIR_DELIM .. u.name
			local path = pkgmgr.install_dir("mod", u.path, u.name, target)
			core.delete_dir(u.path)
			if path then
				state[u.name] = u.version
				changed = true
				core.log("action", "[ws47_modsync] downloaded " .. u.name)
			else
				core.log("warning", "[ws47_modsync] failed to install " .. u.name)
			end
		end
		if changed then
			write_state(state)
			ws47_modsync.deploy()
		end
	end)
end
