-- KatssinnnHub loader: 1 link untuk semua game
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"

-- [PlaceId] = "path file script di repo"
local Games = {
    [110730550789828] = "example.lua",        -- game pertama
    [91296119701853] = "games/game2.lua",    -- game kedua (Fishing)
    [79389059854988] = "games/game3.lua",    -- My Anime Mine
    [76427490154192] = "games/game4.lua",   -- Lonely
    [84556640895285] = "games/game5.lua",   -- Deagle Arena
    [118517641508250] = "games/game11.lua", -- Soreya
    [113384248926706] = "games/game6.lua",   -- Harpoon a fish
    [97617452700163] = "games/game7.lua",   -- Anime Eyes
    [113742027864370] = "games/game8.lua",  -- Cut A Rock
    [134904927910814] = "games/game9.lua",  -- Fishing Slayer
    [96058414266541] = "games/game10.lua",  -- Mount Senandi
    [113515915341334] = "games/game14.lua",  -- Rod And Reef
    [136092481121389] = "games/game15.lua",   -- Mount Usai
    [90267473725422] = "games/game16.lua",  -- Mount Floresia
    [84314122599999] = "games/game17.lua",  -- Mount Nestapa
    [103394741086594] = "games/game18.lua", -- Ribeira Fishing
    [139764458455801] = "games/game11.lua", -- Senjaya
    [79724399792884] = "games/game19.lua", -- Mount Forgotten 
    [98269685962263] = "games/game25.lua",  -- Mount Nongs
    [121864768012064] = "games/game26.lua",  -- Fish It
    [137921740887571] = "games/game27.lua", -- Ugc
    [115696169858835] = "games/game28.lua",  -- Fishing Island
}    

local path = Games[game.PlaceId]

if not path then
    pcall(function()
        game:GetService("StarterGui"):SetCore("SendNotification", {
            Title = "KatssinnnHub",
            Text = "Game ini belum didukung (PlaceId " .. tostring(game.PlaceId) .. ")",
            Duration = 6,
        })
    end)
    warn("[KatssinnnHub] Game belum didukung, PlaceId: " .. tostring(game.PlaceId))
    return
end

local ok, err = pcall(function()
    loadstring(game:HttpGet(BASE .. path))()
end)

if not ok then
    warn("[KatssinnnHub] Gagal memuat script: " .. tostring(err))
end
