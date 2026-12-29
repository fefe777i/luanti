-- Workshop 47: меню оновлюється саме, без нового APK.
-- mods_dist/menu.json: {"build": N, "url": "menu.zip"} (tools/build_menu_update.py).
-- Нова версія починає діяти з наступного запуску гри (див. builtin/init.lua).

ws47_menuupdate = {}

local function fetch(params)
	local http = core.get_http_api()
	for _, url in ipairs(params.urls) do
		local res = http.fetch_sync({ url = url, timeout = 20 })
		local m = res.succeeded and core.parse_json(res.data)
		if type(m) == "table" and tonumber(m.build) and type(m.url) == "string" then
			if tonumber(m.build) <= params.have then return false end
			local zip, dir = core.get_temp_path(true), core.get_temp_path()
			local from = m.url
			if not from:match("^%a+://") then from = url:match("^(.*/)") .. from end
			local ok = core.download_file(from, zip) and core.extract_zip(zip, dir)
			os.remove(zip)
			return ok and { dir = dir, build = tonumber(m.build) } or false
		end
	end
	return false
end

local function read_build(dir)
	local f = io.open(dir .. DIR_DELIM .. "ws47_menu_build.txt", "r")
	if not f then return 0 end
	local n = tonumber(f:read("*l") or "") or 0
	f:close()
	return n
end

function ws47_menuupdate.run()
	if not core.settings:get_bool("ws47_mods_autoupdate") or not core.get_http_api then
		return
	end
	local root = core.get_user_path() .. DIR_DELIM .. "ws47_menu"
	local target = root .. DIR_DELIM .. "mainmenu"
	local have = math.max(read_build(target),
			read_build(core.get_builtin_path() .. "mainmenu"))
	local urls = {
		"https://raw.githubusercontent.com/fefe777i/luanti/workshop47/mods_dist/menu.json",
		"https://cdn.jsdelivr.net/gh/fefe777i/luanti@workshop47/mods_dist/menu.json",
	}
	core.handle_async(fetch, { urls = urls, have = have }, function(r)
		if not r then return end
		local src = r.dir .. DIR_DELIM .. "mainmenu"
		-- приймаємо тільки повну версію
		if read_build(src) == r.build and core.path_exists(src .. DIR_DELIM .. "init.lua") then
			core.create_dir(root)
			core.delete_dir(target)
			if core.copy_dir(src, target, true) then
				core.log("action", "[ws47_menuupdate] меню оновлено, build " .. r.build)
			else
				core.delete_dir(target)
			end
		end
		core.delete_dir(r.dir)
	end)
end
