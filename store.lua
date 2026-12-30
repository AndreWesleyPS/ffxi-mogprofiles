--[[
Mog Profiles: the files.

  config\addons\<addon>\<Name_id>\...   the settings of a character (written '@/settings.lua' in a profile)
  config\addons\<addon>\...             settings shared by every character (only the ones listed in SHARED)
  config\addons\mogprofiles\
      profiles\<name>.lua               the profiles, one file each: copy it to take a profile to another computer
      backups\<date>.lua                what was there before the last changes, the same kind of file
      layouts\<width>x<height>\...      the settings as they were on each screen
      state.lua                         the options, and the screen each file was last on
]]

local layout = require('layout')

local M = {}

local ROOT = AshitaCore:GetInstallPath():gsub('[\\/]+$', '') .. '\\'
local CONFIG = ROOT .. 'config\\addons\\'
local HOME = CONFIG .. 'mogprofiles\\'

M.HOME = HOME

-- Never read, never written: this addon, and the ones that keep how to log in.
local NEVER = { mogprofiles = true, autologin = true, logincmd = true }
local KINDS = { lua = true, cfg = true, ini = true, json = true, xml = true }
-- In the folder of the character, but not settings.
local NOT_SETTINGS = { ['xiui/inventory_cache.lua'] = true }
-- Settings outside the folder of the character. A function gets the reader of the character's files.
local SHARED = {
    servermenu = { 'settings.cfg' },
    mobdb = { 'default.lua' },
    softcam = { 'options.lua' }, -- softcam 1.4: one for every character
    xiui = function(read)
        local name = (read('@/settings.lua') or ''):match('%["currentProfile"%]%s*=%s*"([^"\\/:]+)"')

        return name and { 'profiles/' .. name .. '.lua' } or {}
    end,
}
local BIGGEST = 4 * 1024 * 1024

-- Files -------------------------------------------------------------------------------------------

local function make_dir(path)
    local at = ''

    for piece in path:gmatch('[^\\/]+') do
        at = at .. piece .. '\\'
        if not piece:find(':$') and not ashita.fs.exists(at) then ashita.fs.create_directory(at) end
    end
end

local function read(path)
    local f = io.open(path, 'rb')

    if f == nil then return nil end

    local text = f:read('*a')

    f:close()
    return text
end

-- Written beside it first, so that a game that closes in the middle leaves the old file.
local function write(path, text)
    make_dir(path:match('^(.*)\\[^\\]*$'))

    local new = path .. '.new'
    local f = io.open(new, 'wb')

    if f == nil then return false end

    local ok = f:write(text)

    if not f:close() or not ok or read(new) ~= text then
        os.remove(new)
        return false
    end

    local old = path .. '.old'

    os.remove(old)
    if ashita.fs.exists(path) and not os.rename(path, old) then
        os.remove(new)
        return false
    end
    if not os.rename(new, path) then
        os.rename(old, path)
        return false
    end
    os.remove(old)
    return true
end

M.Read, M.Write = read, write

local function list(path, folders)
    if not ashita.fs.exists(path) then return {} end

    local names = {}

    for _, name in pairs(ashita.fs.get_directory(path, '.*', folders == true) or {}) do
        if type(name) == 'string' then names[#names + 1] = name end
    end
    table.sort(names)
    return names
end

local function is_dir(path)
    local ok, status = pcall(ashita.fs.status, path)

    return ok and status ~= nil and status.is_directory == true
end

-- Characters and addons ---------------------------------------------------------------------------

-- The folder of the character you are on (Name_id), or nil before the game is entered.
function M.Me()
    local ok, who = pcall(function()
        if AshitaCore:GetMemoryManager():GetPlayer():GetLoginStatus() ~= 2 then return nil end

        local player = GetPlayerEntity()

        if player == nil or (player.ServerId or 0) == 0 or #(player.Name or '') == 0 then return nil end
        return ('%s_%d'):format(player.Name, player.ServerId)
    end)

    return ok and who or nil
end

function M.CharName(char)
    local name, id = tostring(char):match('^(.*)_(%d+)$')

    return name and ('%s (%s)'):format(name, id) or tostring(char)
end

-- Every character with settings of any addon.
function M.Characters()
    local seen, out = {}, {}

    for _, addon_name in ipairs(list(CONFIG, true)) do
        if not NEVER[addon_name:lower()] and is_dir(CONFIG .. addon_name) then
            for _, name in ipairs(list(CONFIG .. addon_name, true)) do
                if name:find('^%a+_%d+$') and not seen[name] and is_dir(CONFIG .. addon_name .. '\\' .. name) then
                    seen[name] = true
                    out[#out + 1] = name
                end
            end
        end
    end
    table.sort(out)
    return out
end

-- The addons running now, as they are called in /addon load.
function M.Loaded()
    local out, seen = {}, {}

    for i = 0, AddonManager:Count() do
        local ok, name = pcall(function() return AddonManager:Get(i) end)

        if ok and type(name) == 'string' and name ~= '' and not seen[name:lower()] then
            seen[name:lower()] = true
            if not NEVER[name:lower()] then out[#out + 1] = name end
        end
    end
    return out
end

function M.Installed(addon_name)
    return ashita.fs.exists(ROOT .. 'addons\\' .. addon_name .. '\\' .. addon_name .. '.lua')
end

-- Where a file of a profile is for a character, or nil when it has no business being there: a profile may come from
-- another computer.
function M.Place(addon_name, file, char)
    if not addon_name:find('^[%w][%w _%-]*$') or NEVER[addon_name:lower()] then return nil end
    if file:find('%.%.') or file:find('[:\\%c]') or not KINDS[(file:match('%.(%w+)$') or ''):lower()] then return nil end

    local own = file:match('^@/(.+)$')

    if own ~= nil then return CONFIG .. addon_name .. '\\' .. char .. '\\' .. own:gsub('/', '\\') end
    if file:sub(1, 1) == '/' or file:sub(1, 1) == '@' or SHARED[addon_name:lower()] == nil then return nil end
    return CONFIG .. addon_name .. '\\' .. file:gsub('/', '\\')
end

-- The settings files of an addon for a character: { '@/settings.lua', ... }
function M.FilesOf(addon_name, char)
    local out = {}

    local function look(folder, prefix, deep)
        for _, name in ipairs(list(folder, true)) do
            local path = folder .. '\\' .. name

            if is_dir(path) then
                if deep > 0 then look(path, prefix .. name .. '/', deep - 1) end
            elseif KINDS[(name:match('%.(%w+)$') or ''):lower()]
                and not NOT_SETTINGS[(addon_name .. '/' .. name):lower()] then
                out[#out + 1] = prefix .. name
            end
        end
    end

    look(CONFIG .. addon_name .. '\\' .. char, '@/', 1)

    local shared = SHARED[addon_name:lower()]

    if type(shared) == 'function' then
        shared = shared(function(file) return read(M.Place(addon_name, file, char) or '') end)
    end
    for _, file in ipairs(shared or {}) do
        local path = M.Place(addon_name, file, char)

        if path ~= nil and ashita.fs.exists(path) then out[#out + 1] = file end
    end
    return out
end

-- A file's name in the list of screens: the shared ones are the same for every character.
function M.Id(addon_name, file, char)
    return (addon_name .. '|' .. (file:sub(1, 2) == '@/' and char .. file:sub(2) or file)):lower()
end

-- Profiles ----------------------------------------------------------------------------------------

-- Reads the settings of `addons` for `char` into a profile.
function M.Take(name, char, addons, screen)
    local profile = {
        name = name, char = char, saved = os.date('%Y-%m-%d %H:%M'), width = screen[1], height = screen[2], addons = {},
    }

    for _, addon_name in ipairs(addons) do
        local files = {}

        for _, file in ipairs(M.FilesOf(addon_name, char)) do
            local text = read(M.Place(addon_name, file, char))

            if text ~= nil and #text > 0 and #text < BIGGEST and not text:lower():find('passw') then
                files[#files + 1] = { path = file, text = layout.Strip(addon_name, file:gsub('^@/', ''), text) }
            end
        end
        if #files > 0 then profile.addons[#profile.addons + 1] = { name = addon_name, files = files } end
    end
    return profile
end

-- What the files that are about to be written have now, as a profile. Exactly those files: the one XIUI is using
-- may not be the one that changes. nil when one of them cannot be kept.
function M.Snapshot(name, char, list, screen)
    local profile = {
        name = name, char = char, saved = os.date('%Y-%m-%d %H:%M'), width = screen[1], height = screen[2], addons = {},
    }

    for _, one in ipairs(list) do
        local files = {}

        for _, file in ipairs(one.files) do
            local text = read(file.path)

            if text ~= nil then
                if #text >= BIGGEST or text:lower():find('passw') then return nil end
                files[#files + 1] = { path = file.id, text = layout.Strip(one.name, file.file, text) }
            end
        end
        if #files > 0 then profile.addons[#profile.addons + 1] = { name = one.name, files = files } end
    end
    return profile
end

-- The first line has what the list shows, so that the list does not read every file whole.
local function head_of(profile)
    local names = {}

    for _, one in ipairs(profile.addons) do names[#names + 1] = one.name end
    return ('-- mogprofiles|%s|%s|%s|%d|%d|%s'):format(
        profile.name, profile.char, profile.saved, profile.width, profile.height, table.concat(names, ',')
    )
end

local function serialize(profile)
    local out = {
        head_of(profile),
        'return {',
        ('name = %q, char = %q, saved = %q, width = %d, height = %d,'):format(
            profile.name, profile.char, profile.saved, profile.width, profile.height
        ),
        'addons = {',
    }

    for _, one in ipairs(profile.addons) do
        out[#out + 1] = ('{ name = %q, files = {'):format(one.name)
        for _, file in ipairs(one.files) do
            out[#out + 1] = ('{ path = %q, text = %q },'):format(file.path, file.text)
        end
        out[#out + 1] = '} },'
    end
    out[#out + 1] = '} }\n'
    return table.concat(out, '\n')
end

-- A table from a file, that can call nothing.
local function load_table(path)
    local text = read(path)
    local made = text ~= nil and loadstring(text, '=profile') or nil

    if made == nil then return nil end
    setfenv(made, {})

    local ok, value = pcall(made)

    return ok and type(value) == 'table' and value or nil
end

local function good_profile(p)
    if type(p) ~= 'table' or type(p.name) ~= 'string' or type(p.char) ~= 'string' or type(p.addons) ~= 'table' then return nil end
    if type(p.width) ~= 'number' or type(p.height) ~= 'number' or p.width < 1 or p.height < 1 then return nil end

    for _, one in ipairs(p.addons) do
        if type(one) ~= 'table' or type(one.name) ~= 'string' or type(one.files) ~= 'table' then return nil end
        for _, file in ipairs(one.files) do
            if type(file) ~= 'table' or type(file.path) ~= 'string' or type(file.text) ~= 'string' then return nil end
        end
    end
    p.saved = type(p.saved) == 'string' and p.saved or ''
    return p
end

function M.GoodName(name)
    name = tostring(name or ''):gsub('[^%w _%-]', ''):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', ''):sub(1, 24)
    return name ~= '' and name or nil
end

local function path_of(name)
    return HOME .. 'profiles\\' .. name .. '.lua'
end

local known = nil -- the list, until something changes

function M.Forget()
    known = nil
end

-- { name, char, saved, width, height, addons = { names } } of every profile, by name.
function M.Profiles()
    if known ~= nil then return known end

    known = {}
    for _, file in ipairs(list(HOME .. 'profiles')) do
        local name = file:match('^(.+)%.lua$')
        local f = name and io.open(HOME .. 'profiles\\' .. file, 'rb')

        if f ~= nil and f ~= false then
            local line = f:read('*l') or ''

            f:close()

            local char, saved, w, h, names = line:match('^%-%- mogprofiles|[^|]*|([^|]*)|([^|]*)|(%d+)|(%d+)|([^|\r]*)')

            if char ~= nil then
                local addons = {}

                for one in names:gmatch('[^,]+') do addons[#addons + 1] = one end
                known[#known + 1] = {
                    name = name, char = char, saved = saved, width = tonumber(w), height = tonumber(h), addons = addons,
                }
            end
        end
    end
    table.sort(known, function(a, b) return a.name:lower() < b.name:lower() end)
    return known
end

function M.Find(name)
    for i, one in ipairs(M.Profiles()) do
        if one.name:lower() == tostring(name):lower() then return one, i end
    end
end

-- A profile that is about to be written over or deleted goes to `old` first (the last 10).
local function aside(name)
    local text = read(path_of(name))

    if text == nil then return true end

    local folder = HOME .. 'old\\'
    local stamp, n = os.date('%Y%m%d-%H%M%S'), 0
    local path

    repeat
        path = ('%s%s%02d %s.lua'):format(folder, stamp, n, name)
        n = n + 1
    until not ashita.fs.exists(path)

    if not write(path, text) then return false end

    local all = list(folder)

    for i = 1, #all - 10 do os.remove(folder .. all[i]) end
    return true
end

function M.Save(profile)
    known = nil
    if not aside(profile.name) then return false end
    return write(path_of(profile.name), serialize(profile))
end

function M.Load(name)
    local profile = good_profile(load_table(path_of(name)))

    if profile ~= nil then profile.name = name end
    return profile
end

function M.Delete(name)
    known = nil
    if not aside(name) then return false end
    return os.remove(path_of(name)) and true or false
end

function M.Rename(name, new)
    local profile = M.Load(name)

    if profile == nil then return false end
    if name:lower() == new:lower() then
        -- Windows takes both names for the same file.
        known = nil
        return os.rename(path_of(name), path_of(new)) and true or false
    end
    if M.Find(new) then return false end

    profile.name = new
    return M.Save(profile) and M.Delete(name)
end

-- Backups -----------------------------------------------------------------------------------------

local KEPT = 8

local function backups()
    local out = {}

    for _, file in ipairs(list(HOME .. 'backups')) do
        if file:find('^%d+%-%d+%.lua$') then out[#out + 1] = file end
    end
    return out
end

-- The last 8 of each character. Names go by time, with a count for two in the same second.
function M.Backup(profile)
    local stamp, n = os.date('%Y%m%d-%H%M%S'), 0
    local path

    repeat
        path = ('%sbackups\\%s%02d.lua'):format(HOME, stamp, n)
        n = n + 1
    until not ashita.fs.exists(path)

    if not write(path, serialize(profile)) then return false end

    local own = {}

    for _, file in ipairs(backups()) do
        local f = io.open(HOME .. 'backups\\' .. file, 'rb')
        local line = f and f:read('*l') or ''

        if f then f:close() end
        if line:match('^%-%- mogprofiles|[^|]*|([^|]*)|') == profile.char then own[#own + 1] = file end
    end
    for i = 1, #own - KEPT do os.remove(HOME .. 'backups\\' .. own[i]) end
    return true
end

-- The newest backup of this character: the profile and its file.
function M.LastBackup(char, only_name)
    local all = backups()

    for i = #all, 1, -1 do
        local path = HOME .. 'backups\\' .. all[i]
        local f = io.open(path, 'rb')
        local line = f and f:read('*l') or ''

        if f then f:close() end

        local who, saved = line:match('^%-%- mogprofiles|[^|]*|([^|]*)|([^|]*)|')

        if who == char then
            if only_name then return saved end
            return good_profile(load_table(path)), path
        end
    end
end

-- Screens -----------------------------------------------------------------------------------------

M.state = { auto = true, sizes = true, seen = {} }

function M.LoadState()
    local got = load_table(HOME .. 'state.lua')

    if got == nil then return end
    if type(got.auto) == 'boolean' then M.state.auto = got.auto end
    if type(got.sizes) == 'boolean' then M.state.sizes = got.sizes end
    for id, screen in pairs(type(got.seen) == 'table' and got.seen or {}) do
        if type(id) == 'string' and type(screen) == 'string' and screen:find('^%d+x%d+$') then M.state.seen[id] = screen end
    end
end

function M.SaveState()
    local ids = {}

    for id in pairs(M.state.seen) do ids[#ids + 1] = id end
    table.sort(ids)

    local out = { ('return { auto = %s, sizes = %s, seen = {'):format(tostring(M.state.auto), tostring(M.state.sizes)) }

    for _, id in ipairs(ids) do out[#out + 1] = ('[%q] = %q,'):format(id, M.state.seen[id]) end
    out[#out + 1] = '} }\n'
    return write(HOME .. 'state.lua', table.concat(out, '\n'))
end

local function layout_path(id, screen)
    return HOME .. 'layouts\\' .. screen .. '\\' .. id:gsub('[|/\\:]', '~')
end

function M.Layout(id, screen)
    return read(layout_path(id, screen))
end

local remembered = {}

-- Keeps a file as it is now, as the one of this screen. True when it had changed.
function M.Remember(addon_name, file, char, screen)
    local id = M.Id(addon_name, file, char)
    local text = read(M.Place(addon_name, file, char) or '')

    text = text and layout.Strip(addon_name, file:gsub('^@/', ''), text) -- settings only, never progress
    if text == nil or #text == 0 or #text >= BIGGEST or remembered[id] == screen .. text then return false end
    if M.Layout(id, screen) ~= text then write(layout_path(id, screen), text) end

    remembered[id] = screen .. text
    M.state.seen[id] = screen
    return true
end

function M.ParseScreen(screen)
    local w, h = tostring(screen):match('^(%d+)x(%d+)$')

    return w and { tonumber(w), tonumber(h) } or nil
end

return M
