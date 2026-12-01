local _, ns = ...
local columns, rows, cellPixels, insetPixels = 60, 16, 4, 12
local frameBytes = columns * rows / 2
local bodyBytes = frameBytes - 10
local blankPacket = string.rep("\0", frameBytes)
local maxMessageBytes, maxQueue, maxAge = 4096, 64, 30
local tickSeconds, holdSeconds, heartbeatSeconds = 0.1, 0.2, 1
local display, label, cells, colors
local layoutUnit, session, sessionNumber

local function Read(func, ...)
    if type(func) ~= "function" then return end
    local ok, first = pcall(func, ...)
    if ok and ns.Public(first) then return first end
end

local function Number(value)
    return type(value) == "number" and value >= 0 and value < math.huge and value
end

local function Now()
    return Number(Read(GetTimePreciseSec)) or Number(Read(GetTime))
end

local function Field(value, limit)
    if ns.PublicString(value) and #value <= limit and not value:find("%c")
            and not value:find("|K", 1, true) then
        return value
    end
end

local function PlayerName(realm)
    if type(UnitName) == "function" then
        local ok, first, last = pcall(UnitName, "player")
        if ok then
            first = Field(first, 96)
            if first then
                -- Forever can return an RP surname separately from the forename.
                -- A second value matching the actual realm is the usual realm return.
                if first:find(" ", 1, true) then return first end
                if not ns.Public(last) then return end
                if last == nil or last == "" then return first end
                last = Field(last, 96)
                if not last then return end
                if last:gsub("%s", ""):lower() == realm:gsub("%s", ""):lower() then return first end
                return Field(first .. " " .. last, 96)
            end
        end
    end
    return Field(Read(UnitFullName, "player"), 96)
end

local function CurrentScope()
    if Read(IsInGuild) ~= true then return end
    local realm = Field(Read(GetNormalizedRealmName), 80) or Field(Read(GetRealmName), 80) or ""
    local owner = PlayerName(realm)
    local guild = Field(Read(GetGuildInfo, "player"), 96)
    if not owner or not guild then return end
    return owner, guild, realm
end

local function ChatAllowed()
    return Read(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown) == false
end

local function Packet(body)
    local a, b = 1, 0
    for index = 1, #body do
        a = (a + body:byte(index)) % 65521
        b = (b + a) % 65521
    end
    return "DGR1" .. string.char(math.floor(#body / 256), #body % 256,
        math.floor(b / 256), b % 256, math.floor(a / 256), a % 256)
        .. body .. string.rep("\0", bodyBytes - #body)
end

local function PixelUnit()
    if not UIParent or type(GetPhysicalScreenSize) ~= "function" then return end
    local ok, _, height = pcall(GetPhysicalScreenSize)
    local scale = Number(Read(UIParent.GetEffectiveScale, UIParent))
    if not ok or not ns.Public(height) then return end
    height = Number(height)
    if not height or height == 0 or not scale or scale == 0 then return end
    -- Same physical-to-UI conversion as Forever's PixelUtil.
    return 768 / height / scale
end

local function Layout(unit)
    if unit == layoutUnit then return end
    layoutUnit = unit
    display:ClearAllPoints()
    display:SetPoint("TOPLEFT", UIParent, "TOPLEFT", insetPixels * unit, -insetPixels * unit)
    local size = cellPixels * unit
    display:SetSize(columns * size, rows * size)
    label:ClearAllPoints()
    label:SetPoint("TOPLEFT", display, "BOTTOMLEFT", 0, -size)
    for index, texture in ipairs(cells) do
        local offset = index - 1
        texture:ClearAllPoints()
        texture:SetPoint("TOPLEFT", display, "TOPLEFT", (offset % columns) * size,
            -math.floor(offset / columns) * size)
        texture:SetSize(size, size)
    end
end

local function CreateDisplay()
    display = CreateFrame("Frame", nil, UIParent)
    display:Hide()
    display:SetFrameStrata("TOOLTIP")
    display:EnableMouse(false)
    display:SetScript("OnHide", function() ns.StopLiveRelay() end)
    label = display:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetText("Guild Relay")
    cells, colors = {}, {}
    for index = 1, columns * rows do
        local texture = display:CreateTexture(nil, "ARTWORK")
        texture:SetSnapToPixelGrid(false)
        texture:SetTexelSnappingBias(0)
        cells[index] = texture
    end
end

local function Pixel(index, nibble)
    if colors[index] ~= nibble then
        colors[index] = nibble
        cells[index]:SetColorTexture(math.floor(nibble / 4) / 3, (nibble % 4) / 3, 0, 1)
    end
end

local function Render(packet)
    for index = 1, frameBytes do
        local byte = packet:byte(index)
        Pixel(index * 2 - 1, math.floor(byte / 16))
        Pixel(index * 2, byte % 16)
    end
end

function ns.StopLiveRelay()
    local current = session
    if not current then return false end
    session = nil
    current.timer:Cancel()
    display:Hide()
    Render(blankPacket)
    return true
end

local function InScope(current)
    local owner, guild, realm = CurrentScope()
    return owner == current.owner and guild == current.guild and realm == current.realm
end

function ns.CheckLiveScope()
    if session and not InScope(session) then ns.StopLiveRelay() end
end

local function Heartbeat(current)
    current.pulse = current.pulse + 1
    return Packet(table.concat({"H", current.id, current.owner, current.guild, current.realm,
        current.allowed and "1" or "0", tostring(current.sequence), tostring(current.pulse)}, "\0"))
end

local function NextMessage(current, now)
    local queue = current.queue
    while queue[1] and now - queue[1].receivedAt >= maxAge do table.remove(queue, 1) end
    local message = queue[1]
    if not message then return end
    local packet = message.parts[message.nextPart]
    message.nextPart = message.nextPart + 1
    if message.nextPart > #message.parts then table.remove(queue, 1) end
    return packet
end

local function Tick()
    ns.CheckLiveScope()
    local current = session
    if not current then return end
    local now, unit = Now(), PixelUnit()
    if not now or not unit then
        ns.StopLiveRelay()
        return
    end
    Layout(unit)
    local allowed = ChatAllowed()
    if current.allowed ~= allowed then
        current.allowed, current.queue = allowed, {}
        current.nextHeartbeat, current.nextFrame = 0, 0
    end
    if now < current.nextFrame then return end
    local packet
    if now >= current.nextHeartbeat then
        packet = Heartbeat(current)
        current.nextHeartbeat = now + heartbeatSeconds
    elseif allowed then
        packet = NextMessage(current, now)
    end
    if packet then
        Render(packet)
        current.nextFrame = now + holdSeconds
    end
end

function ns.ToggleLiveRelay()
    if ns.StopLiveRelay() then
        ns.ChatMessage("Live guild relay stopped.", {repeatable = true})
        return
    end
    local owner, guild, realm = CurrentScope()
    if not owner then
        ns.ChatMessage("Live guild relay requires a character with active guild membership.", {repeatable = true})
        return
    end
    local now, unit = Now(), PixelUnit()
    if not now or not unit or not C_Timer or type(C_Timer.NewTicker) ~= "function"
            or not C_ChatInfo or type(C_ChatInfo.InChatMessagingLockdown) ~= "function" then
        ns.ChatMessage("This client cannot start the live guild relay.", {repeatable = true})
        return
    end
    if not display then CreateDisplay() end
    local epoch = Number(Read(GetServerTime)) or Number(Read(time)) or 0
    sessionNumber = (sessionNumber or 0) + 1
    session = {
        id = string.format("%.0f-%.0f-%d", epoch, now * 1000000, sessionNumber),
        owner = owner, guild = guild, realm = realm,
        queue = {}, sequence = 0, pulse = 0, allowed = ChatAllowed(),
        nextHeartbeat = 0, nextFrame = 0,
        timer = C_Timer.NewTicker(tickSeconds, Tick),
    }
    Tick()
    if session then
        display:Show()
        ns.ChatMessage("The live guild relay is on. Use /dandyguildrelay live to stop.", {
            repeatable = true, commands = {"/dandyguildrelay live"},
        })
    end
end

local function InGameOrigin(discordInfo)
    if not ns.Public(discordInfo) then return false end
    if discordInfo == nil then return true end
    if type(discordInfo) ~= "table" then return false end
    local ok, value = pcall(function() return discordInfo.fromDiscord end)
    return ok and ns.Public(value) and (value == false or value == nil)
end

function ns.ObserveLiveGuildMessage(message, sender, ...)
    local current = session
    if not current or not current.allowed or not ChatAllowed() or not InGameOrigin(select(16, ...)) then return end
    if not InScope(current) then
        ns.StopLiveRelay()
        return
    end
    sender = Field(sender, 96)
    if not sender or not ns.PublicString(message) or #message > maxMessageBytes
            or message:find("\0", 1, true) or message:find("|K", 1, true)
            or not message:find("%S") or #current.queue >= maxQueue then return end
    local now = Now()
    if not now then return end
    local class, race, sex = ns.LiveSenderMetadata(select(10, ...))
    class, race = Field(class, 24) or "", Field(race, 24) or ""
    sex = ns.Public(sex) and (sex == 2 or sex == 3) and tostring(sex) or ""
    local sequence = current.sequence + 1
    local prefix = table.concat({"M", current.id, tostring(sequence), ""}, "\0")
    local suffix = table.concat({"", sender, class, race, sex, ""}, "\0")
    -- Reserve two digits per part counter. Parts split bytes, not UTF-8 characters.
    local capacity = bodyBytes - #prefix - #suffix - 5
    local count = math.ceil(#message / capacity)
    local parts = {}
    for part = 1, count do
        local chunk = message:sub((part - 1) * capacity + 1, part * capacity)
        parts[part] = Packet(prefix .. part .. "/" .. count .. suffix .. chunk)
    end
    current.sequence = sequence
    current.queue[#current.queue + 1] = {receivedAt = now, nextPart = 1, parts = parts}
end
