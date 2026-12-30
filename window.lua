--[[
Mog Profiles: the window, for the controller and the mouse.

  Up Down   the line            Cross    does it (applying asks first)      L1 / R1   Profiles or Options
  Right     the list of addons  Square   the options of a profile          Circle    back, then closes

`api` comes from mogprofiles.lua: what the window asks for.
]]

local imgui = require('imgui')
local ffxi = require('ffxistyle')
local buttons = require('buttons')
local store = require('store')
local work = require('work')

local M = {}

M.visible = { false }
M.skip = {} -- [addon in lower case] = true: left as it is when a profile is applied

local C = ffxi.C
local api = nil

local page = 'profiles' -- or 'options'
local at, scroll = 1, 0 -- the line of the list
local option_at = 1
local side, side_at, side_scroll = false, 1, 0 -- the cursor is on the addons of the profile
local menu = nil -- { name, at }
local ask = nil -- { kind = 'apply' | 'delete' | 'update' | 'undo', name }
local renaming = nil -- { name, buffer = { new name }, row, col, small }
-- The keyboard on the screen, as the one of the gear sets (only what a profile name can have).
local KEYS = {
    { 'A', 'B', 'C', 'D', 'E', 'F', 'G' }, { 'H', 'I', 'J', 'K', 'L', 'M', 'N' }, { 'O', 'P', 'Q', 'R', 'S', 'T', 'U' },
    { 'V', 'W', 'X', 'Y', 'Z', '-', '_' }, { '0', '1', '2', '3', '4', '5', '6' }, { '7', '8', '9' },
    { 'Aa', 'Space', 'Erase', 'Clear', 'OK' },
}
local note = nil -- { text, until }
local source = nil -- the character whose settings a new profile takes; nil is the one you are on

local MENU = { 'Apply', 'Save my settings here', 'Rename', 'Delete' }

function M.Init(given)
    api = given
end

function M.Say(words)
    note = { words, os.clock() + 8 }
end

function M.Open()
    M.visible[1] = true
    page, side, menu, ask, renaming, note, source = 'profiles', false, nil, nil, nil, nil, nil
    store.Forget()
end

function M.Close()
    M.visible[1] = false
    side, menu, ask, renaming = false, nil, nil, nil
end

function M.Toggle()
    if M.visible[1] then M.Close() else M.Open() end
end

-- What it does --------------------------------------------------------------------------------------

local function select_name(name)
    local _, i = store.Find(name)

    if i then at = i + 1 end
end

local function characters()
    local all = store.Characters()
    local me = store.Me()

    for i, one in ipairs(all) do
        if one == me then table.remove(all, i) break end
    end
    if me then table.insert(all, 1, me) end
    return all
end

local function change_source(by)
    local all = characters()

    if #all == 0 then return end

    local now = 1

    for i, one in ipairs(all) do
        if one == source then now = i end
    end
    source = all[(now - 1 + by) % #all + 1]
end

local function save_new()
    local ok, name = api.save(nil, source)

    if ok then
        select_name(name)
        M.Say(name .. ' saved.')
    else
        M.Say(name)
    end
end

local function on_off(value)
    return value and 'On' or 'Off'
end

local OPTIONS = {
    {
        label = function() return 'Fit the screen by itself' end,
        value = function() return on_off(store.state.auto) end,
        about = 'When the game opens on another resolution, the windows of every add-on are put in the same place of the new screen. '
            .. 'Each resolution keeps its own places: going back brings them back.',
        run = function() store.state.auto = not store.state.auto store.SaveState() end,
    },
    {
        label = function() return 'Change the sizes too' end,
        value = function() return on_off(store.state.sizes) end,
        about = 'Off: only the places change with the resolution, and the windows and texts keep their size.',
        run = function() store.state.sizes = not store.state.sizes store.SaveState() end,
    },
    {
        label = function() return 'Fit the screen now' end,
        value = function() return '' end,
        about = 'Puts in place what was last used on another resolution.',
        run = function() M.Say(api.fit() or 'Fitting...') end,
    },
    {
        label = function() return 'Undo the last change' end,
        value = function() return api.last_backup() or '-' end,
        about = 'The settings go back to what they were before the last profile or change of screen.',
        run = function()
            if api.last_backup() then ask = { kind = 'undo', name = '' } else M.Say('Nothing to undo.') end
        end,
    },
    {
        label = function() return 'New profiles are from' end,
        value = function() return store.CharName(source or store.Me() or '?') end,
        about = 'The character whose settings "Save my settings" takes. Left and Right change it: this way a character can '
            .. 'have the settings of another one that has no profile yet.',
        run = function() change_source(1) end,
        turn = change_source,
    },
}

local function pick(name, option)
    menu = nil
    if option == 1 then ask = { kind = 'apply', name = name }
    elseif option == 2 then ask = { kind = 'update', name = name }
    elseif option == 3 then renaming = { name = name, buffer = { name }, row = 1, col = 1, small = false }
    elseif option == 4 then ask = { kind = 'delete', name = name } end
end

local function answer_yes()
    local what = ask

    ask = nil
    if what.kind == 'apply' then
        M.Say(api.apply(what.name, M.skip) or 'Applying...')
    elseif what.kind == 'undo' then
        M.Say(api.undo() or 'Going back...')
    elseif what.kind == 'update' then
        local ok, words = api.save(what.name)

        M.Say(ok and words .. ' saved.' or words)
    elseif what.kind == 'delete' then
        M.Say(store.Delete(what.name) and what.name .. ' deleted.' or 'It could not be deleted.')
    end
end

local function end_rename(keep)
    local old, new = renaming.name, store.GoodName(renaming.buffer[1])

    renaming = nil
    if not keep or new == nil or new == old then return end
    if new:lower() ~= old:lower() and store.Find(new) then return M.Say('There is already a ' .. new .. '.') end
    if store.Rename(old, new) then select_name(new) else M.Say('It could not be renamed.') end
end

local function key_label(key)
    if renaming.small and #key == 1 then return key:lower() end
    return key
end

local function press_key(key)
    local name = renaming.buffer[1]

    if key == 'OK' then return end_rename(true) end
    if key == 'Aa' then
        renaming.small = not renaming.small
        return
    end
    if key == 'Erase' then
        renaming.buffer[1] = name:sub(1, -2)
    elseif key == 'Clear' then
        renaming.buffer[1], renaming.small = '', false
    elseif #name < 24 then
        renaming.buffer[1] = name .. (key == 'Space' and ' ' or key_label(key))
        if name == '' then renaming.small = true end -- a big first letter, then small ones
    end
end

local function on_key_button(name)
    local row = KEYS[renaming.row]

    if name == 'LEFT' then
        renaming.col = (renaming.col - 2) % #row + 1
    elseif name == 'RIGHT' then
        renaming.col = renaming.col % #row + 1
    elseif name == 'UP' or name == 'DOWN' then
        local to = (renaming.row - 1 + (name == 'UP' and -1 or 1)) % #KEYS + 1

        -- Rows with fewer keys have wider ones: go to the one under or over.
        renaming.col = math.min(#KEYS[to], math.floor((renaming.col - 0.5) / #row * #KEYS[to]) + 1)
        renaming.row = to
    elseif name == 'A' then
        press_key(row[renaming.col])
    elseif name == 'X' then
        press_key('Erase')
    elseif name == 'Y' then
        press_key('Aa')
    elseif name == 'B' then
        end_rename(false)
    end
end

-- The controller --------------------------------------------------------------------------------------

local BUTTON = { UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, START = 4, BACK = 5, LB = 8, RB = 9, A = 12, B = 13, X = 14, Y = 15 }
local NAMES = {}

for name, id in pairs(BUTTON) do NAMES[id] = name end

local REPEATS = { UP = true, DOWN = true }
local queue, held, ours = {}, nil, {}

-- `left`, `right`: L2 and R2 are held. True when the game must not see the button.
function M.OnButton(e, left, right)
    local name = NAMES[e.button]

    if name == nil then return false end

    if e.state ~= 1 then
        if held and held.name == name then held = nil end

        local mine = ours[name] == true

        ours[name] = nil
        return mine
    end

    if name == 'BACK' and left and right then
        ours[name] = true
        queue, held = {}, nil
        M.Toggle()
        return true
    end

    if not M.visible[1] then return false end
    if name == 'START' then
        M.Close()
        return false
    end
    if left or right then return false end

    ours[name] = true
    queue[#queue + 1] = name
    held = REPEATS[name] and { name = name, at = os.clock() + 0.32 } or nil
    return true
end

local function next_button()
    local now = table.remove(queue, 1)

    if now == nil and held and os.clock() >= held.at then
        now, held.at = held.name, os.clock() + 0.07
    end
    return now
end

local function around(value, count, name)
    if count == 0 then return 1 end
    if name == 'UP' then return (value - 2) % count + 1 end
    return value % count + 1
end

local function on_button(name, profiles)
    if work.Busy() then return end

    if renaming then return on_key_button(name) end
    if ask then
        if name == 'A' then answer_yes() elseif name == 'B' then ask = nil end
        return
    end
    if menu then
        if name == 'UP' or name == 'DOWN' then menu.at = around(menu.at, #MENU, name)
        elseif name == 'A' then pick(menu.name, menu.at)
        elseif name == 'B' or name == 'X' then menu = nil end
        return
    end
    if name == 'LB' or name == 'RB' then
        page, side = page == 'profiles' and 'options' or 'profiles', false
        return
    end

    if page == 'options' then
        local option = OPTIONS[option_at]

        if name == 'UP' or name == 'DOWN' then option_at = around(option_at, #OPTIONS, name)
        elseif name == 'A' then option.run()
        elseif (name == 'LEFT' or name == 'RIGHT') and option.turn then option.turn(name == 'LEFT' and -1 or 1)
        elseif name == 'B' then M.Close() end
        return
    end

    local one = profiles[at - 1]

    if side and one then
        local addon_name = one.addons[side_at]

        if name == 'UP' or name == 'DOWN' then side_at = around(side_at, #one.addons, name)
        elseif name == 'A' and addon_name then
            local key = addon_name:lower()

            M.skip[key] = not M.skip[key] or nil
        elseif name == 'LEFT' or name == 'B' then side = false end
        return
    end

    if name == 'UP' or name == 'DOWN' then at = around(at, #profiles + 1, name)
    elseif name == 'A' then
        if one then ask = { kind = 'apply', name = one.name } else save_new() end
    elseif name == 'X' and one then menu = { name = one.name, at = 1 }
    elseif name == 'RIGHT' and one and #one.addons > 0 then side, side_at, side_scroll = true, 1, 0
    elseif name == 'B' then M.Close() end
end

-- Drawing ----------------------------------------------------------------------------------------------

local draw, unit = nil, 1

local function u32(color, alpha)
    return imgui.GetColorU32({ color[1], color[2], color[3], (color[4] or 1) * (alpha or 1) })
end

local function text(x, y, words, color)
    draw:AddText({ x, y }, u32(color or C.white), words)
end

local function width_of(words)
    local w = imgui.CalcTextSize(words)

    return type(w) == 'number' and w or 0
end

local function text_right(x, y, words, color)
    text(x - width_of(words), y, words, color)
end

local function box(x, y, w, h)
    draw:AddRectFilled({ x, y }, { x + w, y + h }, u32(C.inner, 0.75), 3)
    draw:AddRect({ x, y }, { x + w, y + h }, u32(C.line_inner), 3, 0, 1)
end

local function heading(x, y, w, words)
    text(x, y, words, C.gold)
    draw:AddLine({ x, y + 17 * unit }, { x + w, y + 17 * unit }, u32(C.line_inner), 1)
    return y + 22 * unit
end

local function paragraph(x, y, w, words, color)
    local line = ''

    for word in words:gmatch('%S+') do
        local try = line == '' and word or line .. ' ' .. word

        if width_of(try) > w and line ~= '' then
            text(x, y, line, color)
            y, line = y + 18 * unit, word
        else
            line = try
        end
    end
    text(x, y, line, color)
    return y + 18 * unit
end

local function tabs(x, y, w)
    local clicked = nil
    local size = imgui.GetTextLineHeight() + 4 * unit
    local edge = buttons.Width('L1', size) + 6 * unit
    local half = (w - 2 * edge) / 2
    local by = y + (22 * unit - size) / 2

    buttons.Glyph(draw, 'L1', x, by, size)
    buttons.Glyph(draw, 'R1', x + w - buttons.Width('R1', size), by, size)

    for i, one in ipairs({ { 'profiles', 'Profiles' }, { 'options', 'Options' } }) do
        local tx = x + edge + (i - 1) * half
        local on = page == one[1]

        draw:AddRectFilled({ tx + 1, y }, { tx + half - 1, y + 22 * unit }, u32(on and C.button_on or C.button), 3)
        text(tx + (half - width_of(one[2])) / 2, y + 4 * unit, one[2], on and C.pink or C.dim)
        imgui.SetCursorScreenPos({ tx, y })
        imgui.InvisibleButton('##mog_page_' .. one[1], { half, 22 * unit })
        if imgui.IsItemClicked(0) then clicked = one[1] end
    end
    return clicked
end

-- A list of `count` lines in a place; line(i, x, y, w, chosen) draws each one. Returns its scroll, the line the mouse
-- is on, the one it clicked and the one it right-clicked.
local function lines(id, count, chosen, active, from, x, y, w, h, line)
    local row = 28 * unit
    local total = count * row
    local hovered, clicked, opened = nil, nil, nil
    local mx, my = imgui.GetMousePos()

    if active then
        from = math.max(math.min(from, (chosen - 1) * row), chosen * row - h)
    elseif type(mx) == 'number' and mx >= x and mx <= x + w and my >= y and my <= y + h then
        from = from - (imgui.GetIO().MouseWheel or 0) * row * 2
    end
    from = math.max(0, math.min(from, math.max(0, total - h)))

    local lx, lw = x + 18 * unit, w - 28 * unit

    draw:PushClipRect({ x, y }, { x + w, y + h }, true)
    for i = 1, count do
        local ly = y + (i - 1) * row - from

        if ly + row > y and ly < y + h then
            local on = active and i == chosen

            if on then
                local cy, shift = ly + row / 2, math.floor(math.sin(os.clock() * 6) * 2 + 0.5)
                local left = lx - 14 * unit + shift

                draw:AddRectFilled({ lx - 4 * unit, ly + 1 }, { lx + lw, ly + row - 1 }, u32(C.button_on, 0.8), 3)
                draw:AddTriangleFilled({ left, cy - 6 * unit }, { left + 9 * unit, cy }, { left, cy + 6 * unit }, u32(C.cursor))
            end
            line(i, lx + 4 * unit, ly + 6 * unit, lw - 8 * unit, on)

            imgui.SetCursorScreenPos({ lx - 4 * unit, math.max(y, ly) })
            imgui.InvisibleButton('##mog_' .. id .. i, { lw, math.max(1, math.min(ly + row, y + h) - math.max(y, ly)) })
            if imgui.IsItemHovered() then hovered = i end
            if imgui.IsItemClicked(0) then clicked = i end
            if imgui.IsItemClicked(1) then opened = i end
        end
    end
    draw:PopClipRect()

    if total > h then
        local size = math.max(row, h * h / total)
        local top = y + (h - size) * from / (total - h)

        draw:AddRectFilled({ x + w - 6 * unit, top }, { x + w - 3 * unit, top + size }, u32(C.grab), 2)
    end
    return from, hovered, clicked, opened
end

local QUESTIONS = {
    apply = { 'Use this profile now?', 'The add-ons that change close and open again, which takes some seconds. Your hotbar stays as it is. What you have now is kept, and can be brought back in Options.', 'Apply' },
    update = { 'Save your settings here?', 'What the profile has now goes to the old folder.', 'Save' },
    delete = { 'Delete this profile?', 'Your settings do not change. A copy goes to the old folder.', 'Delete' },
    undo = { 'Undo the last change?', 'The add-ons that change close and open again.', 'Undo' },
}

-- In the place of the list of profiles while one is renamed.
local function keyboard(x, y, w, h)
    local top = heading(x + 10 * unit, y + 8 * unit, w - 20 * unit, 'New name')
    local left, wide = x + 10 * unit, w - 20 * unit

    text(left, top, renaming.buffer[1] .. (os.clock() % 1 < 0.5 and '_' or ''), C.white)
    top = top + 28 * unit

    local clicked = nil

    for r, row in ipairs(KEYS) do
        local kw, ky = wide / #row, top + (r - 1) * 32 * unit

        for c, key in ipairs(row) do
            local kx = left + (c - 1) * kw
            local on = r == renaming.row and c == renaming.col
            local label = key_label(key)

            draw:AddRectFilled({ kx + 1, ky }, { kx + kw - 1, ky + 28 * unit }, u32(on and C.button_on or C.button), 3)
            text(kx + (kw - width_of(label)) / 2, ky + 14 * unit - 7, label, on and C.pink or C.white)
            if on then draw:AddRect({ kx + 1, ky }, { kx + kw - 1, ky + 28 * unit }, u32(C.cursor), 3, 0, 2) end
            imgui.SetCursorScreenPos({ kx, ky })
            imgui.InvisibleButton('##mog_key_' .. r .. '_' .. c, { kw, 28 * unit })
            if imgui.IsItemClicked(0) then clicked = key end
        end
    end
    if clicked then press_key(clicked) end
end

-- The right side: what is being asked, the options of a profile, or the profile.
local function detail(profiles, x, y, w, h, moved)
    box(x, y, w, h)
    x, y, w = x + 12 * unit, y + 10 * unit, w - 24 * unit

    local bottom = y + h - 20 * unit

    if work.Busy() then
        local name, now, total = work.Progress()

        y = heading(x, y, w, 'Changing the settings')
        text(x, y + 6 * unit, name, C.white)
        text_right(x + w, y + 6 * unit, ('%d / %d'):format(now, total), C.dim)
        draw:AddRectFilled({ x, y + 30 * unit }, { x + w, y + 36 * unit }, u32(C.shade))
        draw:AddRectFilled({ x, y + 30 * unit }, { x + w * now / math.max(1, total), y + 36 * unit }, u32(C.gold))
        return
    end

    if note and os.clock() < note[2] then
        paragraph(x, bottom - 34 * unit, w, note[1], C.pink)
        bottom = bottom - 44 * unit
    end

    if renaming then
        y = heading(x, y, w, 'New name of ' .. renaming.name)
        imgui.SetCursorScreenPos({ x, y + 6 * unit })
        imgui.PushItemWidth(w)
        local entered = imgui.InputText('##mog_name', renaming.buffer, 25, ImGuiInputTextFlags_EnterReturnsTrue or 0)

        imgui.PopItemWidth()
        text(x, y + 38 * unit, ('%d / 24'):format(#renaming.buffer[1]), C.dim)
        if entered then end_rename(true) end
        return
    end

    if ask then
        local question = QUESTIONS[ask.kind]

        y = heading(x, y, w, ask.name ~= '' and ask.name or 'Undo')
        y = paragraph(x, y + 4 * unit, w, question[1], C.white) + 4 * unit
        y = paragraph(x, y, w, question[2], C.dim) + 12 * unit
        buttons.Row(draw, x, y, { { 'cross', question[3] }, { 'circle', 'No' } })

        for i, one in ipairs({ { 0, true }, { w / 2, false } }) do
            imgui.SetCursorScreenPos({ x + one[1], y - 4 * unit })
            imgui.InvisibleButton('##mog_answer_' .. i, { w / 2, 26 * unit })
            if imgui.IsItemClicked(0) then
                if one[2] then answer_yes() else ask = nil end
                return
            end
        end
        return
    end

    if menu then
        y = heading(x, y, w, menu.name)

        local _, over, clicked = lines('option', #MENU, menu.at, true, 0, x - 10 * unit, y, w + 20 * unit, #MENU * 28 * unit, function(i, lx, ly, _, on)
            text(lx, ly, MENU[i], on and C.pink or C.white)
        end)

        if moved and over then menu.at = over end
        if clicked then pick(menu.name, clicked) end
        return
    end

    if page == 'options' then
        y = heading(x, y, w, OPTIONS[option_at].label())
        paragraph(x, y + 4 * unit, w, OPTIONS[option_at].about, C.white)
        return
    end

    local one = profiles[at - 1]
    local screen = api.screen()

    -- What was left out is of the profile it was chosen on.
    if one and one.name ~= M.skip_of then M.skip, M.skip_of = {}, one.name end

    if one == nil then
        y = heading(x, y, w, 'A new profile')
        y = paragraph(x, y + 4 * unit, w, 'Keeps the settings of the add-ons you have open: colors, places, sizes and options. Any character can use it.', C.white)
        y = paragraph(x, y + 6 * unit, w, 'Missions, quests and items are of each character and are left out. The hotbar is never changed.', C.dim) + 8 * unit
        text(x, y, 'From', C.dim)
        text(x + 80 * unit, y, store.CharName(source or store.Me() or '?'), C.white)
        return
    end

    y = heading(x, y, w, one.name)
    for _, pair in ipairs({
        { 'From', store.CharName(one.char) }, { 'Saved', one.saved }, { 'Screen', ('%d x %d'):format(one.width, one.height) },
    }) do
        text(x, y, pair[1], C.dim)
        text(x + 80 * unit, y, pair[2], C.white)
        y = y + 20 * unit
    end
    if screen and (screen[1] ~= one.width or screen[2] ~= one.height) then
        text(x, y, ('It will be fitted to %d x %d.'):format(screen[1], screen[2]), C.gold)
        y = y + 20 * unit
    end

    y = heading(x, y + 6 * unit, w, ('Add-ons (%d)'):format(#one.addons))

    local over, clicked

    side_at = math.max(1, math.min(side_at, #one.addons))
    side_scroll, over, clicked = lines('addon', #one.addons, side_at, side, side_scroll, x - 10 * unit, y, w + 20 * unit, bottom - y, function(i, lx, ly, _, on)
        local name = one.addons[i]
        local used = not M.skip[name:lower()]
        local s = 14 * unit

        draw:AddRect({ lx, ly }, { lx + s, ly + s }, u32(C.line), 2, 0, 1)
        if used then draw:AddRectFilled({ lx + 3 * unit, ly + 3 * unit }, { lx + s - 3 * unit, ly + s - 3 * unit }, u32(C.gold), 1) end
        text(lx + s + 8 * unit, ly, name, on and C.pink or used and C.white or C.dim)
    end)

    if moved and over then side, side_at = true, over end
    if clicked then
        local key = one.addons[clicked]:lower()

        M.skip[key] = not M.skip[key] or nil
    end
end

local function hints()
    if work.Busy() then return { { 'Wait', '' } } end
    if renaming then
        return { { 'dpad', 'Letter' }, { 'cross', 'Type' }, { 'square', 'Erase' }, { 'triangle', 'Aa' }, { 'circle', 'Cancel' } }
    end
    if ask then return { { 'cross', QUESTIONS[ask.kind][3] }, { 'circle', 'No' } } end
    if menu then return { { 'updown', 'Option' }, { 'cross', 'OK' }, { 'circle', 'Back' } } end
    if page == 'options' then
        return { { 'updown', 'Option' }, { 'cross', 'Change' }, { 'L1', '' }, { 'R1', 'Profiles' }, { 'circle', 'Close' } }
    end
    if side then return { { 'updown', 'Add-on' }, { 'cross', 'Use or leave out' }, { 'circle', 'Back' } } end
    if at == 1 then return { { 'updown', 'Profile' }, { 'cross', 'Save' }, { 'L1', '' }, { 'R1', 'Options' }, { 'circle', 'Close' } } end
    return {
        { 'updown', 'Profile' }, { 'cross', 'Apply' }, { 'square', 'More' }, { 'leftright', 'Add-ons' },
        { 'L1', '' }, { 'R1', 'Options' }, { 'circle', 'Close' },
    }
end

local mouse_at = nil

local function body(width, pad, body_h)
    ffxi.Backdrop(true)
    draw = imgui.GetWindowDrawList()

    local ox, oy = imgui.GetCursorScreenPos()
    local name = next_button()

    if name then on_button(name, store.Profiles()) end

    local profiles = store.Profiles()

    at = math.max(1, math.min(at, #profiles + 1))

    local mx, my = imgui.GetMousePos()
    local moved = mouse_at ~= nil and (math.abs(mx - mouse_at[1]) > 2 or math.abs(my - mouse_at[2]) > 2)
    local gap, left_w = 10 * unit, 330 * unit
    local free = not (ask or menu or renaming or work.Busy())
    local tab = tabs(ox, oy, left_w)

    mouse_at = { mx, my }
    if tab and free then page, side = tab, false end

    local ly, lh = oy + 28 * unit, body_h - 28 * unit
    local over, clicked, opened

    box(ox, ly, left_w, lh)

    if page == 'profiles' and renaming then
        keyboard(ox, ly, left_w, lh)
    elseif page == 'profiles' then
        local top = heading(ox + 10 * unit, ly + 8 * unit, left_w - 20 * unit, 'Profiles')

        scroll, over, clicked, opened = lines('profile', #profiles + 1, at, true, scroll, ox, top, left_w, ly + lh - 6 * unit - top, function(i, x, y, w, on)
            local one = profiles[i - 1]

            if one == nil then
                text(x, y, '+  Save my settings', on and C.pink or C.gold)
            else
                text(x, y, one.name, on and C.pink or C.white)
                text_right(x + w, y, ('%d x %d'):format(one.width, one.height), C.dim)
            end
        end)

        if free then
            if moved and over then at, side = over, false end
            if clicked == 1 then at = 1 save_new()
            elseif clicked then at, ask = clicked, { kind = 'apply', name = profiles[clicked - 1].name } end
            if opened and opened > 1 then at, menu = opened, { name = profiles[opened - 1].name, at = 1 } end
        end
    else
        local top = heading(ox + 10 * unit, ly + 8 * unit, left_w - 20 * unit, 'Options')
        local _

        _, over, clicked = lines('setting', #OPTIONS, option_at, true, 0, ox, top, left_w, ly + lh - 6 * unit - top, function(i, x, y, w, on)
            text(x, y, OPTIONS[i].label(), on and C.pink or C.white)
            text_right(x + w, y, OPTIONS[i].value(), C.gold)
        end)

        if free then
            if moved and over then option_at = over end
            if clicked then option_at = clicked OPTIONS[clicked].run() end
        end
    end

    detail(store.Profiles(), ox + left_w + gap, oy, width - pad * 2 - left_w - gap, body_h, moved)
    buttons.Center(draw, ox, oy + body_h + 10 * unit, width - pad * 2, hints())

    imgui.SetCursorScreenPos({ ox, oy })
    imgui.Dummy({ width - pad * 2, body_h + 28 * unit })
end

function M.Draw()
    if not M.visible[1] then
        queue, held = {}, nil
        return
    end

    local screen = api.screen()

    unit = math.max(imgui.GetTextLineHeight() / 15, (screen and screen[2] or 1080) / 1500)

    local pad = 12 * unit
    local width, body_h = 760 * unit, 440 * unit

    imgui.SetNextWindowSize({ width, body_h + 62 * unit }, ImGuiCond_Always)
    if screen then
        imgui.SetNextWindowPos({ (screen[1] - width) / 2, (screen[2] - body_h) / 2.6 }, ImGuiCond_Appearing)
    end

    ffxi.Push()
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { pad, 8 * unit })

    local flags = bit.bor(
        ImGuiWindowFlags_NoResize or 0, ImGuiWindowFlags_NoSavedSettings or 0, ImGuiWindowFlags_NoScrollbar or 0,
        ImGuiWindowFlags_NoScrollWithMouse or 0, ImGuiWindowFlags_NoCollapse or 0, ImGuiWindowFlags_NoDocking or 0
    )
    local ok, why = true, nil

    if imgui.Begin('Mog Profiles##mogprofiles', M.visible, flags) then
        ok, why = pcall(body, width, pad, body_h)
    end
    imgui.End()
    imgui.PopStyleVar(1)
    ffxi.Pop()

    if not ok then error(why, 0) end
end

return M
