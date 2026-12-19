return function(C, P, T)
    local UI = {}
    local state = C.state
    local i18n = C.i18n

    local function queueRows()
        local rows = {}
        for i, t in ipairs(state.tracks) do
            if i > C.PANEL_ROWS then
                rows[#rows + 1] = i18n.t("queue.more", { #state.tracks - C.PANEL_ROWS })
                break
            end
            local current = (i == state.index)
            local mark = current and ((state.handle and not state.paused) and "  >  " or "  ||  ") or "      "
            local name = C.clip(t.name, 34)
            if t.bad then name = name .. "  (!)" end
            rows[#rows + 1] = mark .. i .. ".  " .. name
        end
        return rows
    end

    local function buildLeft(visible)
        local was = state.panel and state.panel:isVisible()
        if state.panel then state.panel:destroy(); state.panel = nil end

        local p = Mod.ui.panel{ title = i18n.t("panel.title"), x = 40, y = 40, width = 460, height = 600, hidden = true }

        local current = state.index > 0 and state.tracks[state.index] or nil
        if state.paused and current then
            p:text(i18n.t("status.paused", { C.clip(current.name, 30) }))
        elseif state.handle and current then
            p:text(i18n.t("status.now_playing", { C.clip(current.name, 30) }))
        elseif current then
            p:text(i18n.t("status.stopped", { C.clip(current.name, 30) }))
        else
            p:text(i18n.t("status.nothing"))
        end
        if current and state.dur > 0 then
            p:text(i18n.t("status.time", { C.fmtTime(state.elapsed), C.fmtTime(state.dur) }))
        end
        p:text(i18n.t("status.loaded", { #state.tracks }))

        p:slider(i18n.t("slider.volume"), 0, 100, C.getVolume(), function(v)
            C.applyVolume(v)
            Mod.config.set(C.VOLUME_KEY, v)
        end, 5)

        local playing = state.handle or state.paused
        local playLabel = i18n.t("btn.play")
        if state.paused then playLabel = i18n.t("btn.resume") elseif state.handle then playLabel = i18n.t("btn.pause") end
        p:button(playLabel, P.togglePlay)
        if playing then p:button(i18n.t("btn.stop"), P.stopPlayback) end
        p:button(i18n.t("btn.next"), P.nextTrack)

        p:button(i18n.t("btn.rescan"), T.rescan)

        state.panel = p
        if visible or was then p:show() end
    end

    local function buildQueue(visible)
        local was = state.queue and state.queue:isVisible()
        if state.queue then state.queue:destroy(); state.queue = nil end

        local q = Mod.ui.panel{ title = i18n.t("queue.title"), x = 520, y = 40, width = 520, height = 600, hidden = true }
        -- repeat and shuffle: at the top of the queue column, the state is kept in C (see core.lua)
        local repeatMode = C.repeatMode()
        q:button(i18n.t("btn.repeat", { i18n.t("repeat." .. repeatMode) }), function()
            local nextMode = (repeatMode == "all") and "one" or ((repeatMode == "one") and "off" or "all")
            C.state.repeatMode = nextMode
            C.saveSetting("repeat", nextMode)
            C.refreshPanel("queue")
        end)
        local shuffleOn = C.shuffleOn()
        q:button(i18n.t("btn.shuffle", { i18n.t(shuffleOn and "onoff.on" or "onoff.off") }), function()
            C.state.shuffle = not shuffleOn
            C.saveSetting("shuffle", C.state.shuffle)
            C.refreshPanel("queue")
        end)
        q:text(i18n.t("queue.count", { #state.tracks }))
        for _, row in ipairs(queueRows()) do q:text(row) end

        state.queue = q
        if visible or was then q:show() end
    end

    local function buildPanel(visible)
        buildLeft(visible)
        buildQueue(visible)
    end

    function UI.togglePanel()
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

    function UI.tick()
        local r = C.rebuild
        if r.left or r.queue then
            local l, q, show = r.left, r.queue, r.show
            r.left, r.queue, r.show = false, false, false
            if l or not state.panel then buildLeft(show) end
            if q or not state.queue then buildQueue(show) end
        end
    end

    return UI
end
