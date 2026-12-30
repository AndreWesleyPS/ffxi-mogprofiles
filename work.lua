--[[
Mog Profiles: putting settings in their place.

An addon keeps its settings in memory and writes them when it closes, so each one that changes is closed, gets its
files, and opens again, one after the other. An addon whose settings are already the same is not touched.
]]

local layout = require('layout')
local store = require('store')

local M = {}

local WAIT_CLOSE, WAIT_OPEN = 6, 12

-- Said again after the addon opens, when the script of the game says it too.
local AFTER = { ['hideparty-xi'] = '/hideparty hide' }

local plan, at, total, step, since, finish = nil, 0, 0, nil, 0, nil
local failed = {}

local function run(command)
    AshitaCore:GetChatManager():QueueCommand(1, command)
end

local function loaded(name)
    return AddonManager:IsLoaded(name) == true
end

function M.Busy()
    return plan ~= nil
end

-- The addon being changed, which one it is and how many there are.
function M.Progress()
    if plan == nil then return nil end
    return plan[at] and plan[at].name or '', math.min(at, total), total
end

local function add(list, addon_name, file, path, text)
    local last = list[#list]

    if last == nil or last.name ~= addon_name then
        last = { name = addon_name, files = {} }
        list[#list + 1] = last
    end
    last.files[#last.files + 1] = { addon = addon_name, id = file, file = file:gsub('^@/', ''), path = path, text = text }
end

-- What has to change for `char` to have the settings of `profile` on this screen. Also the ids of every file of it,
-- and the addons with a file that could not be worked out.
function M.FromProfile(profile, char, screen, sizes, skip)
    local list, ids, bad = {}, {}, {}
    local from = { profile.width, profile.height }
    local other = from[1] ~= screen[1] or from[2] ~= screen[2]

    for _, one in ipairs(profile.addons) do
        if not skip[one.name:lower()] and store.Installed(one.name) then
            for _, file in ipairs(one.files) do
                local path = store.Place(one.name, file.path, char)

                if path ~= nil then
                    local now = store.Read(path)
                    local text = other and layout.Scale(one.name, file.text, from, screen, sizes) or file.text

                    text = layout.Keep(one.name, file.path:gsub('^@/', ''), text, now)
                    if text ~= nil then
                        ids[#ids + 1] = { one.name, file.path }
                        if not layout.Same(text, now) then add(list, one.name, file.path, path, text) end
                    else
                        bad[#bad + 1] = one.name
                    end
                end
            end
        end
    end
    return list, ids, bad
end

-- What has to change because the files were last on another screen.
function M.FromScreen(addons, char, screen, sizes)
    local list, ids = {}, {}
    local here = ('%dx%d'):format(screen[1], screen[2])

    for _, addon_name in ipairs(addons) do
        for _, file in ipairs(store.FilesOf(addon_name, char)) do
            local id = store.Id(addon_name, file, char)
            local was = store.state.seen[id]
            local from = was ~= nil and was ~= here and store.ParseScreen(was) or nil

            if from ~= nil then
                local path = store.Place(addon_name, file, char)
                local now = store.Read(path)
                local before, there = store.Layout(id, was), store.Layout(id, here)

                if now ~= nil then
                    local text = layout.Scale(
                        addon_name, now, from, screen, sizes,
                        before and layout.Values(addon_name, before), there and layout.Values(addon_name, there)
                    )

                    ids[#ids + 1] = { addon_name, file }
                    if not layout.Same(text, now) then add(list, addon_name, file, path, text) end
                end
            end
        end
    end
    return list, ids
end

local function script_says(command)
    for _, name in ipairs({ 'xiforever.txt', 'default.txt' }) do
        local text = store.Read(AshitaCore:GetInstallPath() .. '\\scripts\\' .. name)

        if text ~= nil then return ('\n' .. text):find('\n' .. command, 1, true) ~= nil end
    end
    return false
end

-- done(count, failed) is called when the last one is open again.
function M.Start(list, done)
    if plan ~= nil then return false end

    plan, at, total, step, finish, failed = list, 0, #list, 'next', done, {}
    return true
end

-- A settings file that was Lua has to go on being Lua.
local function broken(path, now, text)
    return path:find('%.lua$') ~= nil and now ~= nil and loadstring(now) ~= nil and loadstring(text) == nil
end

local function put(files)
    for _, file in ipairs(files) do
        -- What is of the character is taken again now: the addon has just written it.
        local now = store.Read(file.path)
        local text = layout.Keep(file.addon, file.file, layout.Strip(file.addon, file.file, file.text), now)

        if text == nil or broken(file.path, now, text) or not store.Write(file.path, text) then return false end
        file.done = true
    end
    return true
end

-- Once a frame.
function M.Step()
    if plan == nil then return end

    local now = os.clock()

    if step == 'next' then
        at = at + 1

        local one = plan[at]

        if one == nil then
            local done, bad, count = finish, failed, total

            plan, finish = nil, nil
            if done then done(count - #bad, bad) end
            return
        end

        one.was = loaded(one.name)
        since = now
        if one.was then
            run('/addon unload ' .. one.name)
            step = 'closing'
        else
            if not put(one.files) then failed[#failed + 1] = one.name end
        end
        return
    end

    local one = plan[at]

    if step == 'closing' then
        if loaded(one.name) then
            -- Still open: writing now would be useless, it writes its own when it closes.
            if now - since > WAIT_CLOSE then
                failed[#failed + 1] = one.name
                step = 'next'
            end
            return
        end
        if now - since < 0.15 then return end

        if not put(one.files) then failed[#failed + 1] = one.name end
        run('/addon load ' .. one.name)
        step, since = 'opening', now
        return
    end

    if step == 'opening' then
        if not loaded(one.name) then
            if now - since > WAIT_OPEN then
                failed[#failed + 1] = one.name
                step = 'next'
            end
            return
        end
        if now - since < 0.25 then return end

        local after = AFTER[one.name:lower()]

        if after ~= nil and script_says(after) then run(after) end
        step = 'next'
    end
end

-- This addon is closing in the middle: the one it had closed opens again.
function M.Abandon()
    if plan == nil then return end

    local one = plan[at]

    if one ~= nil and one.was and (step == 'closing' or (step == 'opening' and not loaded(one.name))) then
        run('/addon load ' .. one.name)
    end
    plan = nil
end

return M
