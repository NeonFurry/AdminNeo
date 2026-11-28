-- ======================================================================
--  AdminNeo — чат
--  Подсказки команд и теги игроков.
--
--  Разделы: cl_chat, cl_chattags
-- ======================================================================

-- --------------------------------------------------------------------
--  cl_chat.lua — панель подсказок при вводе !команд
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local SUGGEST_ID = "AdminNeo"
local SUGGEST_PREFIX = "[!/]"
local SUGGEST_PRIORITY = 5

local Lookup = {}
local registered = false

local function registerEasyChat()
	if registered then return true end
	if not EasyChat or not istable(EasyChat) then return false end
	if not istable(EasyChat.CmdSuggestions) then return false end
	if not isfunction(EasyChat.CmdSuggestions.AddSuggestionHandler) then return false end

	EasyChat.CmdSuggestions:AddSuggestionHandler(SUGGEST_ID, SUGGEST_PREFIX, Lookup, SUGGEST_PRIORITY)
	registered = true

	return true
end

local function requestSuggestions()
	net.Start("AdminNeo_CmdSuggest")
	net.SendToServer()
end

local function syncSuggestions()
	registerEasyChat()
	requestSuggestions()
end

net.Receive("AdminNeo_CmdSuggest", function()
	local raw = net.ReadString()
	local data = util.JSONToTable(raw or "")

	if not istable(data) then return end

	for key in pairs(Lookup) do
		Lookup[key] = nil
	end

	for name, args in pairs(data) do
		Lookup[name] = istable(args) and args or {}
	end
end)

hook.Add("StartChat", "AdminNeo_CmdSuggest", syncSuggestions)
hook.Add("ECPostLoadModules", "AdminNeo_CmdSuggest", syncSuggestions)

net.Receive("AdminNeo_ChatLine", function()
	local tag = net.ReadString()
	local tagColor = net.ReadColor()
	local nick = net.ReadString()
	local body = net.ReadString()

	if tag == "" then
		tag = "?"
	end

	chat.AddText(
		tagColor, "[" .. tag .. "] ",
		tagColor, nick,
		Color(255, 255, 255), ": ",
		Color(255, 255, 255), body
	)
end)

timer.Simple(5, registerEasyChat)
timer.Simple(20, syncSuggestions)
local function chatEntry()
	local focus = vgui.GetKeyboardFocus()

	if IsValid(focus) and focus.GetText and focus:IsVisible() then
		return focus
	end

	if IsValid(g_ChatEntry) and g_ChatEntry:IsVisible() then
		return g_ChatEntry
	end

	for _, panel in ipairs(vgui.GetAll() or {}) do
		if IsValid(panel) and isfunction(panel.IsKindOf) and isfunction(panel.GetText) and panel:IsVisible() and panel:IsKindOf("DTextEntry") then
			local text = panel:GetText() or ""

			if text ~= "" and (string.sub(text, 1, 1) == "!" or string.sub(text, 1, 1) == "/") then
				return panel
			end
		end
	end

	return nil
end

local function chatText()
	local entry = chatEntry()
	if not entry then return nil end

	return entry:GetText() or ""
end

local function prefixHas(query)
	for name in pairs(Lookup) do
		if string.find(string.lower(name), query, 1, true) == 1 then
			return true
		end
	end

	return false
end

local function matches(text)
	if not text or (#text < 1) then return {} end

	local prefix = text:sub(1, 1)
	if prefix ~= "!" and prefix ~= "/" then return {} end

	local query = string.lower(text:sub(2))
	local out = {}

	for name in pairs(Lookup) do
		if query == "" or string.find(string.lower(name), query, 1, true) == 1 then
			out[#out + 1] = name
		end
	end

	if #out == 0 and query ~= "" then
		for name in pairs(Lookup) do
			if string.find(string.lower(name), query, 1, true) then
				out[#out + 1] = name
			end
		end
	end

	table.sort(out)

	if #out == 0 then
		local all = {}

		for name in pairs(Lookup) do
			all[#all + 1] = name
		end

		table.sort(all)

		for i = 1, math.min(#all, 8) do
			out[i] = all[i]
		end
	end

	return out
end

local function easyChatActive()
	return EasyChat ~= nil and istable(EasyChat.CmdSuggestions) and isfunction(EasyChat.CmdSuggestions.AddSuggestionHandler)
end

hook.Add("HUDPaint", "AdminNeo_CmdHintPanel", function()
	if easyChatActive() then return end

	local text = chatText()

	local list = matches(text)
	if #list == 0 then return end

	local shown = math.min(#list, 8)
	local w, h = 620, shown * 20 + 12
	local x, y = 24, ScrH() - 300
	if easyChatActive() then
		x = ScrW() - w - 20
		y = ScrH() - h - 190
	else
		local entry = chatEntry()

		if IsValid(entry) then
			local ok, sx, sy = pcall(entry.LocalToScreen, entry, 0, 0)

			if ok and isnumber(sx) and isnumber(sy) then
				x = math.Clamp(sx, 8, ScrW() - w - 8)
				y = math.Clamp(sy - h - 12, 8, ScrH() - h - 8)
			end
		end
	end

	draw.RoundedBox(6, x, y, w, h, Color(15, 18, 24, 220))
	surface.SetDrawColor(80, 170, 255, 120)
	surface.DrawOutlinedRect(x, y, w, h, 1)

	for i = 1, shown do
		local name = list[i]
		local def = Lookup[name] or {}
		local usage = (def.usage and def.usage ~= "") and (" " .. def.usage) or ""
		local head = "!" .. name .. usage
		local desc = (def.desc and def.desc ~= "") and (" — " .. def.desc) or ""
		local ty = y + 6 + (i - 1) * 20

		draw.SimpleText(head, "DermaDefaultBold", x + 10, ty, Color(200, 220, 255), 0, 0)

		local headWidth = surface.GetTextSize(head)
		draw.SimpleText(desc, "DermaDefault", x + 16 + headWidth, ty, Color(150, 160, 175), 0, 0)
	end
end)

hook.Add("PlayerButtonDown", "AdminNeo_CmdHintTab", function(_, button)
	if easyChatActive() then return end
	if button ~= KEY_TAB then return end

	local text = chatText()
	local list = matches(text)
	if #list == 0 then return end

	local entry = chatEntry()
	if not IsValid(entry) then return end

	entry:SetText("!" .. list[1] .. " ")

	if isfunction(entry.OnValueChange) then
		pcall(entry.OnValueChange, entry, entry:GetText())
	end
end)

-- --------------------------------------------------------------------
--  cl_chattags.lua — отрисовка тегов в чате
-- --------------------------------------------------------------------

AdminNeo = AdminNeo or {}

local Tags = {}
local wrapper = nil

net.Receive("AdminNeo_ChatTags", function()
	local raw = net.ReadString()
	local data = util.JSONToTable(raw or "")

	Tags = istable(data) and data or {}
end)

local function buildWrapper(previous)
	return function(self)
		local nick = previous and previous(self) or self:Nick() or ""
		local tag = Tags[self:SteamID64()]

		if tag and tag ~= "" then
			return tag .. " " .. nick
		end

		return nick
	end
end

local function ensure()
	if EasyChat then return end

	local meta = FindMetaTable("Player")
	if not meta then return end

	if wrapper and meta.RichNick == wrapper then return end

	local previous = meta.RichNick

	if previous == wrapper then return end

	wrapper = buildWrapper(previous)
	meta.RichNick = wrapper
end

timer.Simple(1, ensure)
timer.Simple(5, ensure)
timer.Create("AdminNeo_ChatTagsClient", 10, 0, ensure)
