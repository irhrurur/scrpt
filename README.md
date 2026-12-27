# Asylum Life scripts — Madium PC / Delta mobile

Place: `132352755769957`. Each script is standalone and passive on load.

## Load strings

One line, hub + flinger:

```lua
loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/irhrurur/scrpt@main/loader.lua"))()
```

Individually:

```lua
loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/irhrurur/scrpt@main/asylum-overdrive.lua"))()
loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/irhrurur/scrpt@main/asylum-flinger.lua"))()
loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/irhrurur/scrpt@main/asylum-speed.lua"))()
```

Swap `@main` for a commit SHA to pin a build (jsDelivr caches branch URLs, SHAs never change).

## Hub — asylum-overdrive.lua

ESP (boxes, health, names, distance, tracer, skeleton, NPCs, scavenger items), fullbright, anti-blur,
silent aim, kill aura (auto-swings the equipped tool through silent aim), hitbox expander,
walk speed, jump power, infinite jump, noclip, fly, invisibility (F7), auto scavenger, anti-AFK,
auto escape, server hop. Config saves to `asylum_overdrive_v3.json`.

## Flinger — asylum-flinger.lua

F3 arm/disarm, F4 hide/show panel, F5 self fling, F6 held-item gate (Glass Knife / knife / blade).
Stealth / Turbo / Rage profiles, players / self / all / NPC modes.

## Speed — asylum-speed.lua

F2 / RightShift cycle 16/24/32/48/64, chat `;speed N`, `;speed off`, `;speed mode ws|vel`.
