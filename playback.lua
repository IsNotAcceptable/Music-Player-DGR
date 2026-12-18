return function(C, T)
    local P = {}
    local state = C.state

    local function hasNativeFn(name)
        return type(PndmAudio) == "table" and type(PndmAudio[name]) == "function"
    end

    local function stopMusic()
        if state.handle then PndmAudio.stop(state.handle) end
        state.handle = nil
        state.paused = false
    end
    P.stopMusic = stopMusic

    -- Plays track i
    local function playIndex(i, attempts)
        attempts = attempts or 0
        if #state.tracks == 0 or attempts >= #state.tracks then return false end
        local id
        if state.preloaded and state.preloaded.index == i then
            id = state.preloaded.id
        else
            id = T.load(i)
        end
        state.preloaded = nil
        if not id then return playIndex(T.nextIndex(i), attempts + 1) end

        stopMusic()
        local h, err = PndmAudio.play(id, { bus = "music", volume = 1 })
        if not h then
            Mod.log.warn("play failed: %s", tostring(err))
            return false
        end
        state.handle = h
        state.index = i
        state.elapsed = 0
        state.dur = T.durationOf(id)

        C.setBus(0)
        C.startFade(0, C.targetLevel(), 400)

        -- decode the next track now so the switch does not wait for the file.
        -- Not for long tracks, not in shuffle mode (the next track is not known in advance).
        if #state.tracks > 1 and not C.setting("shuffle", false) and state.dur <= C.MAX_PRELOAD_SECONDS then
            local nxt = T.nextIndex(i)
            local pid = T.load(nxt)
            if pid then state.preloaded = { index = nxt, id = pid } end
        end

        pcall(Mod.data.set, "last", i)
        C.announce(C.i18n.t("toast.now_playing", { C.clip(state.tracks[i].name, 40) }))
        C.refreshPanel()
        return true
    end
    P.playIndex = playIndex

    -- Pause fades out, then uses the loader's pause when it exists. Without it, stopMusic is used
    -- and a resume starts the track again from the beginning.
    function P.pauseMusic()
        if not state.handle or state.paused or state.fading then return end
        local h = state.handle
        local target = C.targetLevel()
        local function finish()
            state.fading = false
            if state.handle ~= h then return end  -- the track changed during the fade
            if hasNativeFn("pause") then
                local ok, err = pcall(PndmAudio.pause, h)
                if not ok then
                    Mod.log.warn("pause failed: %s", tostring(err))
                    C.setBus(target)
                    return
                end
            else
                stopMusic()
            end
            state.paused = true
            C.setBus(target)
            C.refreshPanel()
        end
        state.fading = true
        C.startFade(target, 0, 250, finish)
    end

    function P.resumeMusic()
        if not state.paused then return end
        if state.handle and hasNativeFn("resume") then
            local ok, err = pcall(PndmAudio.resume, state.handle)
            if not ok then
                Mod.log.warn("resume failed: %s", tostring(err))
                return
            end
            state.paused = false
            C.setBus(0)
            C.startFade(0, C.targetLevel(), 300)
        else
            playIndex(state.index > 0 and state.index or 1)
        end
    end

    -- Runs every 0.5 s
    function P.tickAdvance()
        if not state.ready or not state.handle or state.paused or state.fading then return end
        state.elapsed = state.elapsed + 0.5
        local okP, playing = pcall(PndmAudio.isPlaying, state.handle)
        if okP and not playing then
            state.handle = nil
            local mode = C.setting("repeat", "all")
            if mode == "one" then
                playIndex(state.index)
            elseif mode == "off" and state.index >= #state.tracks then
                stopMusic()
                C.refreshPanel()
            else
                playIndex(T.nextIndex(state.index))
            end
        end
    end

    -- starts when stopped, pauses while playing, resumes when paused.
    function P.togglePlay()
        if state.paused then
            P.resumeMusic()
        elseif state.handle then
            P.pauseMusic()
        else
            playIndex(state.index > 0 and state.index or 1)
        end
        C.refreshPanel()
    end

    function P.stopPlayback()
        stopMusic()
        C.refreshPanel()
    end

    function P.nextTrack()
        playIndex(T.nextIndex(state.index))
        C.refreshPanel()
    end

    return P
end
