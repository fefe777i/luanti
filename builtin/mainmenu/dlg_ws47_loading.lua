-- Workshop 47: "Loading assets" screen. The game cannot be entered until the
-- mods are downloaded. Tap the running formik to play snake while waiting.

local W, H = 15.5, 7.1
local snake -- nil = not playing
local GW, GH, CELL = 14, 7, 0.62
local BX, BY = 4.4, 0.55

local function tex(n) return core.formspec_escape(defaulttexturedir .. n) end

local function snake_new()
	return { body = { {7, 3}, {6, 3}, {5, 3} }, dir = {1, 0}, want = {1, 0}, score = 0,
			food = nil, dead = false, speed = 0.45 }
end

local function snake_food(sn)
	for _ = 1, 200 do
		local x, y = math.random(0, GW - 1), math.random(0, GH - 1)
		local free = true
		for _, p in ipairs(sn.body) do if p[1] == x and p[2] == y then free = false end end
		if free then sn.food = { x, y }; return end
	end
end

local function snake_step(sn)
	if sn.dead then return end
	sn.dir = sn.want
	local h = sn.body[1]
	-- walls wrap around to the other side; only the tail kills
	local nx, ny = (h[1] + sn.dir[1]) % GW, (h[2] + sn.dir[2]) % GH
	local eat = sn.food and nx == sn.food[1] and ny == sn.food[2]
	local n = #sn.body - (eat and 0 or 1)
	for i = 1, n do
		if sn.body[i][1] == nx and sn.body[i][2] == ny then sn.dead = true; return end
	end
	table.insert(sn.body, 1, { nx, ny })
	if eat then
		sn.score = sn.score + 1
		sn.speed = math.max(0.22, sn.speed - 0.012)
		snake_food(sn)
	else
		table.remove(sn.body)
	end
end

local tick_pending = false
local function schedule_tick()
	if tick_pending or not snake then return end
	tick_pending = true
	local ms = math.floor(snake.speed * 1000000)
	core.handle_async(function(us)
		local t = core.get_us_time()
		while core.get_us_time() - t < us do end
		return true
	end, ms, function()
		tick_pending = false
		if snake then
			snake_step(snake)
			ui.update()
			schedule_tick()
		end
	end)
end

local function progress_bar(st)
	local bx, bw = 1.5, W - 3
	local frac = 0
	if st.phase == "done" then frac = 1
	elseif st.total > 0 then frac = st.done / st.total
	elseif st.phase == "check" then frac = 0.04 end
	local fill = bw * frac
	local fs = {
		("box[%f,6.1;%f,0.32;#00000099]"):format(bx, bw),
		("box[%f,6.1;%f,0.32;#c43cff]"):format(bx, fill),
		("box[%f,6.1;%f,0.06;#ff9dec]"):format(bx, fill),
	}
	return table.concat(fs), bx + fill
end

local function status_text(st)
	if st.phase == "check" then return "Перевірка оновлень…" end
	if st.phase == "download" then
		return ("Завантаження асетів: %s  (%d / %d)"):format(st.current, st.done, st.total)
	end
	if st.phase == "error" then
		return "" .. (st.offline and "Не вдалося отримати список модів: " or "Помилка: ") .. (st.error or "?")
	end
	return "Усе готово!"
end

local function get_formspec()
	local st = ws47_modsync.status
	local fs = { "formspec_version[6]size[", W, ",", H, ",false]", ws47_theme.STYLE_PREFIX,
		"style[snake_open;bgcolor=#00000000;bgcolor_hovered=#ffffff22;bgcolor_pressed=#ffffff33;border=false;bgimg=;bgimg_hovered=;bgimg_pressed=]" }
	local bar, tip = progress_bar(st)
	local ready = st.phase == "done"
	local err = st.phase == "error"

	fs[#fs + 1] = "style_type[label;font_size=*1.3;font=bold]"
	fs[#fs + 1] = ("label[0.5,0.45;%s]"):format(ready and "Готово" or st.phase == "check" and "Перевірка оновлень…"
			or "Завантаження асетів…")
	fs[#fs + 1] = "style_type[label;font_size=*1;font=normal]"
	fs[#fs + 1] = ("label[0.5,0.95;%s]"):format(core.formspec_escape(status_text(st)))

	if snake then
		-- board
		fs[#fs + 1] = ("box[%f,%f;%f,%f;#00000080]"):format(BX - 0.05, BY + 0.9 - 0.05,
				GW * CELL + 0.1, GH * CELL + 0.1)
		if snake.food then
			fs[#fs + 1] = ("image[%f,%f;%f,%f;%s]"):format(BX + snake.food[1] * CELL,
					BY + 0.9 + snake.food[2] * CELL, CELL, CELL, tex("ws47_eidos.png"))
		end
		for i = #snake.body, 1, -1 do
			local p = snake.body[i]
			local mod = (i == 1) and "" or "^[multiply:#8fb8ff"
			local flip = ""
			local d = snake.dir
			if i == 1 and d[1] < 0 then flip = "^[transformFX" end
			fs[#fs + 1] = ("image[%f,%f;%f,%f;%s]"):format(BX + p[1] * CELL - 0.1,
					BY + 0.9 + p[2] * CELL - 0.12, CELL + 0.2, CELL + 0.2,
					tex("ws47_formik_still.png") .. mod .. flip)
		end
		fs[#fs + 1] = ("label[0.5,1.6;Їж ейдоси!\nРахунок: %d]"):format(snake.score)
		fs[#fs + 1] = "button[1.4,2.3;1.3,1.2;up;▲]button[0.1,3.6;1.3,1.2;left;◀]button[2.7,3.6;1.3,1.2;right;▶]button[1.4,4.9;1.3,1.2;down;▼]"
		fs[#fs + 1] = "button[12.4,1.6;2.6,0.8;snake_close;Закрити гру]"
		if snake.dead then
			fs[#fs + 1] = ("box[%f,%f;%f,1.4;#000000cc]label[%f,%f;Формик застряг! Рахунок: %d]button[%f,%f;3,0.8;snake_again;Ще раз]")
				:format(BX + 1.5, BY + 0.9 + 2.2, 7, BX + 2.3, BY + 0.9 + 2.5, snake.score, BX + 3.5, BY + 0.9 + 3.1)
		end
		fs[#fs + 1] = bar
	else
		fs[#fs + 1] = bar
		-- the running formik sits on the end of the progress fill
		fs[#fs + 1] = ("animated_image[%f,4.3;2.2,2.2;ws47_run;%s;8;90]"):format(tip - 1.1, tex("ws47_formik_run.png"))
		fs[#fs + 1] = ("button[%f,4.3;2.2,2.2;snake_open;]"):format(tip - 1.1)
		fs[#fs + 1] = "label[0.5,6.65;Торкнись формика — зіграєш у змійку]"
	end

	if ready then
		fs[#fs + 1] = "button[11.6,6.55;3.4,0.7;play;Грати]"
	elseif err then
		fs[#fs + 1] = "button[8.4,6.55;3.2,0.7;retry;Повторити]button[11.7,6.55;3.4,0.7;skip;Грати так]"
	end
	return table.concat(fs)
end

local function close_dlg(dlg)
	snake = nil
	dlg:delete()
end

function create_ws47_loading_dlg()
	local dlg = dialog_create("ws47_loading", get_formspec,
		function(this, fields)
			local st = ws47_modsync.status
			if fields.play or fields.skip then close_dlg(this); return true end
			if fields.retry then
				ws47_modsync.run(); return true
			end
			if fields.snake_open or fields.snake_again then
				snake = snake_new(); snake_food(snake); schedule_tick(); return true
			end
			if fields.snake_close then snake = nil; return true end
			if snake and not snake.dead then
				local d = snake.dir
				if fields.up and d[2] == 0 then snake.want = {0, -1}
				elseif fields.down and d[2] == 0 then snake.want = {0, 1}
				elseif fields.left and d[1] == 0 then snake.want = {-1, 0}
				elseif fields.right and d[1] == 0 then snake.want = {1, 0} end
				return true
			end
			return true
		end,
		function(event) return event == "MenuQuit" end) -- cannot be closed with Esc/back
	ws47_modsync.on_change = function()
		local st = ws47_modsync.status
		if dlg.hidden ~= nil and ui.childlist["ws47_loading"] then
			-- "offline" closes too: mods from an earlier start exist
			if not snake and (st.phase == "done"
					or (st.phase == "error" and st.offline and st.have_cache)) then
				close_dlg(dlg)
			end
			-- called from an async callback: nothing else redraws the menu
			ui.update()
		end
	end
	return dlg
end
