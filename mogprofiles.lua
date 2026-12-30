addon.name = 'mogprofiles'
addon.author = 'AndreWesleyPS'
addon.version = '1.2'
addon.desc = 'Profiles with the settings of every add-on, for any character and any resolution.'

--[[
Mog Profiles

Keeps the settings of the add-ons that are open in one file, and puts them back for any character. When the game opens
on another resolution, the windows of the add-ons go to the same place of the new screen (layout.lua says what in each
file is a place or a size).

  L2 + R2 + Create (Back), or /profiles     the window (window.lua)
  /profiles save [name]        apply <name>        list        fit        undo        auto on|off

What is of each character stays with it: the missions, quests, pins and notes of the Journal, and the items.
The settings are taken from the files of the add-ons (store.lua), and an add-on closes and opens again to read its new
ones (work.lua). Nothing outside config\addons is read or written.
]]

require('common')
local ffi = require('ffi')
local imgui = require('imgui')
local store = require('store')
local layout = require('layout')
local work = require('work')
local window = require('window')

local STEADY = 5 -- seconds with the same character and the same resolution before anything is done by itself
local EVERY = 10 -- seconds between two looks at the files, to know how they are on this screen

local screen, since = nil, 0 -- the resolution, and since when
local char = nil
local checked = nil -- the character and the resolution already dealt with
local to_remember, remember_at = {}, 0

local function say(words)
    print('[Mog Profiles] ' .. words)
end

local function screen_name(one)
    return ('%dx%d'):format(one[1], one[2])
end

local function addons_of(profile)
    local names = {}

    for _, one in ipairs(profile.addons) do names[#names + 1] = one.name end
    return names
end

local function look_again()
    to_remember = {}
    if char == nil then return end
    for _, addon_name in ipairs(store.Loaded()) do to_remember[#to_remember + 1] = { addon_name } end
end

-- Keeps a file as the one of this screen, unless it is still waiting to be fitted to it.
local function remember(addon_name, file)
    local was = store.state.seen[store.Id(addon_name, file, char)]

    if was == nil or was == screen_name(screen) then return store.Remember(addon_name, file, char, screen_name(screen)) end
end

-- Doing it --------------------------------------------------------------------------------------------

-- Keeps what there is, starts, and says how it went. Returns why not, or nil.
-- `forget`: the backup being undone; it goes only when all of it is back. `bad`: what could not be worked out.
local function start(list, ids, reason, words, forget, bad)
    bad = bad or {}

    if #list == 0 then
        for _, one in ipairs(ids) do store.Remember(one[1], one[2], char, screen_name(screen)) end
        store.SaveState()
        if #bad > 0 then return 'These could not be changed: ' .. table.concat(bad, ', ') .. '.' end
        if forget then os.remove(forget) end
        return 'Everything is already like that.'
    end

    if not forget then
        local kept = store.Snapshot(reason, char, list, screen)

        if kept == nil or not store.Backup(kept) then
            return 'The settings of now could not be kept, so nothing was changed.'
        end
    end

    local who, where = char, screen_name(screen)

    work.Start(list, function(count, failed)
        local unwritten = {} -- not marked as on this screen, so that they are tried again

        for _, one in ipairs(list) do
            for _, file in ipairs(one.files) do
                if not file.done then unwritten[one.name .. '|' .. file.id] = true end
            end
        end
        for _, one in ipairs(ids) do
            if not unwritten[one[1] .. '|' .. one[2]] then store.Remember(one[1], one[2], who, where) end
        end
        store.SaveState()

        local result = words:format(count)

        for _, name in ipairs(bad) do failed[#failed + 1] = name end
        if #failed > 0 then result = result .. ' Without: ' .. table.concat(failed, ', ') .. '.' end
        if forget then
            if #failed == 0 then os.remove(forget) else result = result .. ' Undo is still there: try it again.' end
        end
        window.Say(result)
        say(result)
    end)
end

local function ready()
    if work.Busy() then return 'Still changing the settings.' end
    if char == nil or screen == nil then return 'Enter the game with a character first.' end
end

local function save(name, from)
    local why = ready()

    if why then return false, why end

    from = from or char
    if name == nil then
        -- Characters can share a name: the number of the character goes with it.
        local base, id = from:match('^(.-)_(%d+)$')
        local first, n = base and base .. ' ' .. id or from, 2

        name = first
        while store.Find(name) do
            name = first .. ' - ' .. n
            n = n + 1
        end
    else
        name = store.GoodName(name)
        if name == nil then return false, 'This name cannot be used.' end
    end

    local profile = store.Take(name, from, store.Loaded(), screen)

    if #profile.addons == 0 then return false, 'No settings were found.' end
    if from ~= char then
        -- The settings of who is not playing are of the screen where they were last used.
        for _, one in ipairs(profile.addons) do
            local was = store.ParseScreen(store.state.seen[store.Id(one.name, one.files[1].path, from)])

            if was then
                profile.width, profile.height = was[1], was[2]
                break
            end
        end
    end
    -- Saving over a profile keeps what it has of the add-ons that are not open now.
    local old = store.Find(name) and store.Load(name)

    if old then
        local open = {}

        for _, addon_name in ipairs(store.Loaded()) do open[addon_name:lower()] = true end
        for _, one in ipairs(old.addons) do
            if not open[one.name:lower()] then
                if old.width ~= profile.width or old.height ~= profile.height then
                    for _, file in ipairs(one.files) do
                        file.text = layout.Scale(one.name, file.text, { old.width, old.height },
                            { profile.width, profile.height }, store.state.sizes)
                    end
                end
                profile.addons[#profile.addons + 1] = one
            end
        end
    end
    if not store.Save(profile) then return false, 'It could not be saved.' end
    return true, name
end

local function apply(name, skip)
    local why = ready()

    if why then return why end

    local profile = store.Load(name)

    if profile == nil then return 'There is no profile ' .. tostring(name) .. ', or its file is broken.' end

    local list, ids, bad = work.FromProfile(profile, char, screen, store.state.sizes, skip or {})

    return start(list, ids, 'Before ' .. name, name .. ' is in use (%d add-ons changed).', nil, bad)
end

local function undo()
    local why = ready()

    if why then return why end

    local profile, path = store.LastBackup(char)

    if profile == nil then return 'Nothing to undo.' end

    local list, ids, bad = work.FromProfile(profile, char, screen, store.state.sizes, {})

    return start(list, ids, 'Undo', 'The settings are back (%d add-ons changed).', path, bad)
end

local function fit(by_itself)
    local why = ready()

    if why then return why end

    local list, ids = work.FromScreen(store.Loaded(), char, screen, store.state.sizes)

    if #ids == 0 then return 'Everything already fits this screen.' end
    if by_itself then
        window.Say('Fitting the windows to ' .. screen_name(screen) .. '.')
        if #list > 0 then say('Another resolution: fitting the windows to ' .. screen_name(screen) .. '.') end
    end
    return start(list, ids, 'Before ' .. screen_name(screen), 'The windows fit ' .. screen_name(screen) .. ' (%d add-ons changed). /profiles undo brings the old ones back.')
end

window.Init({
    save = save,
    apply = apply,
    undo = undo,
    fit = fit,
    screen = function() return screen end,
    last_backup = function() return char and store.LastBackup(char, true) end,
})

-- By itself ---------------------------------------------------------------------------------------------

local function look_at_screen(now)
    local size = imgui.GetIO().DisplaySize
    local w, h = math.floor(size.x or 0), math.floor(size.y or 0)

    if w < 640 or h < 400 then return end -- minimized, or opening
    if screen == nil or screen[1] ~= w or screen[2] ~= h then screen, since = { w, h }, now end
end

-- Standing still, and not in a fight or in a scene.
local function free_to_change()
    local ok, status = pcall(function()
        local game = AshitaCore:GetMemoryManager()

        return game:GetEntity():GetStatus(game:GetParty():GetMemberTargetIndex(0))
    end)

    return ok and status == 0
end

local changed = false -- something was remembered and the list of screens is not written yet

local waiting = false -- said once that something does not fit, with the option off

local function by_itself(now)
    if work.Busy() or screen == nil then return end

    if now - remember_at > 1 then
        remember_at = now

        local me = store.Me()

        if me ~= char then
            char, since, checked, to_remember, waiting = me, now, nil, {}, false
        end
    end
    if char == nil or now - since < STEADY then return end

    local here = char .. ' ' .. screen_name(screen)

    if checked == nil or checked.here ~= here then
        local other = false

        for _, addon_name in ipairs(store.Loaded()) do
            for _, file in ipairs(store.FilesOf(addon_name, char)) do
                local was = store.state.seen[store.Id(addon_name, file, char)]

                if was ~= nil and was ~= screen_name(screen) then other = true end
            end
        end

        if other then
            if store.state.auto then
                if not free_to_change() then
                    since = now - STEADY + 2 -- again in two seconds
                    return
                end
                fit(true)
            elseif not waiting then
                waiting = true
                say('The windows were last on another resolution. /profiles fit puts them in place.')
            end
        end
        checked = { here = here, at = now }
        if not other or store.state.auto then look_again() end
        return
    end

    -- One file a frame.
    if #to_remember > 0 then
        local one = table.remove(to_remember)

        if one[2] == nil then -- an add-on: its files, listed one add-on a frame
            for _, file in ipairs(store.FilesOf(one[1], char)) do to_remember[#to_remember + 1] = { one[1], file } end
        elseif remember(one[1], one[2]) then
            changed = true
        end
        if #to_remember == 0 and changed then
            store.SaveState()
            changed = false
        end
    elseif now - checked.at > EVERY then
        checked.at = now
        look_again()
    end
end

-- Events --------------------------------------------------------------------------------------------------

-- XIUI goes under this window, and the Journal and the jump leave the buttons to it.
local told_open, told_at = false, 0

local function tell(open, now)
    if open == told_open and (not open or now - told_at < 0.4) then return end

    told_open, told_at = open, now
    pcall(function()
        AshitaCore:GetPluginManager():RaiseEvent('ffxi_journal_open', open and '1' or '0', 1)
        AshitaCore:GetPluginManager():RaiseEvent('xiui_menu_open', open and '1' or '0', 1)
    end)
end

local function guarded(what, run)
    local said = false

    return function(...)
        local ok, why = pcall(run, ...)

        if ok then return why end
        if not said then
            said = true
            say(what .. ' stopped by an error: ' .. tostring(why))
        end
    end
end

local step = guarded('Changing the settings', work.Step)
local watch = guarded('Looking at the screen', by_itself)
local paint = guarded('The window', window.Draw)

ashita.events.register('load', 'mogprofiles_load', function()
    store.LoadState()
    since = os.clock()
end)

ashita.events.register('d3d_present', 'mogprofiles_present', function()
    local now = os.clock()

    look_at_screen(now)
    step()
    watch(now)
    paint()
    tell(window.visible[1], now)
end)

-- The last look, so that a window moved just before closing is not lost.
local function last_look()
    if work.Busy() or char == nil or screen == nil or checked == nil then return end
    for _, addon_name in ipairs(store.Loaded()) do
        for _, file in ipairs(store.FilesOf(addon_name, char)) do remember(addon_name, file) end
    end
    store.SaveState()
end

ashita.events.register('unload', 'mogprofiles_unload', function()
    pcall(last_look)
    work.Abandon()
    tell(false, os.clock())
end)

local left, right = false, false

ashita.events.register('xinput_state', 'mogprofiles_triggers', function(e)
    if e.state == nil then return end

    local pad = ffi.cast('uint8_t*', e.state)

    left, right = pad[6] > 30, pad[7] > 30
end)

ashita.events.register('xinput_button', 'mogprofiles_button', function(e)
    if window.OnButton(e, left, right) then e.blocked = true end
end)

ashita.events.register('command', 'mogprofiles_command', function(e)
    local args = e.command:args()

    if #args == 0 then return end

    local called = args[1]:lower()

    if called ~= '/profiles' and called ~= '/mogprofiles' then return end
    e.blocked = true

    local what = (args[2] or ''):lower()
    local name = table.concat(args, ' ', 3)

    if what == '' then
        window.Toggle()
    elseif what == 'save' then
        local ok, words = save(name ~= '' and name or nil)

        say(ok and words .. ' saved.' or words)
    elseif what == 'apply' and name ~= '' then
        say(apply(name) or 'Applying ' .. name .. '...')
    elseif what == 'list' then
        local names = {}

        store.Forget()
        for _, one in ipairs(store.Profiles()) do names[#names + 1] = ('%s (%dx%d)'):format(one.name, one.width, one.height) end
        say(#names > 0 and table.concat(names, ', ') or 'No profiles yet: /profiles save')
    elseif what == 'fit' then
        say(fit() or 'Fitting...')
    elseif what == 'undo' then
        say(undo() or 'Going back...')
    elseif what == 'auto' and (name == 'on' or name == 'off') then
        store.state.auto = name == 'on'
        store.SaveState()
        say('Fit the screen by itself: ' .. name .. '.')
    else
        say('/profiles   save [name]   apply <name>   list   fit   undo   auto on|off')
    end
end)
