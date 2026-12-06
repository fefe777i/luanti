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

ws47_modsync.status = { phase = "idle", total = 0, done = 0, current = "" }

-- async: fetch manifest (tries every address in params.urls), return the mods to download
local function fetch_manifest(params)
	local http = core.get_http_api()
	local manifest, base, why
	for _, url in ipairs(params.urls) do
		local res = http.fetch_sync({ url = url, timeout = 20 })
		if res.succeeded then
			local m = core.parse_json(res.data)
			if type(m) == "table" and type(m.mods) == "table" then
				manifest, base = m, url:match("^(.*/)[^/]*$") or ""
				break
			end
			why = "некоректний mods.json"
		else
			why = res.timeout and "тайм-аут" or ("код " .. tostring(res.code))
		end
	end
	if not manifest then return { error = true, why = why } end
	local todo = {}
	for _, mod in ipairs(manifest.mods) do
		local name, version = mod.name, tostring(mod.version or "")
		if type(name) == "string" and name:match("^[%w_]+$") and mod.url
				and (params.state[name] ~= version or not params.present[name]) then
			local url = mod.url
			if not url:match("^%a+://") then url = base .. url end
			todo[#todo + 1] = { name = name, version = version, url = url }
		end
	end
	return { todo = todo }
end

-- async: download and unpack one mod
local function fetch_one(item)
	local zip = core.get_temp_path(true)
	if zip == "" or not core.download_file(item.url, zip) then return { error = true } end
	local dir = core.get_temp_path()
	local ok = dir ~= "" and core.extract_zip(zip, dir)
	os.remove(zip)
	if not ok then return { error = true } end
	return { path = dir }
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

local function notify()
	if ws47_modsync.on_change then ws47_modsync.on_change() end
end

function ws47_modsync.run()
	local st = ws47_modsync.status
	st.phase, st.total, st.done, st.current = "check", 0, 0, ""
	if not core.settings:get_bool("ws47_mods_autoupdate") or not core.get_http_api then
		st.phase = "done"; return
	end
	core.create_dir(CACHE)
	ws47_modsync.deploy() -- mods downloaded earlier go into new worlds at once

	local urls, seen = {}, {}
	for _, u in ipairs({ core.settings:get("ws47_mods_url") or "",
			"https://raw.githubusercontent.com/fefe777i/luanti/workshop47/mods_dist/mods.json",
			"https://cdn.jsdelivr.net/gh/fefe777i/luanti@workshop47/mods_dist/mods.json" }) do
		if u ~= "" and not seen[u] then seen[u] = true; urls[#urls + 1] = u end
	end

	local state, present = read_state(), {}
	for _, name in ipairs(core.get_dir_list(CACHE, true)) do present[name] = true end
	st.have_cache = next(present) ~= nil

	local function finish()
		ws47_modsync.deploy()
		st.phase = "done"
		notify()
	end

	local todo, i = nil, 0
	local function next_mod()
		i = i + 1
		local item = todo[i]
		if not item then write_state(state); return finish() end
		st.current = item.name
		notify()
		core.handle_async(fetch_one, item, function(r)
			if r and r.path then
				local path = pkgmgr.install_dir("mod", r.path, item.name,
						CACHE .. DIR_DELIM .. item.name)
				core.delete_dir(r.path)
				if path then
					state[item.name] = item.version
					core.log("action", "[ws47_modsync] downloaded " .. item.name)
				else
					core.log("warning", "[ws47_modsync] failed to install " .. item.name)
					st.failed = true
				end
			else
				core.log("warning", "[ws47_modsync] failed to download " .. item.name)
				st.failed = true
			end
			st.done = st.done + 1
			next_mod()
		end)
	end

	core.handle_async(fetch_manifest, { urls = urls, state = state, present = present },
	function(result)
		if not result or result.error then
			core.log("warning", "[ws47_modsync] could not fetch manifest: " .. tostring(result and result.why))
			st.error = result and result.why or "?"
			st.phase = "error"; notify(); return
		end
		todo = result.todo
		if #todo == 0 then return finish() end
		st.phase, st.total = "download", #todo
		next_mod()
	end)
end
