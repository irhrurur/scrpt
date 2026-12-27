-- Asylum Life — one-line loader (Overdrive hub + Flinger)
-- Executor: Madium PC / Delta mobile. Both files stay pinned to this repo.
-- loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/irhrurur/scrpt@main/loader.lua"))()

local BASE = "https://raw.githubusercontent.com/irhrurur/scrpt/main/"
local FILES = { "asylum-overdrive.lua", "asylum-flinger.lua" }

for _, name in ipairs(FILES) do
    local url = BASE .. name .. "?t=" .. tostring(os.time())
    local ok, src = pcall(function()
        return game:HttpGet(url)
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
