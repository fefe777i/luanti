-- Workshop 47: mods download and update themselves, no game reinstall needed.
--
-- On every start of the main menu the manifest (mods.json) is fetched from
-- `ws47_mods_url`. Every mod whose "version" differs from what is installed
-- (or whose folder is missing) is downloaded as a zip and put into the user
-- mods folder. New mods are also switched on in the existing worlds.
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

local function installed_mod_names(worldpath, gameid)
	local names = {}
	for _, m in ipairs(pkgmgr.preparemodlist({ worldpath = worldpath, gameid = gameid })) do
		if m.type == "mod" and not m.is_modpack then names[m.name] = true end
	end
	return names
end

-- Switch new mods on in every world, if all their hard dependencies exist.
local function enable_in_worlds(new_names)
	if #new_names == 0 or not core.settings:get_bool("ws47_mods_autoenable") then
		return
	end
	for _, world in ipairs(core.get_worlds()) do
		local conf = Settings(world.path .. DIR_DELIM .. "world.mt")
		local available = installed_mod_names(world.path, world.gameid)
		local changed = false
		for _, name in ipairs(new_names) do
			if conf:get("load_mod_" .. name) == nil then
				local ok = true
				local path = core.get_modpath() .. DIR_DELIM .. name
				local hard = pkgmgr.get_dependencies(path)
				for _, dep in ipairs(hard) do
					if not available[dep] then ok = false end
				end
				if ok then
					conf:set_bool("load_mod_" .. name, true)
					changed = true
				end
			end
		end
		if changed then conf:write() end
	end
end

function ws47_modsync.run(on_done)
	if not core.get_http_api or not core.settings:get_bool("ws47_mods_autoupdate") then
		return
	end
	local url = core.settings:get("ws47_mods_url") or ""
	if url == "" then return end

	local state, present = read_state(), {}
	for _, name in ipairs(core.get_dir_list(core.get_modpath(), true)) do
		present[name] = true
	end

	core.handle_async(fetch_updates, { url = url, state = state, present = present },
	function(result)
		if not result or not result.updates then return end
		local new_names, changed = {}, false
		for _, u in ipairs(result.updates) do
			local target = core.get_modpath() .. DIR_DELIM .. u.name
			local path = pkgmgr.install_dir("mod", u.path, u.name, target)
			core.delete_dir(u.path)
			if path then
				state[u.name] = u.version
				changed = true
				if u.is_new then new_names[#new_names + 1] = u.name end
				core.log("action", "[ws47_modsync] updated mod " .. u.name)
			else
				core.log("warning", "[ws47_modsync] failed to install " .. u.name)
			end
		end
		if changed then
			write_state(state)
			pkgmgr.reload_global_mods()
			enable_in_worlds(new_names)
			if on_done then on_done(#result.updates) end
		end
	end)
end
