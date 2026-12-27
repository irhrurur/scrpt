-- Asylum Life — one-line loader (Overdrive hub + Flinger)
-- Executor: Madium PC / Delta mobile. Both files load from the commit pinned
-- in BASE below; bump BASE to the newest script commit when the hub changes.
-- loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/irhrurur/scrpt@<loader-sha>/loader.lua"))()

local BASE = "https://cdn.jsdelivr.net/gh/irhrurur/scrpt@2cef92c87623dd9fd03ba2980d1484f8da45daa2/"
local FILES = { "asylum-overdrive.lua", "asylum-flinger.lua" }

for _, name in ipairs(FILES) do
    local ok, src = pcall(function()
        return game:HttpGet(BASE .. name)
    end)
    if ok and type(src) == "string" and #src > 200 then
        local fn, compile_err = loadstring(src, "=" .. name)
        if fn then
            local ran, run_err = pcall(fn)
            if not ran then
                warn("[loader] " .. name .. " runtime: " .. tostring(run_err))
            else
                print("[loader] loaded " .. name)
            end
        else
            warn("[loader] " .. name .. " compile: " .. tostring(compile_err))
        end
    else
        warn("[loader] " .. name .. " download failed: " .. tostring(src))
    end
end
