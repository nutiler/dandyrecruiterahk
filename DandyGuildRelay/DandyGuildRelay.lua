local addonName, ns = ...

local entry = DandySuiteChat and DandySuiteChat.addons[addonName]
if entry then
    entry.label, entry.title = "Guild Relay", "Dandy Guild Relay"
    entry.description = "Optional live guild chat feed for the local Discord relay."
end

function ns.Public(value)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return false end
    end
    return true
end

function ns.PublicString(value)
    return ns.Public(value) and type(value) == "string" and value ~= ""
end

function ns.LiveSenderMetadata(guid)
    if not ns.PublicString(guid) or type(GetPlayerInfoByGUID) ~= "function" then return end
    local ok, _, class, _, race, sex = pcall(GetPlayerInfoByGUID, guid)
    if not ok then return end
    return ns.PublicString(class) and class:match("^[A-Z_]+$"), race, sex
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_GUILD")
events:RegisterEvent("PLAYER_GUILD_UPDATE")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_GUILD" then
        ns.ObserveLiveGuildMessage(...)
    elseif event == "PLAYER_GUILD_UPDATE" then
        ns.CheckLiveScope()
    elseif event == "PLAYER_LOGOUT" then
        ns.StopLiveRelay()
    end
end)

SLASH_DANDYGUILDRELAY1 = "/dandyguildrelay"
SlashCmdList.DANDYGUILDRELAY = function(text)
    if ns.PublicString(text) and text:lower():match("^%s*live%s*$") then
        ns.ToggleLiveRelay()
        return
    end
    ns.ChatMessage("Use /dandyguildrelay live to start or stop the live guild relay.", {
        repeatable = true, commands = {"/dandyguildrelay live"},
    })
end
