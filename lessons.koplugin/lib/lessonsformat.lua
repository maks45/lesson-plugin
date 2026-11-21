local json = require("json")

local IlbFormat = {}
local FORMAT_VERSION = "3.0"
local MAX_COMPONENT_DEPTH = 10
local STATISTICS_SECTIONS = {
    week_title = true,
    legend = true,
    chart = true,
    week_navigation = true,
    task_list = true,
}
local STYLE_RANGES = {
    task = {
        content_font_size = { 12, 72 },
        heading_font_size = { 12, 72 },
        option_font_size = { 12, 72 },
        content_padding = { 0, 48 },
        spacing = { 0, 64 },
        option_padding = { 0, 48 },
        option_margin = { 0, 32 },
        border_width = { 0, 8 },
    },
    statistics = {
        title_font_size = { 12, 72 },
        body_font_size = { 12, 72 },
        small_font_size = { 12, 72 },
        content_padding = { 0, 48 },
        section_spacing = { 0, 64 },
        chart_height = { 100, 500 },
        axis_width = { 24, 160 },
        bar_width_percent = { 20, 100 },
        row_padding = { 0, 24 },
        border_width = { 0, 8 },
        legend_spacing = { 0, 32 },
        hatch_width = { 1, 12 },
    },
}

local DEFAULTS = {
    task_failed = {
        title = "Wrong answer",
        text = "Wrong answer",
        buttons = { "Try again", "Skip" },
    },
    task_done = {
        title = "Well done",
        text = "Task completed.",
        buttons = { "Continue" },
    },
    err_task_unsupported = {
        title = "Error",
        text = "This task type is not supported.",
        buttons = { "OK" },
    },
}

local function safe_decode(str)
    if type(str) ~= "string" then return nil end
    local ok, value = pcall(json.decode, str)
    if ok then return value end
    return nil
end

local function isNonemptyString(value)
    return type(value) == "string" and value:match("%S") ~= nil
end

local function isNonnegativeInteger(value)
    return type(value) == "number" and value >= 0 and value == math.floor(value)
end

local function isArray(value)
    if type(value) ~= "table" then return false end
    local count = 0
    for key in pairs(value) do
        if type(key) ~= "number" or key < 1 or key ~= math.floor(key) then
            return false
        end
        count = count + 1
    end
    return count == #value
end

local function isSafeRelativePath(path)
    if not isNonemptyString(path) or path:match("^/") or path:find("\\", 1, true) then
        return false
    end
    for segment in path:gmatch("[^/]+") do
        if segment == "." or segment == ".." or segment == "" then
            return false
        end
    end
    return not path:find("//", 1, true)
end

local function copyTable(source)
    local result = {}
    for key, value in pairs(source or {}) do
        if type(value) == "table" then
            result[key] = copyTable(value)
        else
            result[key] = value
        end
    end
    return result
end

local function pluginDirectory()
    local source = debug.getinfo(1, "S").source
    local path = source:match("^@(.+)$")
    return path and path:match("^(.*)/[^/]+$") or nil
end

function IlbFormat.loadBundledJson(filename)
    if filename ~= "default_styles.json" and filename ~= "default_statistics.json" then
        return nil
    end
    local directory = pluginDirectory()
    if not directory then return nil end
    local file = io.open(directory .. "/" .. filename, "rb")
    if not file then return nil end
    local raw = file:read("*a")
    file:close()
    local value = safe_decode(raw)
    if type(value) == "table" then return value end
    return nil
end

function IlbFormat.parseManifest(str)
    local manifest = safe_decode(str)
    if type(manifest) ~= "table" then return nil, "manifest is not a JSON object" end
    if manifest.format ~= "ilb" then return nil, 'format must be "ilb"' end
    if manifest.version ~= FORMAT_VERSION then
        return nil, 'version must be "' .. FORMAT_VERSION .. '"'
    end
    if not isArray(manifest.tasks) then return nil, "tasks must be an array" end
    if not isArray(manifest.chapters or {}) then return nil, "chapters must be an array" end
    if manifest.retry_count ~= nil and not isNonnegativeInteger(manifest.retry_count) then
        return nil, "retry_count must be a nonnegative integer"
    end
    for index, entry in ipairs(manifest.tasks) do
        if type(entry) ~= "table" or not isNonemptyString(entry.id) then
            return nil, "tasks[" .. index .. "] needs a non-empty id"
        end
        if entry.type ~= "json_task" then
            return nil, 'tasks[' .. index .. '].type must be "json_task"'
        end
        if type(entry.file) ~= "string" or not entry.file:lower():match("%.json$") then
            return nil, "tasks[" .. index .. "].file must use the .json extension"
        end
        if entry.mandatory ~= nil and type(entry.mandatory) ~= "boolean" then
            return nil, "tasks[" .. index .. "].mandatory must be a boolean"
        end
    end
    return manifest
end

function IlbFormat.parseTask(str)
    local task = safe_decode(str)
    if type(task) == "table" then return task end
    return nil
end

local function validateBlocks(blocks, components, owner, stack, depth)
    if not isArray(blocks) then return false, owner .. " content must be an array" end
    for index, block in ipairs(blocks) do
        local location = owner .. ".content[" .. index .. "]"
        if type(block) ~= "table" then return false, location .. " must be an object" end
        if block.type == "text" or block.type == "heading" then
            if not isNonemptyString(block.text) then
                return false, location .. ".text must be a non-empty string"
            end
            if block.role ~= nil and block.role ~= "instruction" and block.role ~= "question" and block.role ~= "body" then
                return false, location .. ".role is unsupported"
            end
            for key in pairs(block) do
                if key ~= "type" and key ~= "text" and key ~= "role" then
                    return false, location .. " has unsupported field " .. tostring(key)
                end
            end
        elseif block.type == "component" then
            local id = block.id
            if not isSafeRelativePath(id) or id:lower():match("%.json$") then
                return false, location .. ".id must be a safe component id without a .json suffix"
            end
            for key in pairs(block) do
                if key ~= "type" and key ~= "id" then
                    return false, location .. " has unsupported field " .. tostring(key)
                end
            end
            if not components or type(components[id]) ~= "table" then
                return false, location .. " references missing component " .. id
            end
            if depth >= MAX_COMPONENT_DEPTH then
                return false, "component nesting exceeds " .. MAX_COMPONENT_DEPTH
            end
            if stack[id] then return false, "cyclic component reference: " .. id end
            stack[id] = true
            local ok, err = validateBlocks(components[id].content, components, id, stack, depth + 1)
            stack[id] = nil
            if not ok then return false, err end
        else
            return false, location .. '.type must be "text", "heading", or "component"'
        end
    end
    return true
end

function IlbFormat.parseComponent(str)
    local component = safe_decode(str)
    if type(component) ~= "table" or not isArray(component.content) then return nil end
    for key in pairs(component) do
        if key ~= "content" then return nil end
    end
    return component
end

function IlbFormat.validateComponents(components)
    for id, component in pairs(components or {}) do
        if not isSafeRelativePath(id) or id:lower():match("%.json$") then
            return false, "unsafe component id: " .. tostring(id)
        end
        if type(component) ~= "table" then return false, "invalid component: " .. tostring(id) end
        local ok, err = validateBlocks(component.content, components, id, { [id] = true }, 1)
        if not ok then return false, err end
    end
    return true
end

function IlbFormat.validateTask(task, components)
    if type(task) ~= "table" then return false, "task is not an object" end
    for key in pairs(task) do
        if key ~= "kind" and key ~= "content" and key ~= "options" and key ~= "settings" then
            return false, "unsupported task field: " .. tostring(key)
        end
    end
    if task.kind ~= "single_choice" and task.kind ~= "multiple_choice" and task.kind ~= "matching" then
        return false, "unsupported task kind"
    end
    local ok, err = validateBlocks(task.content, components, "task", {}, 0)
    if not ok then return false, err end
    if not isArray(task.options) or #task.options == 0 then
        return false, "task options must be a non-empty array"
    end
    if type(task.settings) ~= "table" then return false, "task settings must be an object" end
    for key in pairs(task.settings) do
        if key ~= "retry_count" and key ~= "show_correct_answers" and key ~= "mandatory" then
            return false, "unsupported task setting: " .. tostring(key)
        end
    end
    if task.settings.retry_count ~= nil and not isNonnegativeInteger(task.settings.retry_count) then
        return false, "retry_count must be a nonnegative integer"
    end
    for _, key in ipairs({ "show_correct_answers", "mandatory" }) do
        if task.settings[key] ~= nil and type(task.settings[key]) ~= "boolean" then
            return false, key .. " must be a boolean"
        end
    end

    local option_ids = {}
    local correct_count = 0
    local pairs_by_match = {}
    for index, option in ipairs(task.options) do
        if type(option) ~= "table" then return false, "option " .. index .. " must be an object" end
        local required = task.kind == "matching" and { "id", "text", "match", "side" } or { "id", "text", "correct" }
        local allowed = {}
        for _, key in ipairs(required) do allowed[key] = true end
        for key in pairs(option) do
            if not allowed[key] then return false, "option " .. index .. " has unsupported field " .. tostring(key) end
        end
        for _, key in ipairs(required) do
            if option[key] == nil then return false, "option " .. index .. " is missing " .. key end
        end
        if not isNonemptyString(option.id) or option_ids[option.id] then
            return false, "option ids must be non-empty and unique"
        end
        option_ids[option.id] = true
        if not isNonemptyString(option.text) then return false, "option text must be non-empty" end
        if task.kind == "matching" then
            if not isNonemptyString(option.match) then return false, "matching option needs a match key" end
            if option.side ~= "left" and option.side ~= "right" then return false, "matching side must be left or right" end
            pairs_by_match[option.match] = pairs_by_match[option.match] or { left = 0, right = 0 }
            pairs_by_match[option.match][option.side] = pairs_by_match[option.match][option.side] + 1
        else
            if type(option.correct) ~= "boolean" then return false, "choice option correct must be a boolean" end
            if option.correct then correct_count = correct_count + 1 end
        end
    end
    if task.kind == "single_choice" and correct_count ~= 1 then
        return false, "single_choice requires exactly one correct option"
    end
    if task.kind == "multiple_choice" and correct_count < 2 then
        return false, "multiple_choice requires at least two correct options"
    end
    if task.kind == "matching" then
        for match, sides in pairs(pairs_by_match) do
            if sides.left ~= 1 or sides.right ~= 1 then
                return false, 'match "' .. match .. '" needs exactly one left and one right option'
            end
        end
    end
    return true
end

function IlbFormat.expandContent(content, components)
    local result = {}
    local function append(blocks)
        for _, block in ipairs(blocks or {}) do
            if block.type == "component" then
                append(components[block.id].content)
            else
                table.insert(result, block)
            end
        end
    end
    append(content)
    return result
end

function IlbFormat.parseStatistics(str, defaults)
    if str == nil then return copyTable(defaults or {}) end
    local statistics = safe_decode(str)
    if type(statistics) ~= "table" or not isArray(statistics.sections) then
        return nil, "statistics sections must be an array"
    end
    for key in pairs(statistics) do
        if key ~= "sections" then return nil, "unsupported statistics field: " .. tostring(key) end
    end
    local seen = {}
    for _, section in ipairs(statistics.sections) do
        if not STATISTICS_SECTIONS[section] then return nil, "unsupported statistics section: " .. tostring(section) end
        if seen[section] then return nil, "duplicate statistics section: " .. section end
        seen[section] = true
    end
    return statistics
end

local function validateStyleGroup(group, values)
    if type(values) ~= "table" then return false, group .. " styles must be an object" end
    local ranges = STYLE_RANGES[group]
    for key, value in pairs(values) do
        local range = ranges[key]
        if range then
            if type(value) ~= "number" or value ~= value or value < range[1] or value > range[2] then
                return false, group .. "." .. key .. " is out of range"
            end
        elseif group == "statistics" and key == "passed_pattern" then
            if value ~= "outline" and value ~= "solid" then
                return false, 'statistics.passed_pattern must be "outline" or "solid"'
            end
        elseif group == "statistics" and key == "failed_pattern" then
            if value ~= "hatched" and value ~= "solid" then
                return false, 'statistics.failed_pattern must be "hatched" or "solid"'
            end
        else
            return false, "unsupported " .. group .. " style: " .. tostring(key)
        end
    end
    return true
end

function IlbFormat.parseStyles(str, defaults)
    local styles = {}
    for group, values in pairs(defaults or {}) do
        styles[group] = copyTable(values)
    end
    if str == nil then return styles end
    local overrides = safe_decode(str)
    if type(overrides) ~= "table" then return nil, "styles must be a JSON object" end
    for group, values in pairs(overrides) do
        if not STYLE_RANGES[group] then return nil, "unsupported style group: " .. tostring(group) end
        local ok, err = validateStyleGroup(group, values)
        if not ok then return nil, err end
        styles[group] = styles[group] or {}
        for key, value in pairs(values) do
            styles[group][key] = value
        end
    end
    for group, values in pairs(styles) do
        local ok, err = validateStyleGroup(group, values)
        if not ok then return nil, err end
    end
    return styles
end

function IlbFormat.parseMetadata(str)
    local metadata = safe_decode(str)
    return type(metadata) == "table" and metadata or {}
end

function IlbFormat.parseMessages(str)
    local data = safe_decode(str)
    local by_id = {}
    if type(data) == "table" and type(data.messages) == "table" then
        for _, message in ipairs(data.messages) do
            if type(message) == "table" and isNonemptyString(message.id) then
                by_id[message.id] = message
            end
        end
    end
    return by_id
end

function IlbFormat.parseStrings(str)
    local data = safe_decode(str)
    if type(data) ~= "table" then return {} end
    if type(data.strings) == "table" then data = data.strings end
    local result = {}
    for key, value in pairs(data) do
        result[key] = value
    end
    return result
end

function IlbFormat.getString(strings, id, default)
    if type(strings) == "table" and strings[id] ~= nil then
        return tostring(strings[id])
    end
    return default
end

function IlbFormat.resolveRetryCount(task, manifest)
    local settings = type(task.settings) == "table" and task.settings or {}
    if type(settings.retry_count) == "number" then return settings.retry_count end
    if manifest and type(manifest.retry_count) == "number" then return manifest.retry_count end
    return 0
end

function IlbFormat.getMessage(messages, id)
    return (messages and messages[id]) or DEFAULTS[id] or { title = "", text = "", buttons = { "OK" } }
end

return IlbFormat
