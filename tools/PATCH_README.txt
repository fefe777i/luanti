Workshop 47 - що змінено
1) Моди качаються самі (ws47_modsync.lua): у прихований кеш ws47_mods_cache і копіюються в worldmods/<мод> кожного світу (у вкладці Контент не видно, завжди ввімкнені).
   і докачує лише змінені моди (без перевстановлення гри). Нові моди вмикаються в існуючих світах (ws47_mods_autoenable).
   Налаштування: ws47_mods_autoupdate, ws47_mods_autoenable, ws47_mods_url.
   Публікація: python3 tools/build_mods_manifest.py <папка з модами> mods_dist  -> закомітити mods_dist/ у гілку workshop47.
   URL за замовчуванням: https://raw.githubusercontent.com/fefe777i/luanti-workshop47/workshop47/mods_dist/mods.json (зміни, якщо репо називається інакше).
2) Помилки не пишуться в чат: chat_log_level=none, ігнорується навіть зі старого minetest.conf (src/client/game.cpp). Повернути: ws47_errors_in_chat=true.
3) Завжди світло: builtin/game/ws47_light.lua - денне освітлення, плоске небо, без сонця/місяця/зірок/хмар. Вимкнути: ws47_always_day=false.
4) Текстури: tools/draw_missing.py домалював відсутні в human_fortress (див. m00ds_fixed.zip).
Після застосування патча потрібна перезбірка APK (змінено C++ та Lua).
5) Екран «Завантаження асетів» (dlg_ws47_loading.lua): гру не пускає, поки моди не докачались; формик (з .bbmodel, tools/render_formik.py) біжить по смузі; тап по формику = мінігра «змійка» з ейдосами.
