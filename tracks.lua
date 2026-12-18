return function(C)
    local T = {}
    local state = C.state

    -- Lists playable files in music/ with the Windows dir command.
    function T.scan()
        local out = {}
        -- cmd's dir wants backslashes
        local winDir = string.gsub(C.MUSIC_DIR, "/", "\\")
        local p = io.popen('dir /b /a-d "' .. winDir .. '" 2>nul')
        if not p then return nil, "could not list " .. C.MUSIC_DIR end
        for line in p:lines() do
            local name = string.gsub(line, "%s+$", "")
            local ext = string.lower(string.match(name, "%.([^%.]+)$") or "")
            if C.AUDIO_EXT[ext] then
                out[#out + 1] = { name = C.stripExt(name), path = C.MUSIC_DIR .. name, bad = false }
            end
        end
        p:close()
        table.sort(out, function(a, b) return a.name < b.name end)
        return out
    end

    function T.durationOf(id)
        local ok, d = pcall(PndmAudio.duration, id)
        if ok and type(d) == "number" then return d end
        return 0
    end

    -- Loads track i into the native player. A file that cannot be read is marked bad.
    function T.load(i)
        local t = state.tracks[i]
        if not t then return nil end
        local id, err = PndmAudio.load(t.path)
        if not id then
            t.bad = true
            Mod.log.warn("cannot read %s: %s", t.name, tostring(err))
        end
        return id
    end

    -- Next track: random (never the same one) with shuffle on, otherwise the next in order.
    function T.nextIndex(i)
        local n = #state.tracks
        if C.setting("shuffle", false) and n > 1 then
            local r = math.random(1, n - 1)
            if r >= i then r = r + 1 end
            return r
        end
        if i >= n then return 1 end
        return i + 1
    end

    function T.rescan()
        local tracks, err = T.scan()
        if not tracks then
            Mod.ui.toast(err, 4)
            return
        end
        state.tracks = tracks
        if state.index > #tracks then state.index = 0 end
        Mod.ui.toast(C.i18n.t("toast.found", { #tracks }), 3)
        C.rebuild.left, C.rebuild.queue, C.rebuild.show = true, true, true
    end

    return T
end
