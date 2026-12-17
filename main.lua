local i18n = Mod.require("i18n")

local MUSIC_DIR = Mod.dir .. "music/"
local SILENT_FILE = "silent.wav"
local MUTE_PREFIXES = { "/game/bacchus/audio/bgm/", "/game/bacchus/audio/me/" }
local AUDIO_EXT = { mp3 = true, ogg = true, wav = true, flac = true }
local PANEL_ROWS = 30
local VOLUME_KEY = "volume"
local VOLUME_DEFAULT = 80
local MAX_PRELOAD_SECONDS = 600

local state = {
    ready = false, -- init status
    tracks = {}, -- { name = "...", path = "..." }
    index = 0, -- index of the current or last track
    handle = nil, -- PndmAudio handle of the playing track
    preloaded = nil, -- { index = n, id = id } of the next track, already decoded
    muted = {}, -- replaced game sound targets
    warned = {}, -- targets already reported as failed to mute
    seen = {}, -- game music sounds found in the loaded list
    panel = nil,
    queue = nil, -- right panel with loaded tracks
    started = false, -- autoplay happened once
    paused = false, -- true while current track is paused
}

-- cuts long name
local function clip(s, max)
    local len = utf8.len(s)
    if len and len > max then
        return string.sub(s, 1, utf8.offset(s, max +1) -1) .. "..."
    end
    return s
end

local function stripExt(path)
    return (string.gsub(path, "%.[^%./]+$", ""))
end

-- Volume lives in the mod's settings (0..100). It is read on start and whenever it changes.
local function getVolume()
    local ok, v = pcall(function() return Mod.config.get(VOLUME_KEY) end)
    if not ok or type(v) ~= "number" then return VOLUME_DEFAULT end
    return math.max(0, math.min(100, v))
end

local function applyVolume(v)
    local ok, err = pcall(function() PndmAudio.setBusVolume("music", v / 100) end)
    if not ok then Mod.log.warn("could not set music volume: %s", tostring(err)) end
end

-- Lists playable files in music folder. Uses the Windows dir command, which is available in the game's Win64 environment.
local function scanTracks()
    local out = {}
    -- cmd's dir wants backslashes; the mod folder path may come with forward slashes
    local winDir = string.gsub(MUSIC_DIR, "/", "\\")
    local p = io.popen('dir /b /a-d "' .. winDir .. '" 2>nul')
    if not p then return nil, "could not list " .. MUSIC_DIR end
    for line in p:lines() do
        local name = string.gsub(line, "%s+$", "")
        local ext = string.lower(string.match(name, "%.([^%.]+)$") or "")
        if AUDIO_EXT[ext] then
            out[#out + 1] = { name = stripExt(name), path = MUSIC_DIR .. name }
        end
    end
    p:close()
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

local function init()
    -- Paths are logged so a wrong mod folder can be seen in the log at once.
    Mod.log("mod folder: %s, music folder: %s", tostring(Mod.dir), MUSIC_DIR)
    local probe = io.open(Mod.dir .. SILENT_FILE, "rb")
    if probe then probe:close(); Mod.log("silent.wav found") else Mod.log("silent.wav NOT found at %s", Mod.dir .. SILENT_FILE) end

    if type(PndmAudio) ~= "table" then
        return false, "native audio is not available (loader too old?)"
    end
    local ok, reason = PndmAudio.available()
    if not ok then return false, "no audio output: " .. tostring(reason) end
    local tracks, err = scanTracks()
    if not tracks then return false, err end
    if #tracks == 0 then return false, "no music files in Mods/MusicPlayer/music" end
    state.tracks = tracks
    applyVolume(getVolume())
    return true
end

-- Replaces the game's background music and jingles with a silent file. New sounds are caught by the periodic call.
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
        for _, prefix in ipairs(MUTE_PREFIXES) do
            if string.sub(lower, 1, #prefix) == prefix then
                local target = stripExt(full)
                if not state.seen[target] then
                    state.seen[target] = true
                    Mod.log("found game music sound %s", target)
                end
                if not state.muted[target] then
                    local h, err = Mod.audio.replace(target, SILENT_FILE)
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

local buildPanel, buildLeft, buildQueue -- defined below

-- Rebuilding from inside a button click confuses the loader's second panel, so the rebuild
-- is requested here and done by a timer a moment later (see the timers at the bottom).
-- "left" is the controls column, "queue" the track list; a volume change only needs "left".
local rebuild = { left = false, queue = false, show = false }
local function refreshPanel(scope)
    if not (state.panel and state.panel:isVisible()) then return end
    rebuild.left = true
    if scope ~= "left" then rebuild.queue = true end
end

local function durationOf(id)
    local ok, d = pcall(PndmAudio.duration, id)
    if ok and type(d) == "number" then return d end
    return 0
end

local function loadTrack(i)
    local t = state.tracks[i]
    if not t then return nil end
    local id, err = PndmAudio.load(t.path)
    if not id then Mod.log.warn("cannot read %s: %s", t.name, tostring(err)) end
    return id
end

local function stopMusic()
    if state.handle then PndmAudio.stop(state.handle) end
    state.handle = nil
    state.paused = false
end

local function nextIndex(i)
    if i >= #state.tracks then return 1 end
    return i + 1
end

-- Plays track i
local function playIndex(i, attempts)
    attempts = attempts or 0
    if #state.tracks == 0 or attempts >= #state.tracks then return false end
    local id
    if state.preloaded and state.preloaded.index == i then
        id = state.preloaded.id
    else
        id = loadTrack(i)
    end
    state.preloaded = nil
    if not id then return playIndex(nextIndex(i), attempts + 1) end

    stopMusic()
    local h, err = PndmAudio.play(id, { bus = "music", volume = 1 })
    if not h then
        Mod.log.warn("play failed: %s", tostring(err))
        return false
    end
    state.handle = h
    state.index = i

    -- decode the next track now, so the switch does not wait for the file
    if #state.tracks > 1 and durationOf(id) <= MAX_PRELOAD_SECONDS then
        local nxt = nextIndex(i)
        local pid = loadTrack(nxt)
        if pid then state.preloaded = { index = nxt, id = pid } end
    end
    Mod.ui.toast(i18n.t("toast.now_playing", { state.tracks[i].name }), 4)
    refreshPanel()
    return true
end

local function hasNativeFn(name)
    return type(PndmAudio) == "table" and type(PndmAudio[name]) == "function"
end

local function pauseMusic()
    if not state.handle or state.paused then return end
    if hasNativeFn("pause") then
        local ok, err = pcall(PndmAudio.pause, state.handle)
        if not ok then
            Mod.log.warn("pause failed: %s", tostring(err))
            return
        end
    else
        stopMusic()
    end
    state.paused = true
end

local function resumeMusic()
    if not state.paused then return end
    if state.handle and hasNativeFn("resume") then
        local ok, err = pcall(PndmAudio.resume, state.handle)
        if not ok then
            Mod.log.warn("resume failed: %s", tostring(err))
            return
        end
        state.paused = false
    else
        playIndex(state.index > 0 and state.index or 1)
    end
end

-- Runs every 0.5 
local function tickAdvance()
    if not state.ready or not state.handle or state.paused then return end
    local okP, playing = pcall(PndmAudio.isPlaying, state.handle)
    if okP and not playing then
        state.handle = nil
        playIndex(nextIndex(state.index))
    end
end

local function rescan()
    local tracks, err = scanTracks()
    if not tracks then
        Mod.ui.toast(err, 4)
        return
    end
    state.tracks = tracks
    if state.index > #tracks then state.index = 0 end
    Mod.ui.toast(i18n.t("toast.found", { #tracks }), 3)
    rebuild.left, rebuild.queue, rebuild.show = true, true, true
end

local function togglePlay()
    if state.paused then
        resumeMusic()
    elseif state.handle then
        pauseMusic()
    else
        playIndex(state.index > 0 and state.index or 1)
    end
    refreshPanel()
end

local function stopPlayback()
    stopMusic()
    refreshPanel()
end

local function nextTrack()
    playIndex(nextIndex(state.index))
    refreshPanel()
end

local function queueRows()
    local rows = {}
    for i, t in ipairs(state.tracks) do
        if i > PANEL_ROWS then
            rows[#rows + 1] = i18n.t("queue.more", { #state.tracks - PANEL_ROWS })
            break
        end
        local current = (i == state.index)
        local mark = current and ((state.handle and not state.paused) and "  >  " or "  ||  ") or "      "
        rows[#rows + 1] = mark .. i .. ".  " .. clip(t.name, 34)
    end
    return rows
end

buildLeft = function(visible)
    local was = state.panel and state.panel:isVisible()
    if state.panel then state.panel:destroy(); state.panel = nil end
 
    local p = Mod.ui.panel{ title = i18n.t("panel.title"), x = 40, y = 40, width = 460, height = 600, hidden = true }
 
    local current = state.index > 0 and state.tracks[state.index] or nil
    if state.paused and current then
        p:text(i18n.t("status.paused", { clip(current.name, 30) }))
    elseif state.handle and current then
        p:text(i18n.t("status.now_playing", { clip(current.name, 30) }))
    elseif current then
        p:text(i18n.t("status.stopped", { clip(current.name, 30) }))
    else
        p:text(i18n.t("status.nothing"))
    end
    p:text(i18n.t("status.loaded", { #state.tracks }))
 
    p:slider(i18n.t("slider.volume"), 0, 100, getVolume(), function(v)
        applyVolume(v)
        Mod.config.set(VOLUME_KEY, v)
    end, 5)
 
    local playing = state.handle or state.paused
    local playLabel = i18n.t("btn.play")
    if state.paused then playLabel = i18n.t("btn.resume") elseif state.handle then playLabel = i18n.t("btn.pause") end
    p:button(playLabel, togglePlay)
    if playing then p:button(i18n.t("btn.stop"), stopPlayback) end
    p:button(i18n.t("btn.next"), nextTrack)
    p:button(i18n.t("btn.rescan"), rescan)
 
    state.panel = p
    if visible or was then p:show() end
end
 
buildQueue = function(visible)
    local was = state.queue and state.queue:isVisible()
    if state.queue then state.queue:destroy(); state.queue = nil end
 
    local q = Mod.ui.panel{ title = i18n.t("queue.title"), x = 520, y = 40, width = 520, height = 600, hidden = true }
    q:text(i18n.t("queue.count", { #state.tracks }))
    for _, row in ipairs(queueRows()) do q:text(row) end
 
    state.queue = q
    if visible or was then q:show() end
end
 
buildPanel = function(visible)
    buildLeft(visible)
    buildQueue(visible)
end

-- Hotkeys are read from the mod's "key" settings. A key changed in the Mods menu applies after a game restart.
local function bindKey(settingKey, fn)
    local ok, h, err = pcall(Mod.keys.bind, settingKey, fn)
    if not ok then
        Mod.log.warn("hotkey %s not bound: %s", settingKey, tostring(h))
    elseif not h then
        Mod.log.warn("hotkey %s not bound: %s", settingKey, tostring(err))
    end
end

local function togglePanel()
    if not state.ready then
        Mod.ui.toast(i18n.t("toast.not_running"), 4)
        return
    end
    if not state.panel then buildPanel(false) end
    if state.panel:isVisible() then
        state.panel:hide()
        if state.queue then state.queue:hide() end
    else
        state.panel:show()
        if state.queue then state.queue:show() end
    end
end

local function changeVolume(delta)
    if not state.ready then return end
    local v = math.max(0, math.min(100, getVolume() + delta))
    applyVolume(v)
    Mod.config.set(VOLUME_KEY, v)
    Mod.ui.toast(i18n.t("toast.volume", { v }), 2)
    refreshPanel("left")
end

bindKey("panelKey", togglePanel)
bindKey("playKey", function()
    if not state.ready then return end
    togglePlay()
end)
bindKey("nextKey", function()
    if not state.ready then return end
    nextTrack()
end)
bindKey("volumeDownKey", function() changeVolume(-5) end)
bindKey("volumeUpKey", function() changeVolume(5) end)

-- Start only when init succeeded 
-- If not, the game's music is left alone
local okInit, reason = init()
if okInit then
    state.ready = true
    Mod.log("started: %d track(s) in music/, volume %d", #state.tracks, getVolume())
    -- which playback functions the loader offers (pause/resume are used only if present)
    local fns = {}
    if type(PndmAudio) == "table" then
        for k, v in pairs(PndmAudio) do
            if type(v) == "function" then fns[#fns + 1] = k end
        end
        table.sort(fns)
    end
    Mod.log("PndmAudio functions: %s", table.concat(fns, ", "))
    i18n.onChange(function() rebuild.left, rebuild.queue = true, true end)
    Mod.onConfigChanged(function(key, value)
        if key == VOLUME_KEY and type(value) == "number" then applyVolume(value) end
    end)
    -- new game sounds appear while the game runs: check every second at first, then every 5 seconds
    local muteTicks = 0
    Mod.timer.every(1000, function()
        muteTicks = muteTicks + 1
        if muteTicks <= 60 or muteTicks % 5 == 0 then muteGameMusic() end
    end)
    Mod.timer.every(500, function() tickAdvance() end)
    Mod.timer.every(100, function()
        if rebuild.left or rebuild.queue then
            local l, q, show = rebuild.left, rebuild.queue, rebuild.show
            rebuild.left, rebuild.queue, rebuild.show = false, false, false
            if l or not state.panel then buildLeft(show) end
            if q or not state.queue then buildQueue(show) end
        end
    end)
    Mod.onTitleScreen(function()
        if not state.started then
            state.started = true
            playIndex(1)
        end
    end)
else
    Mod.log.warn("not started, game music left as is: %s", tostring(reason))
end
