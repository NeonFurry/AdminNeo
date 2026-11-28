AdminNeo = AdminNeo or {}
AdminNeo.Version = "2.0.3"
AdminNeo.Commands = {}
AdminNeo.CommandAliases = {}
AdminNeo.Groups = {}
AdminNeo.PlayerGroups = {}
AdminNeo.ChatProcessed = {}

-- ======================================================================
--  Структура аддона
--
--  lua/autorun/adminneo.lua   этот загрузчик
--  lua/adminneo/sh_core.lua   конфиг и утилиты (клиент + сервер)
--
--  Клиент:
--    cl_core.lua        тема, уведомления, эффекты, список команд
--    cl_menu.lua        меню: вкладки, URS, админ-база, настройки
--    cl_chat.lua        подсказки !команд и теги в чате
--    cl_moderation.lua  плашки джейла/бана, каркасы зон
--
--  Сервер:
--    sv_core.lua     команды, база, группы, журналы, настройки
--    sv_players.lua  наказания, доступ, предпочтения, теги
--    sv_world.lua    админ-база, джейл, бан-зона, клинап
--    sv_content.lua  команды (teams), лоадауты, MOTD, бэкапы, DarkRP
--    sv_actions.lua  админ-команды (!kick, !ban, ...)
--    sv_ulx.lua      совместимость ULX/ULib
--    sv_menu.lua     сеть меню
--    sv_hooks.lua    общие хуки и загрузка данных при старте
-- ======================================================================

local shared = {
	"adminneo/sh_core.lua",
}

local client = {
	"adminneo/cl_core.lua",
	"adminneo/cl_menu.lua",
	"adminneo/cl_chat.lua",
	"adminneo/cl_moderation.lua",
}

local server = {
	"adminneo/sv_core.lua",
	"adminneo/sv_players.lua",
	"adminneo/sv_world.lua",
	"adminneo/sv_content.lua",
	"adminneo/sv_actions.lua",
	"adminneo/sv_ulx.lua",
	"adminneo/sv_menu.lua",
	"adminneo/sv_hooks.lua",
}

for _, path in ipairs(shared) do
	if SERVER then
		AddCSLuaFile(path)
	end
	include(path)
end

if SERVER then
	for _, path in ipairs(client) do
		AddCSLuaFile(path)
	end
	AddCSLuaFile("holohud2/add-ons/adminneo.lua")

	for _, path in ipairs(server) do
		include(path)
	end
else
	for _, path in ipairs(client) do
		include(path)
	end
end
