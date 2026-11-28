AdminNeo = AdminNeo or {}

local C = AdminNeo.Config

local function fail(ply, text)
	AdminNeo.Notify(ply, text, C.ErrorColor)
end

local function done(ply, text)
	AdminNeo.Notify(ply, text, C.SuccessColor)
end

local function needPlayer(ply)
	if IsValid(ply) then return true end
	AdminNeo.Notify(nil, "Команда доступна только из игры.")
	return false
end

local function splitMinutes(rest, defaultMinutes)
	rest = rest or ""

	local word, tail = string.match(rest, "^(%S+)%s*(.*)$")
	if word and tonumber(word) then
		return tonumber(word), tail
	end

	return defaultMinutes, rest
end

local function saveReturnPosition(ply)
	if not IsValid(ply) then return end
	ply.AdminNeo_ReturnPos = ply:GetPos()
end

local function teleportTo(ply, position)
	if not IsValid(ply) or not position then return end

	ply:SetPos(position)
	ply:SetVelocity(vector_origin)
end

AdminNeo.RegisterCommand({
	name = "kick",
	aliases = { "k" },
	permission = "kick",
	usage = "<игрок> [причина]",
	desc = "Кикнуть игрока с сервера",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end

		local allowed, why = AdminNeo.CanTarget(ply, target)
		if not allowed then return fail(ply, "нельзя трогать эту цель: " .. (why or "нет доступа")) end

		local reason = AdminNeo.CleanText(rest ~= "" and rest or "не указана", C.MaxReasonLength)

		AdminNeo.Log("кик", ply, target, reason)
		done(ply, "Кикнут " .. target:Nick() .. " — " .. reason)
		target:Kick("Кикнут администратором. Причина: " .. reason)
	end,
})

AdminNeo.RegisterCommand({
	name = "ban",
	permission = "ban",
	usage = "<игрок> [время] [причина]",
	desc = "Забанить игрока (0 минут = навсегда)",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if target ~= ply and not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		if target.AdminNeo_Banned or (AdminNeo.GetActiveBan and AdminNeo.GetActiveBan(target:SteamID64())) then
			return fail(ply, "игрок уже забанен")
		end

		if target.AdminNeo_Jailed and AdminNeo.UnjailPlayer then
			AdminNeo.UnjailPlayer(target)
		end

		local seconds, reasonText = AdminNeo.ParseDuration(rest, (C.DefaultBanMinutes or 60) * 60)
		local minutes = math.Clamp((tonumber(seconds) or 0) / 60, 0, C.MaxBanMinutes)
		reasonText = AdminNeo.CleanText(reasonText ~= "" and reasonText or "не указана", C.MaxReasonLength)

		local steamid = target:SteamID64()
		local nick = target:Nick()

		local record = AdminNeo.AddBan(ply, steamid, nick, minutes, reasonText)
		AdminNeo.Log("бан", ply, target, string.format("%s | %s", AdminNeo.FormatDuration(minutes * 60), reasonText))

		done(ply, string.format("Забанен %s: %s", nick, AdminNeo.FormatDuration(minutes * 60)))

		if not AdminNeo.SendToBanPoint(target, record) then
			target:Kick(string.format("Забанен (%s). Причина: %s", AdminNeo.FormatDuration(minutes * 60), reasonText))
		end
	end,
})

AdminNeo.RegisterCommand({
	name = "banid",
	permission = "ban",
	usage = "<steamid> [время] [причина]",
	desc = "Забанить по SteamID, даже если игрока нет онлайн",
	fn = function(ply, args)
		local first, rest = string.match(string.Trim(args or ""), "^(%S+)%s*(.*)$")
		if not first then return fail(ply, "укажите SteamID") end

		local steamid = AdminNeo.NormalizeSteamID(first)
		if not steamid then return fail(ply, "некорректный SteamID") end

		for _, target in ipairs(player.GetAll()) do
			if target:SteamID64() == steamid then
				if target.AdminNeo_Banned or (AdminNeo.GetActiveBan and AdminNeo.GetActiveBan(steamid)) then
					return fail(ply, target:Nick() .. " уже забанен")
				end

				if target.AdminNeo_Jailed and AdminNeo.UnjailPlayer then
					AdminNeo.UnjailPlayer(target)
				end
			end
		end

		local seconds, reasonText = AdminNeo.ParseDuration(rest, (C.DefaultBanMinutes or 60) * 60)
		local minutes = math.Clamp((tonumber(seconds) or 0) / 60, 0, C.MaxBanMinutes)
		reasonText = AdminNeo.CleanText(reasonText ~= "" and reasonText or "не указана", C.MaxReasonLength)

		local record = AdminNeo.AddBan(ply, steamid, "", minutes, reasonText)
		AdminNeo.Log("бан по ID", ply, nil, string.format("%s | %s | id=%d", steamid, reasonText, record.id))

		for _, target in ipairs(player.GetAll()) do
			if target:SteamID64() == steamid then
				if target.AdminNeo_Jailed and AdminNeo.UnjailPlayer then
					AdminNeo.UnjailPlayer(target)
				end

				if not AdminNeo.SendToBanPoint(target, record) then
					target:Kick(string.format("Забанен (%s). Причина: %s", AdminNeo.FormatDuration(minutes * 60), reasonText))
				end
			end
		end

		done(ply, "Забанен " .. steamid .. " — " .. AdminNeo.FormatDuration(minutes * 60))
	end,
})

AdminNeo.RegisterCommand({
	name = "unban",
	permission = "unban",
	usage = "<steamid|ник> [причина]",
	desc = "Снять бан по SteamID или нику",
	fn = function(ply, args)
		local first, rest = string.match(string.Trim(args or ""), "^(%S+)%s*(.*)$")
		if not first then return fail(ply, "укажите SteamID или ник") end

		local ids = {}
		local steamid = AdminNeo.NormalizeSteamID(first)

		if steamid then
			ids[steamid] = true
		else
			local needle = string.lower(first)

			for _, target in ipairs(player.GetAll()) do
				if string.find(string.lower(target:Nick()), needle, 1, true) then
					ids[target:SteamID64()] = true
				end
			end

			for _, record in ipairs(AdminNeo.Bans) do
				if record.lifted_at == 0 and string.find(string.lower(record.name or ""), needle, 1, true) then
					ids[record.steamid] = true
				end
			end
		end

		local lifted = 0

		for id in pairs(ids) do
			for _, record in ipairs(AdminNeo.Bans) do
				if record.steamid == id and record.lifted_at == 0 then
					AdminNeo.LiftBan(record, ply, rest)
					lifted = lifted + 1
				end
			end

			if AdminNeo.ReleaseBanBySteamID then
				AdminNeo.ReleaseBanBySteamID(id)
			end

			AdminNeo.Log("разбан", ply, nil, id .. (rest ~= "" and (" | " .. rest) or ""))
		end

		if lifted == 0 then return fail(ply, "активных банов не найдено") end

		done(ply, "Снято банов: " .. lifted)
	end,
})

AdminNeo.RegisterCommand({
	name = "bans",
	permission = "bans",
	usage = "[фильтр]",
	desc = "Список активных банов",
	fn = function(ply, args)
		local filter = string.lower(AdminNeo.CleanText(args, 64))
		local list = AdminNeo.GetOnlineBans()
		local lines = {}
		local total = 0

		for _, record in ipairs(list) do
			local text = string.format("#%d %s", record.id, record.steamid)
			if record.name ~= "" then text = text .. " (" .. record.name .. ")" end
			text = text .. " — " .. AdminNeo.FormatDuration(record.expires > 0 and (record.expires - os.time()) or 0)
			if record.reason ~= "" then text = text .. " | " .. record.reason end

			if filter == "" or string.find(string.lower(text), filter, 1, true) then
				total = total + 1
				if #lines < 20 then lines[#lines + 1] = text end
			end
		end

		if total == 0 then return done(ply, "Активных банов нет.") end

		if total > #lines then
			lines[#lines + 1] = string.format("... и ещё %d", total - #lines)
		end

		AdminNeo.Notify(ply, "Активные баны (" .. total .. "):\n" .. table.concat(lines, "\n"), C.AccentColor, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "slay",
	aliases = { "kill" },
	permission = "slay",
	usage = "<игрок>",
	desc = "Убить игрока",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		AdminNeo.Log("слэй", ply, target, "")
		done(ply, "Убит " .. target:Nick())
		target:Kill()
	end,
})

AdminNeo.RegisterCommand({
	name = "slayall",
	permission = "slayall",
	usage = "",
	desc = "Убить всех, кого разрешает иммунитет",
	fn = function(ply, args)
		local count = 0

		for _, target in ipairs(player.GetAll()) do
			if target ~= ply and AdminNeo.CanTarget(ply, target) then
				target:Kill()
				count = count + 1
			end
		end

		AdminNeo.Log("слэй всех", ply, nil, "затронуто: " .. count)
		done(ply, "Убито игроков: " .. count)
	end,
})

AdminNeo.RegisterCommand({
	name = "respawn",
	permission = "respawn",
	usage = "<игрок>",
	desc = "Возродить игрока",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		AdminNeo.Log("респавн", ply, target, "")
		done(ply, "Возрождён " .. target:Nick())
		target:Spawn()
	end,
})

AdminNeo.RegisterCommand({
	name = "freeze",
	permission = "freeze",
	usage = "<игрок>",
	desc = "Заморозить игрока",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		target:Freeze(true)
		AdminNeo.Log("заморозка", ply, target, "")
		done(ply, "Заморожен " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "unfreeze",
	permission = "freeze",
	usage = "<игрок>",
	desc = "Разморозить игрока",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		target:Freeze(false)
		AdminNeo.Log("разморозка", ply, target, "")
		done(ply, "Разморожен " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "god",
	permission = "god",
	usage = "[игрок]",
	desc = "Включить бессмертие",
	fn = function(ply, args)
		local target, _, err

		if string.Trim(args or "") == "" then
			if not needPlayer(ply) then return end
			target = ply
		else
			target, _, err = AdminNeo.ParseSingleTarget(ply, args)
			if not target then return fail(ply, err) end
		end

		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		target:GodEnable()
		AdminNeo.Log("бессмертие", ply, target, "включено")
		done(ply, "Бессмертие включено: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "ungod",
	permission = "god",
	usage = "[игрок]",
	desc = "Выключить бессмертие",
	fn = function(ply, args)
		local target, _, err

		if string.Trim(args or "") == "" then
			if not needPlayer(ply) then return end
			target = ply
		else
			target, _, err = AdminNeo.ParseSingleTarget(ply, args)
			if not target then return fail(ply, err) end
		end

		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		target:GodDisable()
		AdminNeo.Log("бессмертие", ply, target, "выключено")
		done(ply, "Бессмертие выключено: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "hp",
	permission = "hp",
	usage = "<игрок> [1-1000]",
	desc = "Установить здоровье",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local amount = math.Clamp(tonumber(rest) or 100, 1, 1000)
		target:SetHealth(amount)

		AdminNeo.Log("здоровье", ply, target, tostring(amount))
		done(ply, string.format("%s: HP = %d", target:Nick(), amount))
	end,
})

AdminNeo.RegisterCommand({
	name = "armor",
	permission = "armor",
	usage = "<игрок> [0-255]",
	desc = "Установить броню",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local amount = math.Clamp(tonumber(rest) or 100, 0, 255)
		target:SetArmor(amount)

		AdminNeo.Log("броня", ply, target, tostring(amount))
		done(ply, string.format("%s: броня = %d", target:Nick(), amount))
	end,
})

AdminNeo.RegisterCommand({
	name = "strip",
	permission = "strip",
	usage = "<игрок>",
	desc = "Забрать всё оружие",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		target:StripWeapons()
		AdminNeo.Log("изъятие оружия", ply, target, "")
		done(ply, "Оружие изъято у " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "ignite",
	permission = "ignite",
	usage = "<игрок> [секунды]",
	desc = "Поджечь игрока",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local seconds = math.Clamp(tonumber(rest) or 10, 1, 120)
		target:Ignite(seconds)

		AdminNeo.Log("поджог", ply, target, seconds .. " сек")
		done(ply, string.format("%s горит (%d сек)", target:Nick(), seconds))
	end,
})

AdminNeo.RegisterCommand({
	name = "extinguish",
	permission = "ignite",
	usage = "<игрок>",
	desc = "Потушить игрока",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		target:Extinguish()
		AdminNeo.Log("тушение", ply, target, "")
		done(ply, "Потушен " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "noclip",
	permission = "noclip",
	usage = "[игрок]",
	desc = "Переключить noclip",
	fn = function(ply, args)
		local target, _, err

		if string.Trim(args or "") == "" then
			if not needPlayer(ply) then return end
			target = ply
		else
			target, _, err = AdminNeo.ParseSingleTarget(ply, args)
			if not target then return fail(ply, err) end
		end

		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local enabled
		if target:GetMoveType() == MOVETYPE_NOCLIP then
			target:SetMoveType(MOVETYPE_WALK)
			enabled = false
		else
			target:SetMoveType(MOVETYPE_NOCLIP)
			enabled = true
		end

		AdminNeo.Log("noclip", ply, target, enabled and "включен" or "выключен")
		done(ply, string.format("%s: noclip %s", target:Nick(), enabled and "включен" or "выключен"))
	end,
})

AdminNeo.RegisterCommand({
	name = "tp",
	aliases = { "goto" },
	permission = "tp",
	usage = "<игрок>",
	desc = "Телепортироваться к игроку",
	fn = function(ply, args)
		if not needPlayer(ply) then return end

		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		saveReturnPosition(ply)
		teleportTo(ply, target:GetPos() + Vector(0, 0, 8))

		AdminNeo.Log("телепорт к", ply, target, "")
		done(ply, "Телепорт к " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "bring",
	permission = "bring",
	usage = "<игрок>",
	desc = "Притянуть игрока к себе",
	fn = function(ply, args)
		if not needPlayer(ply) then return end

		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		saveReturnPosition(target)
		teleportTo(target, ply:GetPos() + ply:GetAimVector() * 72 + Vector(0, 0, 8))

		AdminNeo.Log("притянут", ply, target, "")
		done(ply, "Притянут " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "return",
	permission = "return",
	usage = "[игрок]",
	desc = "Вернуть игрока на прошлую позицию",
	fn = function(ply, args)
		if not needPlayer(ply) then return end

		local target, _, err

		if string.Trim(args or "") == "" then
			target = ply
		else
			target, _, err = AdminNeo.ParseSingleTarget(ply, args)
			if not target then return fail(ply, err) end
		end

		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local position = target.AdminNeo_ReturnPos
		if not position then return fail(ply, "нет сохранённой позиции для " .. target:Nick()) end

		target.AdminNeo_ReturnPos = nil
		teleportTo(target, position)

		AdminNeo.Log("возврат", ply, target, "")
		done(ply, "Возвращён " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "give",
	permission = "give",
	usage = "<игрок> <класс оружия>",
	desc = "Выдать оружие игроку",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local class = AdminNeo.CleanText(rest, 64)
		if class == "" then return fail(ply, "укажите класс оружия, например weapon_crowbar") end

		local ok = pcall(function() target:Give(class) end)
		if not ok then return fail(ply, "не удалось выдать " .. class) end

		AdminNeo.Log("выдача оружия", ply, target, class)
		done(ply, string.format("%s получил %s", target:Nick(), class))
	end,
})

AdminNeo.RegisterCommand({
	name = "clean",
	permission = "clean",
	usage = "<игрок>",
	desc = "Удалить объекты игрока",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local removed = 0

		for _, entity in ipairs(ents.GetAll()) do
			if IsValid(entity) and not entity:IsPlayer() and entity:GetOwner() == target then
				entity:Remove()
				removed = removed + 1
			end
		end

		AdminNeo.Log("очистка объектов", ply, target, "удалено: " .. removed)
		done(ply, string.format("Удалено объектов %s: %d", target:Nick(), removed))
	end,
})

AdminNeo.RegisterCommand({
	name = "cleanup",
	permission = "cleanup",
	usage = "yes",
	desc = "Удалить все объекты игроков на карте",
	fn = function(ply, args)
		if string.lower(string.Trim(args or "")) ~= "yes" then
			return fail(ply, "Подтвердите: !cleanup yes")
		end

		local removed = 0

		for _, entity in ipairs(ents.GetAll()) do
			if IsValid(entity) and not entity:IsPlayer() and IsValid(entity:GetOwner()) then
				entity:Remove()
				removed = removed + 1
			end
		end

		AdminNeo.Log("полная очистка", ply, nil, "удалено: " .. removed)
		done(ply, "Удалено объектов: " .. removed)
	end,
})

AdminNeo.RegisterCommand({
	name = "mute",
	permission = "mute",
	usage = "<игрок>",
	desc = "Заблокировать голосовой чат",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		if not AdminNeo.SetMute(target, true) then
			return fail(ply, "этот сервер не поддерживает блокировку голоса (SetMuted)")
		end
		AdminNeo.Log("мут", ply, target, "")
		done(ply, "Голос заблокирован: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "unmute",
	permission = "mute",
	usage = "<игрок>",
	desc = "Вернуть голосовой чат",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		AdminNeo.SetMute(target, false)
		AdminNeo.Log("размут", ply, target, "")
		done(ply, "Голос возвращён: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "gag",
	permission = "gag",
	usage = "<игрок>",
	desc = "Заблокировать текстовый чат",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		AdminNeo.SetGag(target, true)
		AdminNeo.Log("гаг", ply, target, "")
		done(ply, "Чат заблокирован: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "ungag",
	permission = "gag",
	usage = "<игрок>",
	desc = "Вернуть текстовый чат",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		AdminNeo.SetGag(target, false)
		AdminNeo.Log("разгаг", ply, target, "")
		done(ply, "Чат возвращён: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "setgroup",
	aliases = { "adduser" },
	permission = "setgroup",
	usage = "<игрок> <группа> [минуты]",
	desc = "Выдать игроку группу",
	fn = function(ply, args)
		local target, rest, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		local groupWord, tail = string.match(string.Trim(rest or ""), "^(%S+)%s*(.*)$")
		if not groupWord then
			return fail(ply, "Укажите группу: " .. table.concat(AdminNeo.GroupNames(), ", "))
		end

		local groupName = string.lower(groupWord)
		local group = AdminNeo.Groups[groupName]
		if not group then
			return fail(ply, "Нет такой группы. Доступны: " .. table.concat(AdminNeo.GroupNames(), ", "))
		end

		if IsValid(ply) and not AdminNeo.IsOwner(ply) and group.level >= AdminNeo.GetLevel(ply) then
			return fail(ply, "нельзя выдать группу своего уровня или выше")
		end

		local minutes = 0
		if tail ~= "" then
			minutes = math.Clamp(tonumber(tail) or 0, 0, C.MaxBanMinutes)
		end

		local expires = minutes > 0 and (os.time() + minutes * 60) or 0

		AdminNeo.SavePlayerGroup(target:SteamID64(), groupName, expires, target:Nick())
		if AdminNeo.SyncUsergroup then AdminNeo.SyncUsergroup(target, true) end
		if AdminNeo.ApplyTeam then AdminNeo.ApplyTeam(target, true) end
		AdminNeo.Log("выдача группы", ply, target, string.format("%s%s", groupName,
			minutes > 0 and (" на " .. AdminNeo.FormatDuration(minutes * 60)) or ""))

		done(ply, string.format("%s теперь %s", target:Nick(), group.title))
	end,
})

AdminNeo.RegisterCommand({
	name = "removeuser",
	permission = "setgroup",
	usage = "<игрок>",
	desc = "Забрать группу у игрока",
	fn = function(ply, args)
		local target, _, err = AdminNeo.ParseSingleTarget(ply, args)
		if not target then return fail(ply, err) end
		if not AdminNeo.CanTarget(ply, target) then return fail(ply, "не хватает иммунитета над этой целью") end

		AdminNeo.ClearPlayerGroup(target:SteamID64())
		if AdminNeo.RestoreUsergroup then AdminNeo.RestoreUsergroup(target) end
		if AdminNeo.ApplyTeam then AdminNeo.ApplyTeam(target, true) end
		AdminNeo.Log("снятие группы", ply, target, "")
		done(ply, "Группа снята: " .. target:Nick())
	end,
})

AdminNeo.RegisterCommand({
	name = "groups",
	permission = "groups",
	usage = "",
	desc = "Список групп и их уровней",
	fn = function(ply, args)
		local lines = {}

		for _, group in ipairs(AdminNeo.SortedGroups()) do
			lines[#lines + 1] = string.format("[%d] %s (%s) — прав: %d", group.level, group.title, group.name, AdminNeo.CountPermissions(group))
		end

		AdminNeo.Notify(ply, "Группы:\n" .. table.concat(lines, "\n"), C.AccentColor, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "who",
	usage = "",
	desc = "Кто онлайн и в какой группе",
	fn = function(ply, args)
		local list = player.GetAll()

		table.sort(list, function(a, b)
			return AdminNeo.GetLevel(a) > AdminNeo.GetLevel(b)
		end)

		local lines = {}

		for index, target in ipairs(list) do
			local group = AdminNeo.GetGroup(target)
			lines[#lines + 1] = string.format("%d. %s — %s", index, target:Nick(), group and group.title or "?")
		end

		AdminNeo.Notify(ply, "Онлайн (" .. #list .. "):\n" .. table.concat(lines, "\n"), C.AccentColor, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "admins",
	usage = "",
	desc = "Администрация онлайн",
	fn = function(ply, args)
		local lines = {}

		for _, target in ipairs(player.GetAll()) do
			if AdminNeo.IsStaff(target) then
				local group = AdminNeo.GetGroup(target)
				lines[#lines + 1] = string.format("%s — %s", target:Nick(), group and group.title or "?")
			end
		end

		if #lines == 0 then return done(ply, "Администрации сейчас нет онлайн.") end

		AdminNeo.Notify(ply, "Администрация онлайн:\n" .. table.concat(lines, "\n"), C.AccentColor, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "myrank",
	aliases = { "rank" },
	usage = "",
	desc = "Показать свою группу и права",
	fn = function(ply, args)
		if not needPlayer(ply) then return end

		local group = AdminNeo.GetGroup(ply)
		local text = string.format("Ваша группа: %s (%s), уровень %d\nПрава: %s",
			group and group.title or "?",
			group and group.name or "?",
			AdminNeo.GetLevel(ply),
			AdminNeo.PermissionList(group) ~= "" and AdminNeo.PermissionList(group) or "нет"
		)

		AdminNeo.Notify(ply, text, C.AccentColor, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "logs",
	permission = "logs",
	usage = "[1-40]",
	desc = "Последние записи журнала",
	fn = function(ply, args)
		local count = tonumber(string.Trim(args or "")) or 15
		local text = AdminNeo.FetchLogs(count)

		if not text then return done(ply, "Журнал пуст.") end

		AdminNeo.Notify(ply, "Журнал:\n" .. text, C.AccentColor, true)
	end,
})

AdminNeo.RegisterCommand({
	name = "clearlogs",
	permission = "clearlogs",
	usage = "yes",
	desc = "Очистить журнал действий",
	fn = function(ply, args)
		if string.lower(string.Trim(args or "")) ~= "yes" then
			return fail(ply, "Подтвердите: !clearlogs yes")
		end

		AdminNeo.ClearLogs()
		AdminNeo.Log("очистка журнала", ply, nil, "")
		done(ply, "Журнал очищен.")
	end,
})

AdminNeo.RegisterCommand({
	name = "reload",
	permission = "reload",
	usage = "",
	desc = "Перечитать группы и привязки из файлов",
	fn = function(ply, args)
		AdminNeo.BuildGroups()
		AdminNeo.LoadPlayerGroups()
		AdminNeo.LoadBans()
		if AdminNeo.LoadTeams then
			AdminNeo.LoadTeams()
			AdminNeo.RefreshTeams()
		end
		if AdminNeo.LoadUserAccess then
			AdminNeo.LoadUserAccess()
		end
		if AdminNeo.LoadJail then
			AdminNeo.LoadJail()
		end

		AdminNeo.Log("перезагрузка конфига", ply, nil, "")
		done(ply, string.format("Загружено групп: %d, привязок: %d, банов: %d, команд: %d, личных прав: %d",
			table.Count(AdminNeo.Groups),
			table.Count(AdminNeo.PlayerGroups),
			#AdminNeo.Bans,
			#AdminNeo.Teams,
			table.Count(AdminNeo.UserAccess)
		))
	end,
})
