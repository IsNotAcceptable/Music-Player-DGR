-- Shared state and helpers for the music player modules.
return function()
    local C = {}

    C.MUSIC_DIR = Mod.dir .. "music/"
    C.SILENT_FILE = "silent.wav"
    C.MUTE_PREFIXES = { "/game/bacchus/audio/bgm/", "/game/bacchus/audio/me/" }
    C.AUDIO_EXT = { mp3 = true, ogg = true, wav = true, flac = true }
    C.PANEL_ROWS = 26
    C.VOLUME_KEY = "volume"
    C.VOLUME_DEFAULT = 80
    C.MAX_PRELOAD_SECONDS = 600
    C.FADE_STEP_MS = 50
    C.i18n = Mod.require("i18n")

    C.state = {
        ready = false, -- init succeeded
        tracks = {}, -- { name, path, bad }, sorted by name
        index = 0, -- current or last track
        handle = nil, -- PndmAudio handle of the playing track
        preloaded = nil, -- { index, id } of the next track, already decoded
        muted = {}, -- game sound targets already replaced
        warned = {}, -- targets already reported as failed
        seen = {}, -- game music sounds found in the list
        panel = nil, -- left column: status and controls
        queue = nil, -- right column: track list
        started = false, -- autoplay happened once
        paused = false, -- the current track is paused (handle is kept)
        fading = false, -- a fade-out before pausing is running
        elapsed = 0, -- seconds the current track has played (pauses do not count)
        dur = 0, -- length of the current track in seconds, 0 = unknown
    }

    -- Panel rebuild requests. The panel module performs them on a timer, never inside a click.
    C.rebuild = { left = false, queue = false, show = false }

    -- Cuts a long name to `max` characters so one panel row stays on one line.
    function C.clip(s, max)
        local len = utf8.len(s)
        if len and len > max then
            return string.sub(s, 1, utf8.offset(s, max + 1) - 1) .. "..."
        end
        return s
    end

    function C.stripExt(path)
        return (string.gsub(path, "%.[^%./]+$", ""))
    end

    -- mm:ss for the progress line
    function C.fmtTime(sec)
        local s = math.floor((sec or 0) + 0.5)
        return string.format("%d:%02d", math.floor(s / 60), s % 60)
    end

    -- A setting from the mod's config, or the default when it is missing or unreadable.
    function C.setting(key, default)
        local ok, v = pcall(function() return Mod.config.get(key) end)
        if ok and v ~= nil then return v end
        return default
    end

    -- Repeat and shuffle live in state
    -- even if reading the setting back does not return it
    function C.repeatMode()
        if C.state.repeatMode == nil then C.state.repeatMode = C.setting("repeat", "all") end
        return C.state.repeatMode
    end

    function C.shuffleOn()
        if C.state.shuffle == nil then C.state.shuffle = C.setting("shuffle", false) == true end
        return C.state.shuffle
    end

    -- Writes a mod setting and logs the result, so a failed save shows up in the log.
    function C.saveSetting(key, value)
        local ok, a, b = pcall(Mod.config.set, key, value)
        Mod.log("setting %s = %s (ok=%s, result=%s, err=%s)", key, tostring(value), tostring(ok), tostring(a), tostring(b))
    end    

    function C.getVolume()
        local v = C.setting(C.VOLUME_KEY, C.VOLUME_DEFAULT)
        if type(v) ~= "number" then return C.VOLUME_DEFAULT end
        return math.max(0, math.min(100, v))
    end

    -- Level of the music bus (0..2). pcall: a missing audio device must not stop the game.
    function C.setBus(level)
        local ok, err = pcall(PndmAudio.setBusVolume, "music", math.max(0, math.min(2, level)))
        if not ok then Mod.log.warn("could not set music volume: %s", tostring(err)) end
    end

    function C.targetLevel()
        return C.getVolume() / 100
    end

    local fade = nil

    function C.cancelFade()
        if fade then
            local cb = fade.onDone
            fade = nil
            if cb then cb() end
        end
    end

    function C.startFade(from, to, ms, onDone)
        C.cancelFade()
        fade = { from = from, to = to, steps = math.max(1, math.floor(ms / C.FADE_STEP_MS)), i = 0, onDone = onDone }
    end

    function C.fadeTick()
        if not fade then return end
        fade.i = fade.i + 1
        local t = math.min(1, fade.i / fade.steps)
        C.setBus(fade.from + (fade.to - fade.from) * t)
        if fade.i >= fade.steps then
            local cb = fade.onDone
            fade = nil
            if cb then cb() end
        end
    end

    function C.applyVolume(v)
        C.cancelFade()
        C.setBus(v / 100)
    end

    -- A banner at the top of the screen
    function C.announce(text)
        local ok = pcall(Mod.ui.banner, { title = C.i18n.t("panel.title"), text = text, seconds = 4 })
        if not ok then Mod.ui.toast(text, 4) end
    end

    -- Asks the panel module to rebuild
  -- Only when the panel is open
    function C.refreshPanel(scope)
        if not (C.state.panel and C.state.panel:isVisible()) then return end
        C.rebuild.left = true
        if scope ~= "left" then C.rebuild.queue = true end
    end

    return C
end
