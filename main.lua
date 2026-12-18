local C = Mod.require("core")()
local T = Mod.require("tracks")(C)
local P = Mod.require("playback")(C, T)
local UI = Mod.require("panel")(C, P, T)
local state = C.state

local function init()
    -- Paths are logged so a wrong mod folder shows up in the log at once.
    Mod.log("mod folder: %s, music folder: %s", tostring(Mod.dir), C.MUSIC_DIR)
    local probe = io.open(Mod.dir .. C.SILENT_FILE, "rb")
    if probe then probe:close(); Mod.log("silent.wav found") else Mod.log("silent.wav NOT found at %s", Mod.dir .. C.SILENT_FILE) end

    if type(PndmAudio) ~= "table" then
        return false, "native audio is not available (loader too old?)"
    end
    local ok, reason = PndmAudio.available()
    if not ok then return false, "no audio output: " .. tostring(reason) end
    local tracks, err = T.scan()
    if not tracks then return false, err end
    if #tracks == 0 then return false, "no music files in Mods/MusicPlayer/music" end
    state.tracks = tracks
    C.applyVolume(C.getVolume())
    return true
end

-- Replaces the game's background music and jingles with a silent file
-- New sounds are caught by the periodic call.
local function muteGameMusic()
    local okL, list = pcall(function() return Mod.audio.list() end)
    if not okL or type(list) ~= "table" then
        if not state.warned.list then
            state.warned.list = true
            Mod.log.warn("Mod.audio.list failed: %s", tostring(list))
        end
        return
    end
    for _, full in ipairs(list) do
        local lower = string.lower(full)
        for _, prefix in ipairs(C.MUTE_PREFIXES) do
            if string.sub(lower, 1, #prefix) == prefix then
                local target = C.stripExt(full)
                if not state.seen[target] then
                    state.seen[target] = true
                    Mod.log("found game music sound %s", target)
                end
                if not state.muted[target] then
                    local h, err = Mod.audio.replace(target, C.SILENT_FILE)
                    if h then
                        state.muted[target] = true
                        Mod.log("muted game sound %s", target)
                    elseif not state.warned[target] then
                        state.warned[target] = true
                        Mod.log.warn("could not mute %s: %s", target, tostring(err))
                    end
                end
            end
        end
    end
end

local function changeVolume(delta)
    if not state.ready then return end
    local v = math.max(0, math.min(100, C.getVolume() + delta))
    C.applyVolume(v)
    Mod.config.set(C.VOLUME_KEY, v)
    Mod.ui.toast(C.i18n.t("toast.volume", { v }), 2)
    C.refreshPanel("left")
end

-- Hotkeys come from the mod's "key" settings
-- A key changed in the Mods menu applies after a game restart.
local function bindKey(settingKey, fn)
    local ok, h, err = pcall(Mod.keys.bind, settingKey, fn)
    if not ok then
        Mod.log.warn("hotkey %s not bound: %s", settingKey, tostring(h))
    elseif not h then
        Mod.log.warn("hotkey %s not bound: %s", settingKey, tostring(err))
    end
end

bindKey("panelKey", UI.togglePanel)
bindKey("playKey", function()
    if not state.ready then return end
    P.togglePlay()
end)
bindKey("nextKey", function()
    if not state.ready then return end
    P.nextTrack()
end)
bindKey("volumeDownKey", function() changeVolume(-5) end)
bindKey("volumeUpKey", function() changeVolume(5) end)

-- Start only when init succeeded
-- If not, the game's music is left alone.
local okInit, reason = init()
if okInit then
    state.ready = true
    Mod.log("started: %d track(s) in music/, volume %d", #state.tracks, C.getVolume())
    local fns = {}
    if type(PndmAudio) == "table" then
        for k, v in pairs(PndmAudio) do
            if type(v) == "function" then fns[#fns + 1] = k end
        end
        table.sort(fns)
    end
    Mod.log("PndmAudio functions: %s", table.concat(fns, ", "))
    C.i18n.onChange(function() C.rebuild.left, C.rebuild.queue = true, true end)
    Mod.onConfigChanged(function(key, value)
        if key == C.VOLUME_KEY and type(value) == "number" then C.applyVolume(value) end
    end)
    -- new game sounds appear while the game runs: check every second at first, then every 5 seconds
    local muteTicks = 0
    Mod.timer.every(1000, function()
        muteTicks = muteTicks + 1
        if muteTicks <= 60 or muteTicks % 5 == 0 then muteGameMusic() end
    end)
    Mod.timer.every(50, C.fadeTick)
    Mod.timer.every(500, P.tickAdvance)
    Mod.timer.every(100, UI.tick)
    Mod.onTitleScreen(function()
        if not state.started then
            state.started = true
            local start = 1
            local ok, last = pcall(Mod.data.get, "last", 1)
            if ok and type(last) == "number" and last >= 1 and last <= #state.tracks then start = last end
            P.playIndex(start)
        end
    end)
else
    Mod.log.warn("not started, game music left as is: %s", tostring(reason))
end
