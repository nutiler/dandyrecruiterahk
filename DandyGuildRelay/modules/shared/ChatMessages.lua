local addonName,ns=...
-- Bundled unchanged by each addon. No shared addon dependency or saved state.
if type(ns)~='table' or type(addonName)~='string' then return end
local broker=_G.DandySuiteChat
if not broker then
    broker={revision=1,addons={},frames=setmetatable({},{__mode='k'}),windowHooks={}}
    _G.DandySuiteChat=broker
end
if (broker.revision or 0)<5 then
    -- Upgrade the shared object in place so existing hooks and addon copies
    -- use the new behavior without duplicate handlers.
    broker.revision=5

    local function Public(value)
        return not (issecretvalue and issecretvalue(value))
    end
    local function ReadableTable(value)
        return Public(value) and type(value)=='table'
            and not (issecrettable and issecrettable(value))
            and (not canaccesstable or canaccesstable(value))
    end
    local function Identity(link)
        if not Public(link) or type(link)~='string' then return end
        return link:match('^addon:DandySuite:([%w_]+)$')
    end
    local function Command(link)
        if not Public(link) or type(link)~='string' then return end
        local name,id=link:match('^addon:DandySuite:command:([%w_]+):v3:(%x+)$')
        local entry=name and broker.addons[name]
        local command=entry and entry.commands and entry.commands[id]
        if command then return command,entry end
    end
    function broker.HandleCommand(link,button,frame)
        if not Public(button)then return false end
        if button and button~='LeftButton'then return false end
        local command=Command(link)
        if not command then return false end
        -- Prepare the command for review. Never submit chat, parse a command
        -- or invoke a slash handler from a hyperlink click.
        if ChatFrameUtil and type(ChatFrameUtil.OpenChat)=='function'then
            local ok=pcall(ChatFrameUtil.OpenChat,command,frame)
            if ok then return true end
        end
        if type(ChatFrame_OpenChat)=='function'then
            local ok=pcall(ChatFrame_OpenChat,command,frame)
            if ok then return true end
        end
        local getter=(ChatFrameUtil and ChatFrameUtil.GetActiveWindow) or ChatEdit_GetActiveWindow
        local edit
        if type(getter)=='function'then
            local ok,value=pcall(getter)
            if ok then edit=value end
        end
        edit=edit or ACTIVE_CHAT_EDIT_BOX or (DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox)
        if edit and type(edit.SetText)=='function'then
            return pcall(function()
                if type(edit.Show)=='function'then edit:Show()end
                edit:SetText(command)
                if type(edit.SetFocus)=='function'then edit:SetFocus()end
            end)
        end
        return false
    end
    function broker.InstallCommandHandler()
        if broker.commandHandler then return end
        if EventRegistry and type(EventRegistry.RegisterCallback)=='function'then
            EventRegistry:RegisterCallback('SetItemRef',function(_,link,text,button,frame)
                broker.HandleCommand(link,button,frame)
            end,broker)
            broker.commandHandler='event'
        elseif type(hooksecurefunc)=='function' and type(SetItemRef)=='function'then
            hooksecurefunc('SetItemRef',function(link,text,button,frame)
                broker.HandleCommand(link,button,frame)
            end)
            broker.commandHandler='secure-hook'
        end
    end
    local function Version(entry)
        local read=(C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
        if type(read)=='function' then
            local ok,value=pcall(read,entry.name,'Version')
            if ok and Public(value) and type(value)=='string' and value~='' then return value end
        end
        local value=entry.namespace.version
        if Public(value) and type(value)=='string' and value~='' then return value end
        return 'Unavailable'
    end
    function broker.ShowTooltip(frame,link)
        local command,commandEntry=Command(link)
        local entry=commandEntry or broker.addons[Identity(link)]
        if not entry then
            -- A native item/player tooltip may already have been opened by
            -- Blizzard. Leave that tooltip intact and drop only our ownership.
            if broker.tooltipOwner==frame then broker.tooltipOwner,broker.tooltipLink=nil,nil end
            return false
        end
        local tooltip=GameTooltip
        if not tooltip or type(tooltip.SetOwner)~='function' or type(tooltip.SetText)~='function'
            or type(tooltip.AddLine)~='function' or type(tooltip.Show)~='function' then return false end
        tooltip:SetOwner(frame,'ANCHOR_CURSOR')
        -- Unwrapped rows let the native tooltip widen to fit its longest line,
        -- without leaving a forced width on later item/player tooltips.
        if command then
            tooltip:SetText(command,1,0.82,0,1,false)
            tooltip:AddLine('Click to add to chat.',1,1,1,false)
        else
            tooltip:SetText(entry.title,0.47,0.84,0.42,1,false)
            tooltip:AddLine('Version: '..Version(entry),0.65,0.65,0.65,false)
            tooltip:AddLine(entry.description,0.85,0.85,0.85,false)
            tooltip:AddLine('Support: discord.gg/pugs',1,1,1,false)
        end
        broker.tooltipOwner,broker.tooltipLink=frame,link
        tooltip:Show()
        return true
    end
    function broker.HideTooltip(frame,link)
        if broker.tooltipOwner~=frame then return false end
        if not Public(link)then return false end
        if link~=nil then
            if broker.tooltipLink and link~=broker.tooltipLink then return false end
            if not broker.tooltipLink and not Identity(link) and not Command(link)then return false end
        end
        broker.tooltipOwner,broker.tooltipLink=nil,nil
        local tooltip=GameTooltip
        if tooltip and type(tooltip.Hide)=='function' and
            (type(tooltip.IsOwned)~='function' or tooltip:IsOwned(frame))then tooltip:Hide()end
        return true
    end
    local frameHooks={
        {'OnHyperlinkEnter',function(frame,link)broker.ShowTooltip(frame,link)end},
        {'OnHyperlinkLeave',function(frame,link)broker.HideTooltip(frame,link)end},
        {'OnHide',function(frame)broker.HideTooltip(frame)end},
    }
    function broker.AttachFrame(frame)
        if not Public(frame) or not frame then return end
        local completed=broker.frames[frame]
        if completed==true then return end
        if type(frame.HookScript)~='function'then return end
        for index=(completed or 0)+1,#frameHooks do
            local hook=frameHooks[index]
            if not pcall(frame.HookScript,frame,hook[1],hook[2])then return end
            broker.frames[frame]=index
        end
        broker.frames[frame]=true
    end
    local function NewChatWindow()broker.AttachChatFrames()end
    function broker.AttachChatFrames()
        broker.InstallCommandHandler()
        broker.AttachFrame(DEFAULT_CHAT_FRAME)
        broker.AttachFrame(ChatFrame1)
        local count=NUM_CHAT_WINDOWS
        if not Public(count) or type(count)~='number'then count=10 end
        for index=1,count do broker.AttachFrame(_G['ChatFrame'..index])end
        if ReadableTable(CHAT_FRAMES)then
            for _,name in ipairs(CHAT_FRAMES)do
                if Public(name) and type(name)=='string'then broker.AttachFrame(_G[name])end
            end
        end
        -- Temporary whisper windows need the same hover behavior. Secure
        -- post-hooks preserve the native constructors, clicks and chat APIs.
        if type(hooksecurefunc)=='function' then
            for _,name in ipairs({'FCF_OpenNewWindow','FCF_OpenTemporaryWindow'})do
                if type(_G[name])=='function' and not broker.windowHooks[name]then
                    broker.windowHooks[name]=pcall(hooksecurefunc,name,NewChatWindow) or nil
                end
            end
        end
    end
    local function Clean(message)
        if not Public(message) or message==nil then return end
        local text=tostring(message)
        text=text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r','')
        text=text:gsub('^%s*|TInterface\\Icons\\INV_Misc_Flower_02[^|]*|t%s*','')
        text=text:gsub('^%s*Dandy[%a]+%s+Dev:%s*',''):gsub('^%s*Dandy[%a]+:%s*','')
        return text:match('^%s*(.-)%s*$')
    end
    local function ValidCommand(command)
        return Public(command) and type(command)=='string' and #command<=255 and
            command:match('^/[%a][%w_%-]*') and not command:find('[|%c]')
    end
    local function CommandMarkup(entry,command)
        entry.commands=entry.commands or {}
        -- Chat history survives reloads. Encoding the complete command gives
        -- the same link the same meaning regardless of emission order. Only
        -- commands registered by a local notice can resolve; never decode input.
        local id=command:gsub('.',function(byte)return string.format('%02x',byte:byte())end)
        entry.commands[id]=command
        return '|cffffff00|Haddon:DandySuite:command:'..entry.name..':v3:'..id..'|h'..command..'|h|r|cffffffff'
    end
    local function FormatPlain(entry,text,commands)
        local output,cursor={},1
        while cursor<=#text do
            local first,last=text:find('/[%a][%w_%-]*',cursor)
            if not first then output[#output+1]=text:sub(cursor);break end
            output[#output+1]=text:sub(cursor,first-1)
            local before=first==1 and '' or text:sub(first-1,first-1)
            local boundary=before=='' or before:match('%s') or before=='(' or before=='[' or before=='"' or before=="'"
            if boundary and text:sub(last+1,last+1)~='/'then
                local command=text:sub(first,last)
                for _,candidate in ipairs(commands)do
                    local finish=first+#candidate-1
                    if text:sub(first,finish)==candidate and not text:sub(finish+1,finish+1):match('[%w_%-]')then
                        command=candidate;last=finish;break
                    end
                end
                output[#output+1]=CommandMarkup(entry,command)
            else output[#output+1]=text:sub(first,last)end
            cursor=last+1
        end
        return table.concat(output)
    end
    local function FormatBody(entry,line,options)
        local commands={}
        if ReadableTable(options.commands)then
            for _,command in ipairs(options.commands)do
                if ValidCommand(command)then commands[#commands+1]=command end
            end
            table.sort(commands,function(a,b)return #a>#b end)
        end
        local output,cursor={},1
        while cursor<=#line do
            local first=line:find('|H',cursor,true)
            if not first then output[#output+1]=FormatPlain(entry,line:sub(cursor),commands);break end
            output[#output+1]=FormatPlain(entry,line:sub(cursor,first-1),commands)
            local label=line:find('|h',first+2,true)
            local ending=label and line:find('|h',label+2,true)
            if not ending then output[#output+1]=line:sub(first);break end
            output[#output+1]=line:sub(first,ending+1)
            cursor=ending+2
        end
        return table.concat(output)
    end
    function broker.Emit(entry,message,options)
        local text=Clean(message)
        if not text or text=='' then return false end
        options=ReadableTable(options) and options or {}
        local repeatable=Public(options.repeatable) and options.repeatable==true
        local key=Public(options.key) and type(options.key)=='string' and ('key:'..options.key)or nil
        if not repeatable and key and entry.seen[key]then return false end
        local sent=false
        for line in text:gmatch('[^\r\n]+')do
            line=line:match('^%s*(.-)%s*$')
            if line~='' then
                local lineKey='text:'..line
                if repeatable or key or not entry.seen[lineKey]then
                    if not sent then broker.AttachChatFrames()end
                    local prefix='|Haddon:DandySuite:'..entry.name..'|h|TInterface\\Icons\\INV_Misc_Flower_02:16:16|t |cff78d66b'..entry.label..':|r|h '
                    local output=prefix..'|cffffffff'..FormatBody(entry,line,options)..'|r'
                    if type(print)=='function' then print(output)
                    elseif DEFAULT_CHAT_FRAME and type(DEFAULT_CHAT_FRAME.AddMessage)=='function' then
                        DEFAULT_CHAT_FRAME:AddMessage(output,1,1,1)
                    else return sent end
                    if not repeatable then entry.seen[lineKey]=true end
                    sent=true
                end
            end
        end
        if sent and key and not repeatable then entry.seen[key]=true end
        return sent
    end
end

local label=addonName:gsub('^Dandy',''):gsub('Dev$','')
local descriptions={
    UI='Blizzard UI customization, chat and gameplay helpers.',
    Map='Terrain maps, quest navigation and map pins.',
    Extras='Screenshot, auction, combat and utility tools.',
    MapData='Optional terrain and interior artwork for Dandy maps.',
}
local development=addonName:match('Dev$')~=nil
local entry=broker.addons[addonName] or {seen={}}
entry.name=addonName
entry.namespace=ns
entry.label=label=='MapData' and 'Map Data' or label
entry.title='Dandy'..label..(development and ' Dev' or '')
entry.description=descriptions[label] or 'Dandy addon tools and customization.'
entry.development=development
broker.addons[addonName]=entry
function ns.ChatMessage(message,options)return broker.Emit(entry,message,options)end
-- No frame allocation, global print override, outgoing chat or saved variables.
broker.AttachChatFrames()
