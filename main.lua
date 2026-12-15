local MUSIC_DIR = Mod.dir .. "music/"
local SILENT_FILE = "silent.wav"
local MUTE_PREFIXES = { "/game/bacchus/audio/bgm/", "/game/bacchus/audio/me/" }
local AUDIO_EXT = { mp3 = true, ogg = true, wav = true, flac = true }
local PANEL_ROWS = 14
local VOLUME_KEY = "volume"
local VOLUME_DEFAULT = 80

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
    started = false, -- autoplay happened once
}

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
            out[#out + 1] = { name = name, path = MUSIC_DIR .. name }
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

local buildPanel  -- playback calls it to refresh the panel

-- Rebuilds the panel if it is open, so the status and the queue show the track that is playing now.
local function refreshPanel()
    if state.panel and state.panel:isVisible() then buildPanel(true) end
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
    if #state.tracks > 1 then
        local nxt = nextIndex(i)
        local pid = loadTrack(nxt)
        if pid then state.preloaded = { index = nxt, id = pid } end
    end
    Mod.ui.toast("Now playing: " .. state.tracks[i].name, 4)
    refreshPanel()
    return true
end

-- Runs every 0.5 
local function tickAdvance()
    if not state.ready or not state.handle then return end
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
    Mod.ui.toast("Found " .. #tracks .. " track(s)", 3)
    buildPanel(true)
end

local function togglePlay()
    if state.handle then
        stopMusic()
    else
        playIndex(state.index > 0 and state.index or 1)
    end
    buildPanel(true)
end

local function nextTrack()
    playIndex(nextIndex(state.index))
    buildPanel(true)
end

local function queueRows()
    local rows = {}
    for i, t in ipairs(state.tracks) do
        if i > PANEL_ROWS then
            rows[#rows + 1] = "      ... and " .. (#state.tracks - PANEL_ROWS) .. " more"
            break
        end
        local current = (i == state.index)
        local mark = current and (state.handle and "  >  " or "  ||  ") or "      "
        rows[#rows + 1] = mark .. i .. ".  " .. t.name
    end
    return rows
end

buildPanel = function(visible)
    local wasVisible = state.panel and state.panel:isVisible()
    if state.panel then
        state.panel:destroy()
        state.panel = nil
    end
    local p = Mod.ui.panel{ title = "Music Player", x = 40, y = 40, width = 640, height = 600, hidden = true }

    -- now playing
    local current = state.index > 0 and state.tracks[state.index] or nil
    if state.handle and current then
        p:text("Now playing:  " .. current.name)
    elseif current then
        p:text("Stopped.  Last track:  " .. current.name)
    else
        p:text("Nothing playing yet.")
    end
    p:text(#state.tracks .. " track(s) in the music folder.   Press F7 to hide this panel.")

    -- volume (also changes the mod setting, so it is kept after restart)
    p:slider("Music volume", 0, 100, getVolume(), function(v)
        applyVolume(v)
        Mod.config.set(VOLUME_KEY, v)
    end, 5)

    -- queue
    p:text("Queue")
    for _, row in ipairs(queueRows()) do p:text(row) end

    -- controls
    p:button(state.handle and "Stop" or "Play", togglePlay)
    p:button("Next track", nextTrack)
    p:button("Rescan folder", rescan)

    state.panel = p
    if visible or wasVisible then p:show() end
end

Mod.keys.bind("F7", function()
    if not state.ready then
        Mod.ui.toast("Music Player is not running", 4)
        return
    end
    if not state.panel then buildPanel(false) end
    if state.panel:isVisible() then state.panel:hide() else state.panel:show() end
end)

-- Start only when init succeeded 
-- If not, the game's music is left alone
local okInit, reason = init()
if okInit then
    state.ready = true
    Mod.log("started: %d track(s) in music/, volume %d", #state.tracks, getVolume())
    Mod.onConfigChanged(function(key, value)
        if key == VOLUME_KEY and type(value) == "number" then applyVolume(value) end
    end)
    Mod.timer.every(1000, function() muteGameMusic() end)
    Mod.timer.every(500, function() tickAdvance() end)
    Mod.onTitleScreen(function()
        if not state.started then
            state.started = true
            playIndex(1)
        end
    end)
else
    Mod.log.warn("not started, game music left as is: %s", tostring(reason))
end
