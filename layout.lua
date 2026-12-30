--[[
Mog Profiles: what a settings file says about the screen.

The files are text, one value a line (settings["a"]["b"] = 12;), and they are changed as text: nothing in them is
run, and what this file does not know stays as it is.

  Scale   the places and sizes, from one screen to another
  Values  the places and sizes of a file: { [path] = number }
  Strip   the text without what belongs to the character (its missions, its pins...)
  Keep    a text with what belongs to the character taken from another
]]

local M = {}

-- What each number is:
--   x y w h   pixels                      scale     a size, where 1 is the normal one (lowest, highest)
--   font      the height of a text        percent   a size in %, in tens (lowest, highest)
-- The paths are in lower case. `only`: nothing else in that addon is about the screen.
local RULES = {
    xiui = {
        only = true,
        { 'windowpositions%.[^.]+%.x$', 'x' },
        { 'windowpositions%.[^.]+%.y$', 'y' },
        { 'windowposx$', 'x' },
        { 'windowposy$', 'y' },
        { 'usersettings%.globalscale$', 'scale', 0.5, 5 }, -- XIUI multiplies every other size by this one
    },
    journal = {
        only = true, -- its minimap keeps its place as a part of the screen, and needs nothing
        { '^journal_x$', 'x' },
        { '^journal_y$', 'y' },
        { '^journal_width$', 'w' },
        { '^journal_height$', 'h' },
        { '^journal_text_scale$', 'scale', 0.5, 1.4 },
        { '^pin_x$', 'x' },
        { '^pin_y$', 'y' },
        { '^pin_scale$', 'scale', 0.6, 2 },
        { '^[%w_]+_win%.w$', 'w' },
        { '^[%w_]+_win%.h$', 'h' },
        { '^compass%.x$', 'x' },
        { '^compass%.y$', 'y' },
        { '^compass%.w$', 'w' },
        { '^compass%.h$', 'h' },
        { '^compass%.text_scale$', 'scale', 0.6, 1.6 },
    },
    balloon = { { '^scale$', 'scale', 0.5, 4 } },
    ttimers = { { '%.scale$', 'scale', 0.4, 4 } },
    statustimers = { { '^ui_scale$', 'scale', 1, 4 }, { '^icons%.size%.%w+$', 'font', 12, 96 } },
    gambits = { { '^win_w$', 'w' }, { '^win_h$', 'h' }, { '^scale$', 'percent', 70, 200 } },
    servermenu = { { '^button_x$', 'x' }, { '^button_y$', 'y' }, { '^scale$', 'scale', 0.5, 3 } },
    mobdb = { { '^scale$', 'scale', 0.6, 4 }, { '^detailscale$', 'scale', 0.6, 4 } },
}

-- For the addons that are not up there: only the names that leave no doubt.
local GENERAL = {
    { 'pos%w*%.x$', 'x' },
    { 'pos%w*%.y$', 'y' },
    { 'windows?%.x$', 'x' },
    { 'windows?%.y$', 'y' },
    { 'pos[a-z]*_?x$', 'x' },
    { 'pos[a-z]*_?y$', 'y' },
    { 'window_?x$', 'x' },
    { 'window_?y$', 'y' },
    { 'font_height$', 'font', 7, 96 },
}

local function rule_of(addon_name, path)
    local own = RULES[addon_name:lower()]

    for _, rule in ipairs(own or {}) do
        if path:find(rule[1]) then return rule end
    end
    if own ~= nil and own.only then return nil end

    for _, rule in ipairs(GENERAL) do
        if path:find(rule[1]) then return rule end
    end
end

local function path_of(keys)
    local path = {}

    for key in keys:gmatch('%[(.-)%]') do
        path[#path + 1] = key:gsub('^"', ''):gsub('"$', ''):lower()
    end
    return table.concat(path, '.')
end

local NUMBER = '%-?%d[%d%.eE%+%-]*'
local SHAPES = {
    { '^(%s*settings(%[.-%])%s*=%s*)(' .. NUMBER .. ')(%s*;%s*)$', path_of }, -- the settings library, and XIUI
    { '^(([%w_]+)%s*=%s*)(' .. NUMBER .. ')(%s*)$', string.lower }, -- name=1
    { '^(%s+([%w_]+)%s*=%s*)(' .. NUMBER .. ')(%s*,%s*)$', string.lower }, -- a field of a table
}

-- Calls change(path, value, rule, whole) for each place and size; a number back takes its place.
local function each(addon_name, text, change)
    local out = {}

    for line, ending in text:gmatch('([^\n]*)(\n?)') do
        for _, shape in ipairs(SHAPES) do
            local before, name, number, after = line:match(shape[1])

            if before ~= nil then
                local path, value = shape[2](name), tonumber(number)
                local rule = value ~= nil and rule_of(addon_name, path) or nil
                local new = rule ~= nil and change(path, value, rule, not number:find('[%.eE]')) or nil

                if new ~= nil then line = before .. new .. after end
                break
            end
        end
        out[#out + 1] = line
        out[#out + 1] = ending
    end
    return table.concat(out)
end

function M.Values(addon_name, text)
    local values = {}

    each(addon_name, text, function(path, value) values[path] = value end)
    return values
end

local function round(value)
    return math.floor(value + 0.5)
end

local function written(value)
    if value == round(value) then return ('%d'):format(value) end
    return (('%.4f'):format(value):gsub('0+$', ''))
end

-- `from`, `to`: { width, height }. `sizes`: the sizes too, and not only the places.
-- `real`: the values to start from, where the text may have others (an addon that opened on the wrong screen moves
-- its windows inside it). `known`: the values this same file had on the screen `to`, that win over any sum.
function M.Scale(addon_name, text, from, to, sizes, real, known)
    local rx, ry = to[1] / from[1], to[2] / from[2]
    local both = math.min(rx, ry)

    return each(addon_name, text, function(path, value, rule, whole)
        local kind, low, high = rule[2], rule[3], rule[4]

        if known ~= nil and known[path] ~= nil then return written(known[path]) end
        value = real ~= nil and real[path] or value

        if kind == 'x' or kind == 'y' then
            value = value * (kind == 'x' and rx or ry)
            return written(whole and round(value) or value)
        end

        if not sizes then
            -- A window bigger than the screen has no way back.
            if kind == 'w' then return written(math.min(value, to[1])) end
            if kind == 'h' then return written(math.min(value, to[2])) end
            return written(value)
        end

        if kind == 'w' or kind == 'h' then
            value = value * both
            return written(whole and round(value) or value)
        end
        if kind == 'font' then return written(math.max(low, math.min(high, round(value * both)))) end
        if kind == 'percent' then return written(math.max(low, math.min(high, round(value * both / 10) * 10))) end
        return written(math.max(low, math.min(high, round(value * both * 1000) / 1000)))
    end)
end

-- What belongs to the character --------------------------------------------------------------------

local function set(names)
    local out = {}

    for name in names:gmatch('%S+') do out[name] = true end
    return out
end

local PERSONAL = {
    ['journal/settings.lua'] = set([[
        mission_status quest_status step_marks tracker_log pins pin_active favorites notes fame_levels
        discover_zones discover_teleports auto_pin_dismissed journal_area journal_area_key journal_index
        journal_quest_category journal_quest_index guide_section camps_level camps_bracket
        compass.npcs compass.hidden
    ]]),
    ['skillbook/settings.lua'] = set('pins targets'), -- the pins of its own bar, of each job
}

-- What was put on the hotbar of XIUI. Its profile files are for every character, and a profile must never take
-- away what was pinned after it was saved: the file that is there keeps its own.
local HOTBAR = { '["slotActions"]', '["paletteOrder"]', '["crossbarPaletteOrder"]' }

local function is_hotbar(line)
    local left = line:match('^%s*(settings%[.-%])%s*=')

    if left == nil then return false end
    for _, key in ipairs(HOTBAR) do
        if left:find(key, 1, true) then return true, left end
    end
    return false, left
end

-- The lines of a file; a string with a line break inside it (a macro) stays in one piece.
local function entries(text)
    local out, held = {}, nil

    for line in text:gmatch('[^\n]*\n?') do
        if line ~= '' then
            held = held and held .. line or line

            local slashes = held:gsub('[\r\n]+$', ''):match('(\\*)$')

            if #slashes % 2 == 0 then
                out[#out + 1] = held
                held = nil
            end
        end
    end
    if held then out[#out + 1] = held end
    return out
end

local function before_return(text, lines)
    local at = text:find('\n%s*return settings;?%s*$')

    if at == nil then return nil end -- not a file as these are written: better not to touch it
    return text:sub(1, at) .. table.concat(lines) .. text:sub(at + 1)
end

local function keep_hotbar(text, from)
    local mine = {}

    for _, line in ipairs(entries(from)) do
        local yes, left = is_hotbar(line)

        if yes then mine[#mine + 1] = { (line:gsub('[\r\n]*$', '')) .. '\n', left } end
    end
    if #mine == 0 then return text end

    local rest, there = {}, {}

    for _, line in ipairs(entries(text)) do
        local yes, left = is_hotbar(line)

        if not yes then
            rest[#rest + 1] = line
            if left then there[left] = true end
        end
    end

    local kept = {}

    for _, one in ipairs(mine) do
        local path, parts = 'settings', {}

        for part in one[2]:gmatch('%b[]') do parts[#parts + 1] = part end
        for i = 1, #parts - 1 do -- the tables it sits in have to be there
            path = path .. parts[i]
            if not there[path] then
                there[path] = true
                kept[#kept + 1] = path .. ' = {};\n'
            end
        end
        there[one[2]] = true
        kept[#kept + 1] = one[1]
    end
    return before_return(table.concat(rest), kept)
end

local function personal_of(addon_name, file)
    return PERSONAL[(addon_name .. '/' .. file):lower()]
end

-- Is the line of something in the list? A name of two parts is inside a table that is a setting.
local function is_mine(mine, line)
    local first, rest = line:match('^%s*settings%["([^"]*)"%](.*)$')

    if first == nil then return false end
    if mine[first] then return true end

    local second = rest:match('^%["([^"]*)"%]')

    return second ~= nil and mine[first .. '.' .. second] == true, first
end

function M.Strip(addon_name, file, text)
    local mine = personal_of(addon_name, file)

    if mine == nil then return text end

    local out = {}

    for line, ending in text:gmatch('([^\n]*)(\n?)') do
        if not is_mine(mine, line) then out[#out + 1] = line .. ending end
    end
    return table.concat(out)
end

function M.Keep(addon_name, file, text, from)
    if from == nil then return text end
    if addon_name:lower() == 'xiui' and file:lower():find('^profiles/') then return keep_hotbar(text, from) end

    local mine = personal_of(addon_name, file)

    if mine == nil then return text end

    local kept = {}

    for line in from:gmatch('[^\n]+') do
        local yes, inside = is_mine(mine, line)

        -- What is inside a table needs the table there.
        if yes and (inside == nil or text:find('settings["' .. inside .. '"] = T{', 1, true)) then
            kept[#kept + 1] = line .. '\n'
        end
    end

    return before_return(text, kept)
end

-- The same settings in another order are the same: the library writes them in any order.
function M.Same(a, b)
    if a == b then return true end
    if a == nil or b == nil then return false end

    local function sorted(text)
        local lines = {}

        for line in text:gmatch('[^\r\n]+') do
            if line:find('%S') then lines[#lines + 1] = line end
        end
        table.sort(lines)
        return table.concat(lines, '\n')
    end

    return sorted(a) == sorted(b)
end

return M
