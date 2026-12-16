-- Interface language
-- A missing string falls back to English, and then to the key itself.
local M = {}

function M.t(key, args)
    local ok, s = pcall(Mod.lang.t, key, args)
    if ok and s then return s end
    return key
end

function M.current()
    local ok, code = pcall(Mod.lang.current)
    if ok and code then return code end
    return "en"
end

function M.onChange(fn)
    local ok, unsub = pcall(Mod.text.onLanguageChanged, fn)
    if ok then return unsub end
    return nil
end

return M
