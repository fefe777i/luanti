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

-- async: download and unpack one mod into a temp folder
local function fetch_one(item)
	local zip = core.get_temp_path(true)
	if zip == "" then return { error = "немає тимчасової папки" } end
	if not core.download_file(item.url, zip) then
		return { error = "не скачується" }
	end
	local dir = core.get_temp_path()
	if dir == "" or not core.extract_zip(zip, dir) then
		os.remove(zip)
		return { error = "не розпаковується" }
	end
	os.remove(zip)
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
		elseif read_file(sub .. DIR_DELIM .. "init.lua") ~= nil then
			out[dir] = sub
		end
	end
	return out
end

local function log(msg)
	local st = ws47_modsync.status
	st.log = st.log or {}
	st.log[#st.log + 1] = msg
	core.log("action", "[ws47_modsync] " .. msg)
end

local function flush_log()
	local f = io.open(core.get_user_path() .. DIR_DELIM .. "ws47_modsync.log", "w")
	if f then f:write(table.concat(ws47_modsync.status.log or {}, "\n"), "\n"); f:close() end
end

local function deploy_world(world, cached, all_cached, state)
	local game_mods = {}
	pkgmgr.get_game_mods(pkgmgr.find_by_gameid(world.gameid), game_mods)
	local available = {}
	for _, m in ipairs(game_mods) do available[m.name] = true end
	for n in pairs(all_cached) do available[n] = true end
	local wm = world.path .. DIR_DELIM .. "worldmods"
	local n_ok = 0
	for _, name in ipairs(cached) do
		local src = CACHE .. DIR_DELIM .. name
		local missing = {}
		for _, dep in ipairs((pkgmgr.get_dependencies(src))) do
			if not available[dep] then missing[#missing + 1] = dep end
		end
		local dst = wm .. DIR_DELIM .. name
		if #missing > 0 then
			log(("світ %s: %s пропущено, бракує: %s"):format(world.name, name, table.concat(missing, ", ")))
		elseif read_file(dst .. DIR_DELIM .. MARK) == tostring(state[name]) then
			n_ok = n_ok + 1
		else
			core.create_dir(wm)
			core.delete_dir(dst)
			if core.copy_dir(src, dst, true) then
				local f = io.open(dst .. DIR_DELIM .. MARK, "w")
				if f then f:write(tostring(state[name])); f:close() end
				n_ok = n_ok + 1
			else
				log(("світ %s: не вдалося скопіювати %s"):format(world.name, name))
			end
		end
	end
	return n_ok
end

function ws47_modsync.deploy()
	local state = read_state()
	local cached = core.get_dir_list(CACHE, true)
	local all_cached = {}
	for _, name in ipairs(cached) do
		all_cached[name] = true
		mod_names_in(CACHE .. DIR_DELIM .. name, all_cached) -- mods inside modpacks
	end
	local worlds = core.get_worlds()
	log(("у кеші модів: %d, світів: %d"):format(#cached, #worlds))
	for _, world in ipairs(worlds) do
		local ok, n = pcall(deploy_world, world, cached, all_cached, state)
		if ok then log(("світ %s: модів розгорнуто %d"):format(world.name, n))
		else log(("світ %s: помилка %s"):format(world.name, tostring(n))) end
	end
end

local function notify()
	if ws47_modsync.on_change then ws47_modsync.on_change() end
end

function ws47_modsync.run()
	local st = ws47_modsync.status
	st.phase, st.total, st.done, st.current, st.log, st.offline = "check", 0, 0, "", {}, false
	if not core.settings:get_bool("ws47_mods_autoupdate") or not core.get_http_api then
		st.phase = "done"; return
	end
	core.create_dir(CACHE)
	pcall(ws47_modsync.deploy) -- mods downloaded earlier go into new worlds at once

	local urls, seen = {}, {}
	for _, u in ipairs({ core.settings:get("ws47_mods_url") or "",
			"https://raw.githubusercontent.com/fefe777i/luanti/workshop47/mods_dist/mods.json",
			"https://cdn.jsdelivr.net/gh/fefe777i/luanti@workshop47/mods_dist/mods.json" }) do
		if u ~= "" and not seen[u] then seen[u] = true; urls[#urls + 1] = u end
	end

	local state, present = read_state(), {}
	for _, name in ipairs(core.get_dir_list(CACHE, true)) do present[name] = true end
	st.have_cache = next(present) ~= nil

	st.failures = {}
	local function finish()
		pcall(ws47_modsync.deploy)
		if #st.failures > 0 then
			st.error = "не вдалося: " .. table.concat(st.failures, "; ")
			st.phase = "error"
		else
			st.phase = "done"
		end
		flush_log()
		notify()
	end

	local todo, i, attempt = nil, 0, 0
	local function next_mod()
		i = i + 1
		local item = todo[i]
		if not item then write_state(state); return finish() end
		attempt = 0
		local function try()
			attempt = attempt + 1
			st.current = item.name
			notify()
			core.handle_async(fetch_one, item, function(r)
				local why = r and r.error
				if r and r.path then
					local src = r.path .. DIR_DELIM .. item.name
					if not core.path_exists(src) then
						src = r.path .. DIR_DELIM .. (core.get_dir_list(r.path, true)[1] or "")
					end
					local target = CACHE .. DIR_DELIM .. item.name
					core.delete_dir(target)
					if core.copy_dir(src, target, false) then
						state[item.name] = item.version
						-- save at once: a closed game must not download it again
						write_state(state)
						log("завантажено " .. item.name)
						why = nil
					else
						why = "не копіюється в кеш"
					end
					core.delete_dir(r.path)
				end
				if why and attempt < 3 then return try() end
				if why then
					log(("ПОМИЛКА %s: %s"):format(item.name, why))
					st.failures[#st.failures + 1] = item.name .. " (" .. why .. ")"
				end
				st.done = st.done + 1
				next_mod()
			end)
		end
		try()
	end

	core.handle_async(fetch_manifest, { urls = urls, state = state, present = present },
	function(result)
		if not result or result.error then
			log("список модів не отримано: " .. tostring(result and result.why))
			flush_log()
			st.error = result and result.why or "?"
			st.offline = true
			st.phase = "error"; notify(); return
		end
		todo = result.todo
		if #todo == 0 then return finish() end
		st.phase, st.total = "download", #todo
		i = 0
		next_mod()
	end)
end
