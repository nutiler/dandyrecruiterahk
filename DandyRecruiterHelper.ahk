#Requires AutoHotkey v2.0
#SingleInstance Force
#MaxThreadsPerHotkey 1

; DandyRecruiterAHK 1.1.4 - optional Windows helper for DandyRecruiter.
; Copyright (c) 2026 Dandy. All rights reserved.
; Stable Windows companion for the separately installed addon.
; Existing invite/scan/reload steps support DandyRecruiter 1.4.0 or later.
; Optional announcement steps require the matching announcement-workflow addon.
; The addon owns eligibility and preventive pacing; this helper has no limiter.
; Prior tagged helper versions remain available on GitHub.
; Source and version history: https://github.com/nutiler/dandyrecruiterapps
;
; EASY SETUP
; 1. Install AutoHotkey v2 from https://www.autohotkey.com/.
; 2. Exit all other helper copies, then double-click your chosen download.
; 3. Setup lets you choose a Step key/button and WoW Recruit next key.
;    Defaults are Up and F8. Matching DandyRecruiter builds provide F8.
;    For a custom key, bind the SAME key to Recruit next in WoW under
;    Key Bindings > Dandy Suite > DandyRecruiter. Older builds also support
;    an action button containing /dandyrecruit queued.
; 4. Save, focus the recruiter client, close chat/copy input and press
;    Ctrl+Alt+your Step key/button to arm that client. Esc disarms it.
; 5. A floating button appears for the active armed client. Left-click it once
;    for each separate action, or use the Step key: Recruit next, Ctrl+C,
;    Enter (finish copying), Enter (open chat), Ctrl+V, Enter (send).
;    Inspect the line before the final click. Holding never repeats; clicks
;    during a running step are discarded. The tray can hide/show the button.
; A copied waiting status is not an invite or command: the next tap sends
; Escape only, then another tap retries Recruit next when ready.
; A missing/empty copy discards the unfinished command and stays armed at step one.
; The next physical tap retries Recruit next; timeout recovery sends no key.
; Fresh unrecognized copied text still stops without sending Escape. Close
; unfinished input yourself, then re-arm. Attempt counts are retained.
; Reopen Setup from the AutoHotkey tray icon. Saving disarms every client;
; close unfinished chat/copy input manually before arming again.
;
; Auto-detects _forever_ installations on any drive. Each client owns its state.
; Alt-Tab retires pre-chat work; the next tap requests a fresh action. Losing
; focus while native chat could be open stops for manual cleanup and re-arming.
; Ordinary gaps between taps do not reset the current foreground cycle.
; Mouse movement does not affect steps. Taps while a main mouse button is held
; send nothing. Releasing ordinary mouse input discards an unfinished cycle
; without sending keys; the next physical tap starts at Recruit next.
; Pressing the WoW Recruit next key separately during a helper cycle stops the
; remaining helper input. Close unfinished WoW input, then re-arm.
; Close any unfinished native chat/copy input before starting that fresh cycle.
; The addon owns recruitment pacing and its cooldown display. This helper
; shows final invite attempts per armed client, not confirmed invitations.
; A completed cycle stays armed at step one. The attempt count continues.
; Brief input settling gives WoW time to update before the next separate tap.
; Transient clipboard reads retry without sending another copy key.
; When stopped, clear unfinished game input before clicking the floating
; button to re-arm. Re-arming itself sends no game action.
; The addon supplies the highlighted /ginvite First Last, /who or exact /reload command.
; Opt-in announcement copies have a scoped fresh marker. Only this helper
; removes that marker before pasting the native channel command. Plain public
; chat commands are never accepted from the clipboard. Start with Recruit next
; and let the helper copy the selected line. Manual copy is for pasting by hand.
; Announcement copies expire after two minutes, and finished tokens cannot
; replay through a wait.
; Older addon builds without keyboard /who fallback need Scan next/Wingman
; to obtain Ready players first. Native server/addon cooldowns still apply.
; Exit from the tray menu to stop. Setup saves controls for this
; Windows user; no account settings, game data or executable are bundled.
; This optional helper is not required by the addon. Its separate taps are
; not a guarantee of approval by Blizzard or CurseForge.

helperBuild := "2026-11-30 stable-1.1.4 announcement-flow input-guard status-panel guild-relay"
settings := {stepKey: "Up", actionKey: "F8"}
inviteMacroKey := "{F8}"
foreverExe := ""
cycles := Map()
stepOwner := 0
stepHeld := false
clickOwner := 0
clickHeld := false
clickRearm := false
clickIgnored := false
clickPanel := 0
clickPanelButton := 0
clickPanelHeading := 0
clickPanelStatus := 0
clickPanelState := 0
clickPanelVisible := false
clickPanelEnabled := true
registeredHotkeys := []
reconfiguring := false
hotkeysReady := false
restartRequired := false
settingsPath := A_AppData "\DandyRecruiterAHK\settings.ini"
setupWindow := 0
setupStep := 0
setupAction := 0
setupNotice := 0
SetKeyDelay(25, 35)
InitializeHelper()

SupportedKeys(includeMouse := false) {
    keys := ["Up", "Down", "Left", "Right", "Home", "End", "PgUp", "PgDn", "Insert"]
    if !includeMouse
        keys.Push("Delete")
    Loop 24
        keys.Push("F" A_Index)
    Loop 10
        keys.Push("Numpad" (A_Index - 1))
    for _, key in ["NumpadAdd", "NumpadSub", "NumpadMult", "NumpadDiv"]
        keys.Push(key)
    if !includeMouse
        keys.Push("NumpadDot")
    Loop 26
        keys.Push(Chr(64 + A_Index))
    Loop 10
        keys.Push((A_Index - 1) "")
    if includeMouse {
        for _, key in ["MButton", "XButton1", "XButton2"]
            keys.Push(key)
    }
    return keys
}

NormalizeKey(key, includeMouse := false) {
    if Type(key) != "String"
        throw ValueError("Choose a key from the list.")
    for _, allowed in SupportedKeys(includeMouse) {
        if StrLower(key) == StrLower(allowed)
            return allowed
    }
    throw ValueError("That key is not supported. Choose a key from the list.")
}

NormalizeConfig(stepKey, actionKey) {
    result := {stepKey: NormalizeKey(stepKey, true), actionKey: NormalizeKey(actionKey)}
    if result.stepKey == result.actionKey
        throw ValueError("Choose different Step and Recruit next keys.")
    return result
}

HotkeyPlan(config) {
    checked := NormalizeConfig(config.stepKey, config.actionKey)
    key := checked.stepKey
    return [
        {context: "forever", predicate: IsForeverActive, key: "^!" key, callback: ToggleCycle},
        {context: "armed", predicate: InArmedWindow, key: "~*!Tab", callback: PauseActive},
        {context: "armed", predicate: InArmedWindow, key: "~$Esc", callback: DisarmActive},
        {context: "step", predicate: CanMarkStep, key: "$*" key, callback: MarkStepDown},
        {context: "tracked", predicate: HasCycles, key: "~$*" key, callback: IgnoreStep},
        {context: "tracked", predicate: HasCycles, key: "~$*" key " Up", callback: ReleaseStep},
        {context: "click", predicate: CanMarkClick, key: "$*LButton", callback: MarkClickDown},
        {context: "click-release", predicate: HasClickPress, key: "$*LButton Up", callback: ReleaseClick},
        {context: "armed", predicate: InArmedWindow, key: "~$*LButton", callback: InterruptForMouse},
        {context: "armed", predicate: InArmedWindow, key: "~$*RButton", callback: InterruptForMouse},
        {context: "armed", predicate: InArmedWindow, key: "~$*" checked.actionKey, callback: InterruptForAction}
    ]
}

SetHotkeyPlan(plan, enabled) {
    failures := []
    try {
        for _, item in plan {
            if enabled {
                HotIf(item.predicate)
                Hotkey(item.key, item.callback, "On")
            } else {
                ; Rollback must visit the entire plan: later entries may exist
                ; even when an earlier registration failed partway through.
                try {
                    HotIf(item.predicate)
                    Hotkey(item.key, "Off")
                } catch TargetError {
                    ; A not-yet-created variant is already inactive.
                    continue
                } catch as problem {
                    failures.Push(problem)
                }
            }
        }
    } finally {
        HotIf()
    }
    if failures.Length
        throw failures[1]
}

ReplaceHotkeys(config) {
    global registeredHotkeys, hotkeysReady, restartRequired
    if restartRequired
        throw Error("Controls require a restart. Exit and restart the helper before using it.")
    next := HotkeyPlan(config)
    previous := registeredHotkeys
    hotkeysReady := false
    try {
        SetHotkeyPlan(previous, false)
        SetHotkeyPlan(next, true)
    } catch as problem {
        ; Every variant stays ineligible unless cleanup and restoration finish.
        cleanupFailed := false
        for _, plan in [next, previous] {
            try SetHotkeyPlan(plan, false)
            catch
                cleanupFailed := true
        }
        if cleanupFailed {
            restartRequired := true
            registeredHotkeys := []
            throw Error("Controls stopped because a hotkey could not be disabled. Exit and restart the helper before using it.")
        }
        try {
            SetHotkeyPlan(previous, true)
            registeredHotkeys := previous
            hotkeysReady := previous.Length > 0
        } catch {
            restartRequired := true
            registeredHotkeys := []
            hotkeysReady := false
            throw Error("Hotkeys could not be restored. Exit and restart the helper before using it.")
        }
        throw problem
    }
    registeredHotkeys := next
    hotkeysReady := true
}

ReadSettings() {
    global settingsPath
    defaults := NormalizeConfig("Up", "F8")
    if !FileExist(settingsPath)
        return {config: defaults, setup: true, notice: "Choose your controls, then bind the same Recruit next key in WoW."}
    try {
        if IniRead(settingsPath, "Helper", "schema", "") != "1"
            throw ValueError("Unknown settings format")
        checked := NormalizeConfig(IniRead(settingsPath, "Helper", "stepKey", ""), IniRead(settingsPath, "Helper", "actionKey", ""))
        return {config: checked, setup: false, notice: ""}
    } catch {
        return {config: defaults, setup: true, notice: "Saved controls could not be read. Defaults are active until you Save valid choices."}
    }
}

WriteSettings(config) {
    global settingsPath
    config := NormalizeConfig(config.stepKey, config.actionKey)
    SplitPath(settingsPath, , &folder)
    DirCreate(folder)
    temporary := settingsPath "." DllCall("GetCurrentProcessId", "UInt") "." A_TickCount ".tmp"
    try {
        ; Preserve unknown local fields instead of rebuilding the user's INI.
        if FileExist(settingsPath)
            FileCopy(settingsPath, temporary, false)
        IniWrite("1", temporary, "Helper", "schema")
        IniWrite(config.stepKey, temporary, "Helper", "stepKey")
        IniWrite(config.actionKey, temporary, "Helper", "actionKey")
        FileMove(temporary, settingsPath, true)
    } catch as problem {
        try FileDelete(temporary)
        throw problem
    }
}

ApplySettings(stepKey, actionKey) {
    global settings, inviteMacroKey, reconfiguring, hotkeysReady, restartRequired
    if restartRequired
        throw Error("Controls require a restart. Exit and restart the helper before using it.")
    checked := NormalizeConfig(stepKey, actionKey)
    previous := settings
    reconfiguring := true
    try {
        DisarmAll()
        ReplaceHotkeys(checked)
        try WriteSettings(checked)
        catch as problem {
            try ReplaceHotkeys(previous)
            catch {
                ; Even a clean inner rollback can restore the NEW plan. It
                ; cannot be used with the still-OLD settings/action key.
                restartRequired := true
                hotkeysReady := false
                throw Error("Settings could not be restored. Exit and restart the helper before using it.")
            }
            throw problem
        }
        settings := checked
        inviteMacroKey := "{" checked.actionKey "}"
    } finally {
        reconfiguring := false
    }
}

InitializeHelper() {
    global settings, inviteMacroKey, helperBuild
    loaded := ReadSettings()
    settings := loaded.config
    inviteMacroKey := "{" settings.actionKey "}"
    try ReplaceHotkeys(settings)
    catch as problem {
        MsgBox("Controls could not start. No helper input is enabled.`n" problem.Message, "DandyRecruiter Helper", "Icon!")
        ExitApp()
    }
    A_IconTip := "DandyRecruiter Helper - " helperBuild " - Setup in tray menu"
    A_TrayMenu.Delete()
    A_TrayMenu.Add("Setup...", ShowSetup)
    A_TrayMenu.Default := "Setup..."
    A_TrayMenu.Add("Show click button", ToggleClickPanel)
    A_TrayMenu.Check("Show click button")
    A_TrayMenu.Add("Disarm all clients", DisarmAllNotice)
    A_TrayMenu.Add("Guild Discord Relay...", OpenGuildDiscordRelay)
    A_TrayMenu.Add()
    A_TrayMenu.Add("Exit", ExitHelper)
    if loaded.setup
        ShowSetup(loaded.notice)
}

OpenGuildDiscordRelay(*) {
    static workerPid := 0
    title := "DandyRecruiter Guild Discord Relay"
    relayWindow := WinExist(title " ahk_class TkTopLevel")
    if relayWindow {
        try {
            WinActivate("ahk_id " relayWindow)
            return
        }
    }
    if workerPid && ProcessExist(workerPid) {
        MsgBox("The relay is already running. Open its existing window or wait for it to finish starting.", title, "Iconi")
        return
    }
    worker := A_ScriptDir "\guild_relay_app.py"
    if !FileExist(worker) {
        MsgBox("Keep guild_relay_app.py next to this helper from the Guild Discord Relay ZIP.", title, "Icon!")
        return
    }
    try wowWindow := GuildRelayWoWWindow()
    catch ValueError as problem {
        MsgBox(problem.Message, title, "Icon!")
        return
    }
    python := FindGuildRelayPython()
    if !IsObject(python) {
        MsgBox("Install Python 3.10 or later with Tkinter, then open the relay from the tray again.", title, "Icon!")
        return
    }
    ; Pass only the local window and helper process IDs. The relay owns its
    ; configuration, credential prompt, and lifetime independently of recruiting.
    helperPid := DllCall("GetCurrentProcessId", "UInt")
    command := '"' python.path '"' python.flags ' "' worker '" --wow-hwnd ' wowWindow ' --helper-pid ' helperPid
    try Run(command, A_ScriptDir, "", &workerPid)
    catch {
        workerPid := 0
        MsgBox("The relay could not start. Check that Python 3.10 or later with Tkinter is installed.", title, "Icon!")
    }
}

GuildRelayWoWWindow() {
    active := WinActive("A")
    if IsForeverWindow(active)
        return active
    found := 0
    for _, window in WinGetList() {
        if !IsForeverWindow(window)
            continue
        if found
            throw ValueError("More than one WoW Forever window is open. Focus the relay client or leave only that client open, then try again.")
        found := window
    }
    if !found
        throw ValueError("Open WoW Forever and log into the relay character before opening the relay.")
    return found
}

FindGuildRelayPython() {
    localFolder := EnvGet("LOCALAPPDATA")
    launcherFolders := [A_WinDir]
    if localFolder != ""
        launcherFolders.Push(localFolder "\Programs\Python\Launcher", localFolder "\Microsoft\WindowsApps")
    pathFolders := []
    for _, rawFolder in StrSplit(EnvGet("PATH"), ";") {
        folder := Trim(rawFolder, '"' Chr(9) " ")
        if RegExMatch(folder, "i)^(?:[a-z]:\\|\\\\)") {
            pathFolders.Push(folder)
            launcherFolders.Push(folder)
        }
    }
    for _, folder in launcherFolders {
        candidate := folder "\pyw.exe"
        if FileExist(candidate)
            return {path: candidate, flags: " -3"}
    }
    roots := [A_ProgramFiles]
    if localFolder != ""
        roots.InsertAt(1, localFolder "\Programs\Python")
    newest := 0
    executable := ""
    for _, folder in roots {
        Loop Files folder "\Python3*", "D" {
            if !RegExMatch(A_LoopFileName, "^Python3(\d+)(?:[-.].*)?$", &version)
                continue
            minor := Integer(version[1])
            candidate := A_LoopFileFullPath "\pythonw.exe"
            if minor >= 10 && minor > newest && FileExist(candidate) {
                newest := minor
                executable := candidate
            }
        }
    }
    if executable != ""
        return {path: executable, flags: ""}
    if localFolder != "" {
        ; Package-specific aliases work even without WindowsApps on PATH.
        Loop Files localFolder "\Microsoft\WindowsApps\PythonSoftwareFoundation.Python.3.*_*", "D" {
            candidate := A_LoopFileFullPath "\pythonw.exe"
            if RegExMatch(A_LoopFileName, "^PythonSoftwareFoundation\.Python\.3\.(\d+)_", &version)
                && Integer(version[1]) >= 10 && FileExist(candidate)
                return {path: candidate, flags: ""}
        }
    }
    for _, folder in pathFolders {
        if RegExMatch(RTrim(folder, "\"), "i)\\Microsoft\\WindowsApps$")
            continue
        candidate := folder "\pythonw.exe"
        if FileExist(candidate)
            return {path: candidate, flags: ""}
    }
    return 0
}

ShowSetup(notice := "", *) {
    global setupWindow, setupStep, setupAction, setupNotice, settings, helperBuild
    if !IsObject(setupWindow) {
        setupWindow := Gui("", "DandyRecruiter Helper - Setup - " helperBuild)
        setupWindow.SetFont("s10", "Segoe UI")
        setupWindow.AddText("w480", "Choose one key or side mouse button to advance each separate step.")
        setupWindow.AddText("xm y+16", "Step key / button")
        setupStep := setupWindow.AddDropDownList("xm y+5 w230", SupportedKeys(true))
        setupWindow.AddText("xm y+16", "WoW Recruit next key")
        setupAction := setupWindow.AddDropDownList("xm y+5 w230", SupportedKeys())
        setupWindow.AddText("xm y+16 w480", "Matching DandyRecruiter builds provide F8 automatically. For another key, bind that same key in WoW: Key Bindings > Dandy Suite > DandyRecruiter. Older builds also support /dandyrecruit queued.")
        setupWindow.AddText("xm y+12 w480", "Ctrl+Alt+your Step key/button arms or resets a stopped recruiter. Close unfinished input first. Esc disarms active cycles; stopped cycles retain counts. Tap and release once per step.")
        setupWindow.AddText("xm y+14 w480", "Recruitment pacing and cooldowns are controlled by DandyRecruiter in WoW.")
        setupNotice := setupWindow.AddText("xm y+12 w480", "")
        setupWindow.AddButton("xm y+16 w110 Default", "Save").OnEvent("Click", SaveSetup)
        setupWindow.AddButton("x+10 w110", "Cancel").OnEvent("Click", HideSetup)
        setupWindow.OnEvent("Close", HideSetup)
        setupWindow.OnEvent("Escape", HideSetup)
    }
    SelectChoice(setupStep, SupportedKeys(true), settings.stepKey)
    SelectChoice(setupAction, SupportedKeys(), settings.actionKey)
    ; Tray callbacks pass their menu item name; only startup supplies a notice.
    setupNotice.Text := Type(notice) == "String" && notice != "Setup..." ? notice : "Saving disarms all clients. Close unfinished chat/copy input manually before re-arming."
    setupWindow.Show("AutoSize")
}

SelectChoice(control, choices, value) {
    for index, key in choices {
        if key == value {
            control.Choose(index)
            return
        }
    }
}

SaveSetup(*) {
    global setupWindow, setupStep, setupAction, setupNotice
    try ApplySettings(setupStep.Text, setupAction.Text)
    catch as problem {
        setupNotice.Text := "Not saved: " problem.Message
        return
    }
    setupWindow.Hide()
    ToolTip("Controls saved. Focus WoW and arm with " ArmLabel() ".`nThe helper is unarmed.")
    SetTimer(HideIdleTip, -3500)
}

HideSetup(*) {
    global setupWindow
    if IsObject(setupWindow)
        setupWindow.Hide()
}

ClickPanelLabel(state) {
    if state.halted
        return "Click to re-arm"
    if state.mousePaused || GetKeyState("RButton", "P")
        return "Release mouse buttons"
    if state.recoverFocus
        return "Finish waiting step"
    labels := ["1/6  Recruit next", "2/6  Copy command", "3/6  Done copying",
        "4/6  Open chat", "5/6  Paste command", state.commandKind == "scan" ? "6/6  Send scan"
            : state.commandKind == "reload" ? "6/6  Reload UI"
            : state.commandKind == "announcement" ? "6/6  Post ad" : "6/6  Send invite"]
    return labels[state.step]
}

ShowStatusTip(text) {
    tip := ToolTip(text)
    if !tip
        return
    try {
        ; Apply colors to this script's tooltip. The OS still positions it and owns its input.
        if DllCall("UxTheme\SetWindowTheme", "Ptr", tip, "WStr", "", "WStr", "", "Int") != 0
            return
        margins := Buffer(16, 0)
        horizontal := Round(12 * A_ScreenDPI / 96), vertical := Round(8 * A_ScreenDPI / 96)
        NumPut("Int", horizontal, "Int", vertical, "Int", horizontal, "Int", vertical, margins)
        title := "DandyRecruiter"
        SendMessage(0x413, 0x2B2118, 0, , tip) ; TTM_SETTIPBKCOLOR
        SendMessage(0x414, 0xF4EFE9, 0, , tip) ; TTM_SETTIPTEXTCOLOR
        SendMessage(0x418, 0, Round(350 * A_ScreenDPI / 96), , tip) ; TTM_SETMAXTIPWIDTH
        SendMessage(0x41A, 0, margins.Ptr, , tip) ; TTM_SETMARGIN
        SendMessage(0x421, 0, StrPtr(title), , tip) ; TTM_SETTITLEW
        SendMessage(0x41D, 0, 0, , tip) ; TTM_UPDATE
    }
}

PresentStep(state, text) {
    global clickPanel, clickPanelButton, clickPanelHeading, clickPanelStatus, clickPanelState, clickPanelVisible, clickPanelEnabled
    if !IsCurrent(state)
        return
    if !clickPanelEnabled {
        ShowStatusTip(text)
        return
    }
    try {
        if !IsObject(clickPanel) {
            ; Keep WoW's native text input focused while the helper is clicked.
            clickPanel := Gui("+AlwaysOnTop +ToolWindow +E0x08000000 -MinimizeBox -MaximizeBox", "DandyRecruiter")
            clickPanel.BackColor := "18212B"
            try {
                ; Windows 11 can match the native title bar to the panel.
                DllCall("Dwmapi\DwmSetWindowAttribute", "Ptr", clickPanel.Hwnd, "UInt", 35, "UInt*", 0x2B2118, "UInt", 4, "Int")
                DllCall("Dwmapi\DwmSetWindowAttribute", "Ptr", clickPanel.Hwnd, "UInt", 36, "UInt*", 0xF4EFE9, "UInt", 4, "Int")
            }
            clickPanel.MarginX := 14
            clickPanel.MarginY := 12
            clickPanel.SetFont("s11 Bold", "Segoe UI")
            clickPanelHeading := clickPanel.AddText("w298 r1 BackgroundTrans", "")
            clickPanel.SetFont("s10 Norm cE9EFF4", "Segoe UI")
            clickPanelStatus := clickPanel.AddText("xm y+6 w298 r8 BackgroundTrans", "")
            clickPanel.SetFont("s10 Bold c202731", "Segoe UI")
            clickPanelButton := clickPanel.AddButton("xm y+10 w298 h36 -Tabstop", "")
            clickPanel.OnEvent("Close", HideClickPanelNotice)
            ; Raw physical Down/Up handlers own stepping. No GUI Click callback
            ; can advance the same physical release a second time.
        }
        action := ClickPanelLabel(state)
        heading := state.halted ? "Stopped" : action == "Release mouse buttons" ? "Paused"
            : state.recoverFocus ? "Waiting" : "Ready"
        if clickPanelHeading.Text != heading {
            clickPanelHeading.SetFont("c" (state.halted ? "FFA498" : heading == "Ready" ? "9FDCA8" : "FFD18A"))
            clickPanelHeading.Text := heading
        }
        clickPanelButton.Text := action
        clickPanelStatus.Text := state.halted && InStr(text, "STOPPED: ", true) == 1 ? SubStr(text, 10) : text
        if !clickPanelVisible || !IsObject(clickPanelState) || clickPanelState != state {
            clickPanel.Show("Hide AutoSize")
            WinGetPos(, , &panelWidth, &panelHeight, clickPanel.Hwnd)
            WinGetClientPos(&x, &y, &width, &height, "ahk_id " state.window)
            clickPanel.Show("NA x" (x + Max(0, width - panelWidth - 20)) " y" (y + Max(0, height - panelHeight - 20)))
        }
        clickPanelState := state
        clickPanelVisible := true
        ToolTip()
    } catch {
        clickPanelEnabled := false
        try A_TrayMenu.Uncheck("Show click button")
        HideClickPanel()
        if IsObject(clickPanel)
            try clickPanel.Destroy()
        clickPanel := 0
        clickPanelButton := 0
        clickPanelHeading := 0
        clickPanelStatus := 0
        ShowStatusTip(text)
    }
}

NeedsClickPanel(state) {
    global clickPanelEnabled, clickPanelVisible, clickPanelState
    return clickPanelEnabled && (!clickPanelVisible || !IsObject(clickPanelState) || clickPanelState != state)
}

HideClickPanel() {
    global clickPanel, clickPanelState, clickPanelVisible
    CancelClickPress()
    if clickPanelVisible && IsObject(clickPanel)
        clickPanel.Hide()
    clickPanelState := 0
    clickPanelVisible := false
}

HideClickPanelNotice(*) {
    global clickPanelEnabled
    clickPanelEnabled := false
    A_TrayMenu.Uncheck("Show click button")
    HideClickPanel()
}

ToggleClickPanel(*) {
    global clickPanelEnabled
    clickPanelEnabled := !clickPanelEnabled
    if clickPanelEnabled
        A_TrayMenu.Check("Show click button")
    else {
        A_TrayMenu.Uncheck("Show click button")
        HideClickPanel()
    }
    state := ActiveCycle()
    if IsObject(state)
        ShowStep(state)
}

IsClickPanelPointer(*) {
    global clickPanel, clickPanelButton, clickPanelVisible
    if !clickPanelVisible || !IsObject(clickPanel) || !IsObject(clickPanelButton)
        return false
    try {
        MouseGetPos(, , &window, &control, 2)
        return window == clickPanel.Hwnd && control == clickPanelButton.Hwnd
    }
    return false
}

CanMarkClick(*) {
    global clickPanelState
    state := ActiveCycle()
    return InArmedWindow() && IsObject(state) && IsCurrent(state)
        && IsObject(clickPanelState) && clickPanelState == state && IsClickPanelPointer()
}

HasClickPress(*) {
    global clickHeld
    return clickHeld
}

CancelClickPress(state := 0) {
    global clickOwner, clickRearm, clickIgnored
    if !IsObject(state) || (IsObject(clickOwner) && clickOwner == state) {
        clickOwner := 0
        clickRearm := false
        clickIgnored := false
    }
}

IsOwnedClickHold(state) {
    global clickOwner, clickHeld
    return clickHeld && IsObject(clickOwner) && clickOwner == state && IsCurrent(state)
        && GetKeyState("LButton", "P") && !GetKeyState("RButton", "P") && IsClickPanelPointer()
}

MarkClickDown(*) {
    global clickHeld, clickOwner, clickRearm, clickIgnored, stepOwner, stepHeld
    if clickHeld
        return
    clickHeld := true
    CancelClickPress()
    state := ActiveCycle()
    if !IsObject(state) || !CanMarkClick() || HasModifiers()
        || IsObject(stepOwner) || stepHeld || GetKeyState("RButton", "P")
        return
    if state.busy {
        ; Recognize the owned mouse hold for the running transaction, but
        ; discard this extra click instead of queuing another step.
        clickOwner := state
        clickIgnored := true
        return
    }
    ; Recognize this owned press before reconciling physical mouse state.
    clickOwner := state
    ReconcileCycle(state)
    if state.mousePaused {
        CancelClickPress(state)
        return
    }
    clickRearm := state.halted
    if !state.halted
        state.paused := false
}

ReleaseClick(*) {
    global clickHeld, clickOwner, clickRearm, clickIgnored
    state := clickOwner
    rearm := clickRearm
    ignored := clickIgnored
    CancelClickPress()
    clickHeld := false
    if ignored || !IsObject(state) || !IsCurrent(state) || !IsClickPanelPointer()
        || state.busy || HasModifiers() || MouseButtonsDown()
        return
    if rearm {
        RearmCycle(state)
        return
    }
    ReconcileCycle(state)
    RunStep(state)
}

ReconcileClickPress() {
    global clickHeld, clickIgnored, clickOwner
    ; A busy release callback may suppress another release of that hotkey.
    ; Retire only the explicitly ignored press when its physical button is up.
    if clickHeld && !GetKeyState("LButton", "P") && (clickIgnored || !IsObject(clickOwner)) {
        CancelClickPress()
        clickHeld := false
    }
}

DisarmAll(*) {
    global cycles, stepOwner, stepHeld
    states := []
    for _, state in cycles
        states.Push(state)
    for _, state in states
        Disarm(state)
    stepOwner := 0
    stepHeld := false
    HideClickPanel()
    SetTimer(WatchFocus, 0)
    ToolTip()
}

DisarmAllNotice(*) {
    DisarmAll()
    ToolTip("All recruiter clients are disarmed. Close unfinished chat/copy input manually.")
    SetTimer(HideIdleTip, -3500)
}

ExitHelper(*) {
    DisarmAll()
    ExitApp()
}

ArmLabel() {
    global settings
    return "Ctrl+Alt+" settings.stepKey
}

IsForeverActive(*) {
    global reconfiguring, hotkeysReady
    return !reconfiguring && hotkeysReady && IsForeverWindow(WinActive("A"))
}

CanMarkStep(*) {
    return InArmedWindow() && !HasModifiers()
}

PauseActive(*) {
    PauseCycle(ActiveCycle())
}

DisarmActive(*) {
    state := ActiveCycle()
    ; Physical Escape still reaches WoW, but must not erase a stopped
    ; client's attempt count before its explicit reset/re-arm chord.
    if IsObject(state) && state.halted
        return
    Disarm(state)
}

IsForeverWindow(hwnd) {
    global foreverExe
    if !hwnd
        return false
    try return IsForeverPath(WinGetProcessPath("ahk_id " hwnd), foreverExe)
    catch
        return false
}

IsForeverPath(path, configuredPath := "") {
    if Type(path) != "String" || Type(configuredPath) != "String"
        return false
    normalized := StrLower(StrReplace(path, "/", "\"))
    if !RegExMatch(normalized, '^(?:[a-z]:\\|\\\\[^\\]+\\[^\\]+\\)(?:[^\\]+\\)*_forever_\\(?:wow|wowclassic)\.exe$')
        return false
    return configuredPath == "" || normalized == StrLower(StrReplace(configuredPath, "/", "\"))
}

InArmedWindow(*) {
    global reconfiguring, hotkeysReady
    return !reconfiguring && hotkeysReady && IsObject(ActiveCycle())
}

HasCycles(*) {
    global cycles, reconfiguring, hotkeysReady
    return !reconfiguring && hotkeysReady && cycles.Count > 0
}

ActiveCycle() {
    global cycles
    hwnd := WinActive("A")
    return cycles.Has(hwnd) ? cycles[hwnd] : 0
}

HasModifiers() {
    return GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P") || GetKeyState("Shift", "P")
        || GetKeyState("LWin", "P") || GetKeyState("RWin", "P")
}

OwnsCycle(state) {
    global cycles
    return IsObject(state) && cycles.Has(state.window) && cycles[state.window] == state
}

IsTrackedWindow(state) {
    try return WinGetPID("ahk_id " state.window) == state.pid
    catch
        return false
}

IsCurrent(state) {
    return OwnsCycle(state) && IsTrackedWindow(state) && WinActive("ahk_id " state.window)
}

CanSend(state) => IsCurrent(state) && !state.halted && !state.paused && !state.mousePaused && !HasModifiers() && (!MouseButtonsDown() || (state.busy && IsOwnedClickHold(state)))

ResetCommandPhase(state, keepReadyAt := false) {
    changed := state.step != 1 || state.copied != "" || state.commandKind != ""
        || state.recoverFocus || state.waitingStatus || (state.HasOwnProp("announcementCopy") && state.announcementCopy != "")
    state.step := 1
    state.copied := ""
    state.commandKind := ""
    state.announcementCopy := ""
    state.announcementId := ""
    state.announcementReadAt := 0
    state.recoverFocus := false
    state.waitingStatus := false
    state.restartPending := false
    if !keepReadyAt
        state.readyAt := 0
    return changed
}

ReconcileCycle(state) {
    if !OwnsCycle(state) || state.busy
        return false
    if state.halted
        return ClearHaltedPhase(state)
    if state.HasOwnProp("restartPending") && state.restartPending {
        ResetCommandPhase(state)
        return true
    }
    return ReconcileMouse(state)
}

ClearHaltedPhase(state) {
    if !OwnsCycle(state) || !state.halted || state.busy
        return false
    changed := ResetCommandPhase(state) || state.mousePaused || state.mouseReset || state.mouseUnsafe
    state.mousePaused := false
    state.mouseReset := false
    state.mouseUnsafe := false
    return changed
}

HaltCycle(state, reason) {
    global stepOwner
    if !OwnsCycle(state)
        return
    if IsObject(stepOwner) && stepOwner == state
        stepOwner := 0
    state.halted := true
    state.haltReason := reason
    state.paused := true
    CancelClickPress(state)
    ClearHaltedPhase(state)
    ShowStep(state)
}

MouseButtonsDown() {
    return GetKeyState("LButton", "P") || GetKeyState("RButton", "P")
}

PauseForMouse(state) {
    global stepOwner
    if !OwnsCycle(state)
        return
    if IsObject(stepOwner) && stepOwner == state
        stepOwner := 0
    state.mousePaused := true
    CancelClickPress(state)
    state.paused := true
    ; An input callback may still need its original step/kind to count a
    ; final Enter already injected. Reconcile only after that callback ends.
    if state.busy || state.step > 1 || state.copied != "" || state.recoverFocus
        state.mouseReset := true
}

InterruptForMouse(hotkey := "", *) {
    state := ActiveCycle()
    if !IsObject(state) || !IsCurrent(state)
        return
    PauseForMouse(state)
    ShowStep(state)
}

InterruptForAction(*) {
    state := ActiveCycle()
    if !IsObject(state) || !IsCurrent(state) || state.halted
        return
    if state.step != 1 || state.busy || state.recoverFocus {
        ; The native key passes through. The hook ignores this helper's own SendEvent.
        HaltCycle(state, "Recruit next was pressed separately during a helper cycle.")
    }
}

ReconcileMouse(state) {
    if !OwnsCycle(state)
        return false
    if state.halted
        return ClearHaltedPhase(state)
    if IsOwnedClickHold(state)
        return false
    if MouseButtonsDown() {
        if IsCurrent(state)
            PauseForMouse(state)
        return false
    }
    if state.busy || !state.mousePaused
        return false
    if state.mouseReset {
        ; Ordinary mouse input abandons this command. Releasing a mouse
        ; button sends nothing; a new physical step must prepare fresh input.
        ResetCommandPhase(state)
    }
    state.mousePaused := false
    state.paused := false
    state.mouseReset := false
    state.mouseUnsafe := false
    return true
}

RearmCycle(state) {
    if !OwnsCycle(state) || !state.halted || state.busy || !IsCurrent(state)
        return false
    ClearHaltedPhase(state)
    state.halted := false
    state.haltReason := ""
    state.paused := false
    state.lastStepAt := A_TickCount
    ShowStep(state)
    return true
}

ToggleCycle(*) {
    global cycles, stepOwner, stepHeld, settings
    static arming := false
    if arming
        return
    hwnd := WinActive("A")
    if !IsForeverWindow(hwnd)
        return
    armKey := settings.stepKey
    arming := true
    try {
        stepOwner := 0
        CancelClickPress()
        stepHeld := GetKeyState(armKey, "P")
        if cycles.Has(hwnd) {
            previous := cycles[hwnd]
            wasTracked := IsTrackedWindow(previous)
            if wasTracked && previous.halted {
                RearmCycle(previous)
                return
            }
            Disarm(previous)
            if wasTracked
                return
        }
        state := {
            window: hwnd, pid: WinGetPID("ahk_id " hwnd), step: 1,
            busy: false, copied: "", commandKind: "", paused: false, recoverFocus: false, waitingStatus: false,
            announcementCopy: "", announcementId: "", announcementReadAt: 0,
            announcementUsed: Map(), announcementOrder: [],
            mousePaused: false, mouseReset: false, mouseUnsafe: false,
            halted: false, haltReason: "",
            inviteAttempts: 0, lastStepAt: A_TickCount, readyAt: 0, restartPending: false, sendingStep: 0, foreground: true
        }
        cycles[hwnd] := state
        SetTimer(WatchFocus, 75)
        ShowStep(state)
    } catch as problem {
        if cycles.Has(hwnd)
            Disarm(cycles[hwnd])
        throw problem
    } finally {
        try {
            ; Keep this callback alive until the full physical chord is up.
            ; MaxThreadsPerHotkey and the guard reject held-key repeats and
            ; fast next-step taps while Control or Alt is still held, including
            ; after a Setup change creates a new hotkey variant.
            KeyWait(armKey)
            KeyWait("Control")
            KeyWait("Alt")
        } catch as problem {
            if cycles.Has(hwnd)
                Disarm(cycles[hwnd])
            throw problem
        } finally {
            arming := false
        }
    }
}

WatchFocus() {
    global cycles, stepOwner, stepHeld, settings
    if !IsObject(stepOwner) && !GetKeyState(settings.stepKey, "P")
        stepHeld := false
    ReconcileClickPress()
    closed := []
    for hwnd, state in cycles {
        if !IsTrackedWindow(state) {
            closed.Push(state)
        } else {
            phaseChanged := ReconcileCycle(state)
            active := WinActive("ahk_id " hwnd)
            returned := active && (!state.HasOwnProp("foreground") || !state.foreground)
            state.foreground := !!active
            if !active
                PauseCycle(state)
            else if state.halted {
                if !state.busy && (returned || phaseChanged || NeedsClickPanel(state))
                    ShowStep(state)
            } else if state.paused && !state.busy && !state.mousePaused && !MouseButtonsDown() && !GetKeyState("Alt", "P") {
                state.paused := false
                ShowStep(state)
            } else if phaseChanged && !state.busy && !state.paused {
                ShowStep(state)
            }
        }
    }
    for _, state in closed
        Disarm(state)
    if !InArmedWindow() {
        HideClickPanel()
        ToolTip()
    }
}

PauseCycle(state) {
    global stepOwner
    if !OwnsCycle(state)
        return
    if IsObject(stepOwner) && stepOwner == state
        stepOwner := 0
    CancelClickPress(state)
    if !state.halted && (state.step > 1 || state.recoverFocus) {
        sendingChat := state.HasOwnProp("sendingStep") && state.sendingStep >= 4
        finalSent := state.HasOwnProp("sendingStep") && state.sendingStep == 6
        if (state.step >= 5 || sendingChat) && !finalSent {
            HaltCycle(state, "WoW lost focus while chat input could be open.")
            return
        }
        if state.busy
            state.restartPending := true
        else
            ResetCommandPhase(state)
    }
    if !state.paused {
        state.paused := true
        if !InArmedWindow()
            ToolTip()
    }
}

IgnoreStep(*) {
    global stepOwner, stepHeld
    stepOwner := 0
    stepHeld := true
}

Disarm(state, reason := "") {
    global cycles, stepOwner
    if !OwnsCycle(state)
        return
    if IsObject(stepOwner) && stepOwner == state
        stepOwner := 0
    CancelClickPress(state)
    cycles.Delete(state.window)
    if !HasCycles()
        SetTimer(WatchFocus, 0)
    if !InArmedWindow() {
        HideClickPanel()
        ToolTip(reason)
        if reason != ""
            SetTimer(HideIdleTip, -3500)
    }
}

HideIdleTip() {
    if !InArmedWindow()
        ToolTip()
}

MarkStepDown(*) {
    global stepOwner, stepHeld
    if stepHeld
        return
    stepHeld := true
    state := ActiveCycle()
    if !IsObject(state) || !IsCurrent(state) || state.busy
        return
    ReconcileCycle(state)
    if state.halted {
        ShowStep(state)
        return
    }
    if state.mousePaused || MouseButtonsDown() {
        ShowStep(state)
        return
    }
    state.paused := false
    stepOwner := state
}

ReleaseStep(*) {
    global stepOwner, stepHeld
    state := stepOwner
    stepOwner := 0
    stepHeld := false
    if !IsObject(state)
        return
    RunStep(state)
}

RunStep(state) {
    ReconcileCycle(state)
    if !CanSend(state) || HasModifiers() || state.busy
        return

    state.lastStepAt := A_TickCount
    state.busy := true
    try Advance(state)
    catch {
        if OwnsCycle(state)
            HaltCycle(state, "Windows could not complete this input step.")
    } finally {
        state.busy := false
        ReconcileCycle(state)
    }
}

SendStepInput(state, keys) {
    if !CanSend(state)
        return false
    state.sendingStep := state.step
    try SendEvent(keys)
    finally state.sendingStep := 0
    state.readyAt := A_TickCount + 150
    if CanSend(state)
        return true
    if IsCurrent(state) && (state.mousePaused || MouseButtonsDown()) {
        PauseForMouse(state)
        ; The input was injected before the mouse interruption. Preserve
        ; its final-attempt accounting, then stop before advancing stages.
        return true
    }
    if OwnsCycle(state) {
        if state.step == 4 || state.step == 5 {
            HaltCycle(state, HasModifiers() ? "A modifier key interrupted chat input." : "WoW lost focus during chat input.")
        } else {
            state.restartPending := true
            state.paused := true
        }
    }
    ; The key was already injected. Retain final-attempt telemetry even if
    ; a callback retired this cycle; this never means an invite succeeded.
    return true
}

WaitForInput(state) {
    if !CanSend(state)
        return false
    if state.HasOwnProp("readyAt") && state.readyAt > A_TickCount
        Sleep(Min(150, state.readyAt - A_TickCount))
    return CanSend(state)
}

Advance(state) {
    global inviteMacroKey
    if Type(state.step) != "Integer" || state.step < 1 || state.step > 6 {
        HaltCycle(state, "The helper lost its place in the input sequence.")
        return
    }
    if !WaitForInput(state)
        return
    if state.commandKind == "announcement" {
        native := "", expired := false, id := ""
        kind := state.HasOwnProp("announcementCopy") ? CommandKind(state.announcementCopy, &native, &expired, &id) : ""
        expired := expired || !state.HasOwnProp("announcementReadAt") || A_TickCount < state.announcementReadAt
            || A_TickCount - state.announcementReadAt > 120000
        used := state.HasOwnProp("announcementUsed") && state.announcementUsed.Has(id)
        if expired || used {
            if state.step >= 5
                HaltCycle(state, "The announcement expired or was already finished while chat input could be open.")
            else {
                ResetCommandPhase(state)
                ShowStep(state, "The announcement was retired. The next tap requests a fresh action; no cleanup key was sent.")
            }
            return
        }
        if kind != "announcement" || native != state.copied || !state.HasOwnProp("announcementId") || id != state.announcementId {
            HaltCycle(state, "The owned announcement copy changed. No further input was sent.")
            return
        }
    }
    if state.recoverFocus && !state.waitingStatus {
        HaltCycle(state, "The current input focus could not be confirmed.")
        return
    }
    if state.recoverFocus {
        ; Only a fresh owned waiting marker authorizes this separate Escape.
        ; Unknown focus never uses Escape as an automatic recovery attempt.
        if !SendStepInput(state, "{Esc}")
            return
        ResetCommandPhase(state, true)
        ShowStep(state, "Escape sent. The next tap requests a fresh command.")
        return
    }

    switch state.step {
        case 1:
            if !SendStepInput(state, inviteMacroKey)
                return
        case 2:
            beforeCopy := ClipboardSequence()
            if !CanSend(state)
                return
            if !SendStepInput(state, "^c")
                return
            copyResult := ReadNewCommand(state, beforeCopy)
            if copyResult != "copied" {
                if !CanSend(state)
                    return
                switch copyResult {
                    case "timeout", "empty", "retired":
                        ResetCommandPhase(state)
                        ShowStep(state, copyResult == "retired"
                            ? "The announcement expired or was already finished. Tap again for a fresh action; nothing was pasted or sent."
                            : "No fresh copy yet. Tap again to request a fresh action. No command was pasted or sent.")
                    case "plain-announcement":
                        HaltCycle(state, "Copied a plain chat command. For helper ads, start with Recruit next and skip Manual copy.")
                    case "invalid-announcement":
                        HaltCycle(state, "The announcement copy could not be read. Use the matching Dev addon and start a fresh Recruit next step.")
                    case "invalid":
                        HaltCycle(state, "Copied text was not an invite, scan, reload, owned announcement or waiting status.")
                    case "waiting":
                        ResetCommandPhase(state, true)
                        state.recoverFocus := true
                        state.waitingStatus := true
                        ShowStep(state, "The addon is waiting. Finish this input step with Escape, then retry when ready.")
                }
                return
            }
        case 3, 4, 6:
            inviteAttempt := state.step == 6 && state.commandKind == "invite"
            if state.step == 6 && state.commandKind == "announcement" {
                ; Retire before the OS boundary: an uncertain final key may
                ; never reuse this token, and is not proof that an ad sent.
                state.announcementUsed[state.announcementId] := true
                state.announcementOrder.Push(state.announcementId)
                if state.announcementOrder.Length > 500
                    state.announcementUsed.Delete(state.announcementOrder.RemoveAt(1))
            }
            if !SendStepInput(state, "{Enter}")
                return
            if inviteAttempt
                state.inviteAttempts += 1
        case 5:
            if !PasteCommand(state) {
                if CanSend(state)
                    HaltCycle(state, "The paste step could not be verified.")
                return
            }
    }
    if !CanSend(state)
        return
    state.step := state.step == 6 ? 1 : state.step + 1
    if state.step == 1 {
        ResetCommandPhase(state, true)
    }
    ShowStep(state)
}

ClipboardSequence() => DllCall("User32\GetClipboardSequenceNumber", "UInt")

ReadClipboardSnapshot() {
    sequence := ClipboardSequence()
    try text := A_Clipboard
    catch
        return false
    return sequence == ClipboardSequence() ? {sequence: sequence, text: text} : false
}

CommandKind(text, &nativeCommand := "", &expired := false, &announcementId := "") {
    nativeCommand := "", expired := false, announcementId := ""
    if InStr(text, "DandyRecruiter announcement ") == 1 {
        ; Explicit Unicode15 format ranges match the addon even when the
        ; installed AHK regular-expression tables use an older Unicode set.
        formatPattern := "[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\x{AD}\x{600}-\x{605}\x{61C}\x{6DD}\x{70F}\x{890}-\x{891}\x{8E2}\x{180E}\x{200B}-\x{200F}\x{202A}-\x{202E}\x{2060}-\x{2064}\x{2066}-\x{206F}\x{FEFF}\x{FFF9}-\x{FFFB}\x{110BD}\x{110CD}\x{13430}-\x{1343F}\x{1BCA0}-\x{1BCA3}\x{1D173}-\x{1D17A}\x{E0001}\x{E0020}-\x{E007F}]"
        if StrPut(text, "UTF-8") - 1 > 384 || RegExMatch(text, formatPattern)
            return ""
        if !RegExMatch(text, '\ADandyRecruiter announcement v1:([1-9][0-9]{0,11}):([1-9][0-9]{0,11})\|(/([1-9][0-9]{0,9}|guild|say|yell) (.+))\z', &advert)
            return ""
        destination := advert[4], payload := advert[5]
        if RegExMatch(destination, "\A[0-9]+\z") && Integer(destination) > 2147483647
            return ""
        if StrPut(advert[3], "UTF-8") - 1 > 255 || StrPut(payload, "UTF-8") - 1 > 255
            || !RegExMatch(payload, "\S") || InStr(payload, "|") || RegExMatch(payload, "\A[\s\p{Zs}]*/")
            return ""
        try currentEpoch := DateDiff(A_NowUTC, "19700101000000", "Seconds")
        catch {
            expired := true
            return ""
        }
        if currentEpoch - Integer(advert[1]) > 120 || Integer(advert[1]) - currentEpoch > 30 {
            expired := true
            return ""
        }
        nativeCommand := advert[3]
        announcementId := advert[1] ":" advert[2]
        return "announcement"
    }
    if text == "/reload"
        return "reload"
    if StrLen(text) > 235 || RegExMatch(text, "[\x00-\x1F\x7F]")
        return ""
    if RegExMatch(text, "\A/ginvite [\p{L}][\p{L}\p{M}'’-]* [\p{L}][\p{L}\p{M}'’-]*\z")
        return "invite"
    if !RegExMatch(text, '\A/who ([1-9][0-9]{0,2})-([1-9][0-9]{0,2})(.*)\z', &scan)
        return ""
    if Integer(scan[1]) > Integer(scan[2]) || Integer(scan[2]) > 255
        return ""
    remaining := scan[3]
    seen := Map()
    while remaining != "" {
        if !RegExMatch(remaining, '\A ([\p{L}]+)-"([^"\r\n|/\\;]{1,100})"', &filter)
            return ""
        key := StrLower(filter[1])
        if seen.Has(key)
            return ""
        seen[key] := true
        remaining := SubStr(remaining, StrLen(filter[0]) + 1)
    }
    return "scan"
}

ReadNewCommand(state, beforeCopy) {
    deadline := A_TickCount + 600
    while A_TickCount < deadline {
        if !CanSend(state)
            return "interrupted"
        snapshot := ReadClipboardSnapshot()
        if IsObject(snapshot) && snapshot.sequence != beforeCopy {
            text := snapshot.text
            if snapshot.sequence == ClipboardSequence() && CanSend(state) {
                if text == "DandyRecruiter is waiting."
                    return "waiting"
                if text == ""
                    return "empty"
                native := "", expired := false, id := ""
                kind := CommandKind(text, &native, &expired, &id)
                if expired
                    return "retired"
                if kind == "" {
                    if InStr(text, "DandyRecruiter announcement ") == 1
                        return "invalid-announcement"
                    if RegExMatch(text, "i)\A/(?:[1-9][0-9]{0,9}|g|guild|s|say|y|yell) ")
                        return "plain-announcement"
                    return "invalid"
                }
                if kind == "announcement" {
                    if !state.HasOwnProp("announcementUsed") {
                        state.announcementUsed := Map()
                        state.announcementOrder := []
                    }
                    if state.announcementUsed.Has(id)
                        return "retired"
                    state.announcementCopy := text
                    state.announcementId := id
                    state.announcementReadAt := A_TickCount
                }
                state.copied := native != "" ? native : text
                state.commandKind := kind
                return "copied"
            }
        }
        Sleep(20)
    }
    return "timeout"
}

PasteCommand(state) {
    kind := CommandKind(state.copied)
    if state.commandKind == "announcement" {
        native := "", expired := false, id := ""
        ownedKind := state.HasOwnProp("announcementCopy") ? CommandKind(state.announcementCopy, &native, &expired, &id) : ""
        if ownedKind != "announcement" || expired || native != state.copied || !state.HasOwnProp("announcementId")
            || id != state.announcementId || !state.HasOwnProp("announcementUsed") || state.announcementUsed.Has(id)
            return false
        kind := "announcement"
    }
    if kind == "" || !(kind == state.commandKind)
        return false
    snapshot := ReadClipboardSnapshot()
    if !IsObject(snapshot)
        return false
    beforePaste := snapshot.sequence
    if snapshot.text == state.copied && beforePaste == ClipboardSequence()
        return SendStepInput(state, "^v")

    savedClipboard := ClipboardAll()
    if !CanSend(state) || beforePaste != ClipboardSequence()
        return false
    A_Clipboard := state.copied
    inviteSequence := ClipboardSequence()
    try {
        return inviteSequence == ClipboardSequence() && SendStepInput(state, "^v")
    } finally {
        ; Give WoW time to read the paste before restoring the user's clipboard.
        Sleep(150)
        current := ReadClipboardSnapshot()
        if IsObject(current) && current.sequence == inviteSequence && current.text == state.copied
            && inviteSequence == ClipboardSequence()
            A_Clipboard := savedClipboard
    }
}

ShowStep(state, note := "") {
    global settings
    if !IsCurrent(state)
        return
    if state.halted {
        PresentStep(state, "STOPPED: " state.haltReason "`nClose unfinished WoW chat/copy input yourself.`nRe-arm with " ArmLabel() " or the helper button.`nInvite attempts: " state.inviteAttempts "`nEscape only closes WoW input.")
        return
    }
    if state.mousePaused || (MouseButtonsDown() && !IsOwnedClickHold(state)) {
        PresentStep(state, "Release the held mouse buttons before tapping " settings.stepKey ".`nAn unfinished cycle restarts at Recruit next after release; no cleanup keys are sent.`nClose unfinished native input before starting again.`nInvite attempts: " state.inviteAttempts "`nEsc disarms")
        return
    }
    if !CanSend(state)
        return
    if state.recoverFocus {
        heading := state.waitingStatus ? "DandyRecruiter is waiting. Check the Inviter for the reason and countdown." : "No fresh command copied."
        action := state.waitingStatus
            ? "Tap " settings.stepKey " to finish the waiting step (Escape)."
            : "Recovery: tap " settings.stepKey " for Escape."
        PresentStep(state, heading "`n" action "`nThen tap again for Recruit next (" settings.actionKey ").`nInvite attempts: " state.inviteAttempts "`nEsc disarms")
        return
    }
    labels := [
        "Recruit next, scan or due announcement (" settings.actionKey ")",
        "Copy the highlighted invite, scan, reload or owned announcement",
        "Finish copying (panel stays open)",
        "Open WoW chat",
        "Paste the copied command",
        "Check the chat line, then send the reviewed command"
    ]
    if note != ""
        note .= "`n"
    PresentStep(state, settings.stepKey " " state.step "/6  " labels[state.step] "`nInvite attempts: " state.inviteAttempts "`n" note "Esc disarms")
}
