local ButtonDialog = require("ui/widget/buttondialog")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")

local IlbFormat = require("lib/lessonsformat")
local Progress = require("lib/progress")

local function normalizeArchivePath(path)
    if type(path) ~= "string" or path == "" then return nil end
    local normalized = path:gsub("\\", "/")
    if normalized:match("^/") or normalized:find("//", 1, true) then return nil end
    for segment in normalized:gmatch("[^/]+") do
        if segment == "." or segment == ".." then return nil end
    end
    return normalized
end

local function getEpubContent(content, path)
    local normalized = normalizeArchivePath(path)
    if not normalized then return nil, nil end
    local candidates = { normalized }
    if not normalized:match("^OEBPS/") then
        table.insert(candidates, "OEBPS/lessons/" .. normalized)
        table.insert(candidates, "OEBPS/" .. normalized)
    end
    for _, candidate in ipairs(candidates) do
        if content[candidate] then
            return content[candidate], candidate
        end
    end
    return nil, nil
end

local Ilb = WidgetContainer:extend{
    name = "lessons",
    fullname = _("Lessons"),
    manifest = nil,
    tasks = {},
    task_data = {},
    messages = {},
    strings = {},
    components = {},
    statistics_config = nil,
    styles = nil,
    progress = nil,
    statistics_widget = nil,
    _tasks_loaded = false,
    show_links = true,
}

function Ilb:init()
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end
    if self.ui and self.ui.link then
        self:setupLinkHandling()
    end
end

function Ilb:addToMainMenu(menu_items)
    menu_items.lessons = {
        text = self.fullname,
        sub_item_table_func = function()
            return self:getMenuItems()
        end,
    }
end

function Ilb:getMenuItems()
    local items = {}
    table.insert(items, {
        text = _("Show lesson links"),
        checked_func = function() return self.show_links end,
        callback = function()
            self.show_links = not self.show_links
            local file = self.ui and self.ui.document and self.ui.document.file
            if file then
                local ds = require("docsettings"):open(file)
                ds:saveSetting("lessons_show_links", self.show_links)
                ds:flush()
            end
            self:applyLessonVisibility()
        end,
    })
    if self._tasks_loaded and self.tasks and #self.tasks > 0 then
        table.insert(items, {
            text = _("Tasks"),
            callback = function() self:showTaskList() end,
        })
        table.insert(items, {
            text = _("Statistics"),
            callback = function() self:showStatistics() end,
        })
        if self.progress and self.progress:getTopFailedId() then
            table.insert(items, {
                text = _("Repeat failed task"),
                callback = function() self:repeatFailedTask() end,
            })
        end
        if self.progress and self.progress:getTopPassedId() then
            table.insert(items, {
                text = _("Repeat passed task"),
                callback = function() self:repeatPassedTask() end,
            })
        end
        table.insert(items, {
            text = _("Reset progress"),
            callback = function() self:resetProgress() end,
        })
    elseif self._tasks_loaded then
        table.insert(items, {
            text = _("No tasks in this book"),
            callback = function() end,
        })
    end
    return items
end

function Ilb:setupLinkHandling()
    local link = self.ui.link
    if not link then
        logger.warn("lessons: no ui.link at init")
        return
    end
    link:registerScheme("lessons")
    logger.info("lessons: registered lessons scheme")
    local orig_onGotoLink = link.onGotoLink
    link.onGotoLink = function(self_link, link, neglect, allow)
        local url = nil
        if type(link) == "table" then
            url = link.uri or link.xpointer or link.href
        elseif type(link) == "string" then
            url = link
        end
        url = tostring(url or "")
        logger.info("lessons: onGotoLink url=", url)
        local action = url:match("lessons:(%w+)")
        local task_id = url:match("lessons:.*[?&]id=([^&]+)")
        if action == "task" and task_id then
            logger.info("lessons: opening task", task_id)
            self:openTask(task_id)
            return true
        end
        if action == "statistics" then
            self:showStatistics()
            return true
        end
        local passed_actions = { repeat_passed = true, retry_passed = true, passed = true }
        local failed_actions = { repeat_failed = true, retry_failed = true, failed = true, ["repeat"] = true }
        if passed_actions[action] then
            logger.info("lessons: repeating passed task")
            self:repeatPassedTask()
            return true
        elseif failed_actions[action] then
            logger.info("lessons: repeating failed task")
            self:repeatFailedTask()
            return true
        end
        return orig_onGotoLink(self_link, link, neglect, allow)
    end
    local original = link.onGoToExternalLink
    link.onGoToExternalLink = function(reader_link, link_url)
        logger.info("lessons: onGoToExternalLink url=", tostring(link_url))
        local action = tostring(link_url or ""):match("lessons:(%w+)")
        local task_id = tostring(link_url or ""):match("lessons:.*[?&]id=([^&]+)")
        if action == "task" and task_id then
            logger.info("lessons: opening task", task_id)
            self:openTask(task_id)
            return true
        end
        if action == "statistics" then
            self:showStatistics()
            return true
        end
        local passed_actions = { repeat_passed = true, retry_passed = true, passed = true }
        local failed_actions = { repeat_failed = true, retry_failed = true, failed = true, ["repeat"] = true }
        if passed_actions[action] then
            logger.info("lessons: repeating passed task")
            self:repeatPassedTask()
            return true
        elseif failed_actions[action] then
            logger.info("lessons: repeating failed task")
            self:repeatFailedTask()
            return true
        end
        return original(reader_link, link_url)
    end
end

function Ilb:loadTasksFromEpub(file)
    local Archiver = require("ffi/archiver")
    local arc = Archiver.Reader:new()
    if not arc:open(file) then
        logger.warn("lessons: cannot open archive", file)
        return false
    end
    local content = {}
    for entry in arc:iterate() do
        if entry.mode == "file" then
            local data = arc:extractToMemory(entry.path)
            if data then content[entry.path] = data end
        end
    end
    arc:close()

    local manifest_str = content["OEBPS/lessons/manifest.json"]
    if not manifest_str then
        logger.warn("lessons: missing OEBPS/lessons/manifest.json")
        return false
    end
    local m, manifest_error = IlbFormat.parseManifest(manifest_str)
    if not m then
        logger.warn("lessons: bad manifest", manifest_error)
        return false
    end

    self.manifest = m
    self.title = m.title
    self.tasks = {}
    self.task_data = {}
    self.components = {}
    for path, raw in pairs(content) do
        local id = path:match("^OEBPS/lessons/components/(.+)%.json$")
        if id then
            local component = IlbFormat.parseComponent(raw)
            if component then
                self.components[id] = component
            else
                logger.warn("lessons: invalid JSON component", path)
            end
        end
    end
    local components_ok, components_error = IlbFormat.validateComponents(self.components)
    if not components_ok then
        logger.warn("lessons: invalid components", components_error)
        self.components = {}
    end
    for _, entry in ipairs(m.tasks) do
        local raw, task_path = getEpubContent(content, entry.file)
        if not task_path or not task_path:match("^OEBPS/lessons/tasks/.+%.json$") then
            logger.warn("lessons: unsafe or missing JSON task resource", tostring(entry.file))
        else
            local data = IlbFormat.parseTask(raw)
            local valid, task_error = IlbFormat.validateTask(data, self.components)
            if valid then
                data.content = IlbFormat.expandContent(data.content, self.components)
                self.task_data[entry.id] = data
                table.insert(self.tasks, entry)
            else
                logger.warn("lessons: invalid task", entry.id, task_error)
            end
        end
    end

    local meta = IlbFormat.parseMetadata(content["OEBPS/lessons/metadata.json"])
    self.native_language = meta.native_language
    self.target_language = meta.target_language
    self.messages = IlbFormat.parseMessages(content["OEBPS/lessons/messages.json"])
    self.strings = IlbFormat.parseStrings(content["OEBPS/lessons/strings.json"])

    local default_statistics = IlbFormat.loadBundledJson("default_statistics.json") or {
        sections = { "week_title", "legend", "chart", "week_navigation", "task_list" },
    }
    local statistics_raw = content["OEBPS/lessons/statistics.json"]
    local statistics_error
    self.statistics_config, statistics_error = IlbFormat.parseStatistics(statistics_raw, default_statistics)
    if not self.statistics_config then
        logger.warn("lessons: invalid statistics.json", statistics_error)
        self.statistics_config = default_statistics
    end

    local default_styles = IlbFormat.loadBundledJson("default_styles.json") or {}
    local styles_error
    self.styles, styles_error = IlbFormat.parseStyles(content["OEBPS/lessons/styles.json"], default_styles)
    if not self.styles then
        logger.warn("lessons: invalid styles.json", styles_error)
        self.styles = IlbFormat.parseStyles(nil, default_styles) or {}
    end

    self._tasks_loaded = true
    logger.info("lessons: loaded", #self.tasks, "tasks")
    return true
end

function Ilb:onReadSettings(config)
    if not self.ui or not self.ui.document then return end
    local file = self.ui.document.file
    if not (file and tostring(file):lower():match("%.epub$")) then return end
    if self._tasks_loaded then return end
    if not self:loadTasksFromEpub(file) then return end
    local ds = require("docsettings"):open(file)
    self.show_links = (ds:readSetting("lessons_show_links") ~= false)
    self:applyLessonVisibility()
    if not self.progress then
        self.progress = Progress:new(file)
    end
end

function Ilb:onReaderReady()
    local file = self.ui.document.file
    local is_epub = file and tostring(file):lower():match("%.epub$")
    if not is_epub then return end
    if not self._tasks_loaded then
        self:loadTasksFromEpub(file)
    end
    if not self.progress then
        self.progress = Progress:new(file)
    end
    local ds = require("docsettings"):open(file)
    if ds:readSetting("lessons_show_links") ~= nil then
        self.show_links = (ds:readSetting("lessons_show_links") ~= false)
    end
    self:applyLessonVisibility()
end

function Ilb:applyLessonVisibility()
    if not self.ui or not self.ui.document then return end
    local file = self.ui.document.file
    local css_file = (self.ui.typeset and self.ui.typeset.css) or self.ui.document.default_css
    if not css_file then return end
    local tweaks = ""
    if self.ui.styletweak and self.ui.styletweak.getCssText then
        tweaks = self.ui.styletweak:getCssText() or ""
    end
    local rule = self.show_links and "\n.ilb-btn { display: inline-block !important; }" or "\n.ilb-btn { display: none !important; }"
    self.ui.document:setStyleSheet(css_file, tweaks .. rule)
    UIManager:setDirty(self.ui, "full")
end

function Ilb:onCloseDocument()
    self.progress = nil
    self.statistics_widget = nil
    self.statistics_config = nil
    self.styles = nil
    self.manifest = nil
    self.tasks = {}
    self.task_data = {}
    self.messages = {}
    self.strings = {}
    self.components = {}
    self._tasks_loaded = false
end

function Ilb:openTask(task_id)
    local entry
    for _, t in ipairs(self.tasks) do
        if t.id == task_id then entry = t end
    end
    if not entry then return end

    local data = self.task_data[task_id]
    if not data then
        logger.warn("lessons: no JSON task data for", task_id)
        return
    end

    local retry = IlbFormat.resolveRetryCount(data, self.manifest)

    local next_task_id = nil
    for i, t in ipairs(self.tasks) do
        if t.id == task_id and i < #self.tasks then
            next_task_id = self.tasks[i + 1].id
            break
        end
    end

    local WidgetClass
    local ok, mod = pcall(require, "lib/taskwidget")
    if not ok then
        logger.err("lessons: failed to load taskwidget: " .. tostring(mod))
        UIManager:show(InfoMessage:new{ text = "taskwidget load error: " .. tostring(mod) })
        return
    end
    WidgetClass = mod

    UIManager:show(WidgetClass:new{
        entry = entry,
        data = data,
        mandatory = ((entry.mandatory == true) or (data.settings.mandatory == true)) and not (self.progress and self.progress:isPassed(entry.id)),
        retry_count = retry,
        next_task_id = next_task_id,
        open_task = function(id) self:openTask(id) end,
        repeat_chapter = function() self:repeatChapter() end,
        get_message = function(id) return IlbFormat.getMessage(self.messages, id) end,
        get_string = function(id, default) return IlbFormat.getString(self.strings, id, default) end,
        styles = self.styles,
        on_pass = function(id) if self.progress then self.progress:markPassed(id) end end,
        on_fail = function(id) if self.progress then self.progress:markFailed(id) end end,
        on_close = function() end,
    })
end

function Ilb:repeatFailedTask()
    if not self.progress then
        UIManager:show(InfoMessage:new{ text = _("No progress data."), timeout = 2 })
        return
    end
    local id = self.progress:getTopFailedId()
    if not id then
        UIManager:show(InfoMessage:new{ text = _("No failed tasks."), timeout = 2 })
        return
    end
    self:openTask(id)
end

function Ilb:repeatPassedTask()
    if not self.progress then
        UIManager:show(InfoMessage:new{ text = _("No progress data."), timeout = 2 })
        return
    end
    local id = self.progress:getTopPassedId()
    if not id then
        UIManager:show(InfoMessage:new{ text = _("No passed tasks."), timeout = 2 })
        return
    end
    self:openTask(id)
end

function Ilb:repeatChapter()
    local ui = self.ui
    if ui and ui.rolling and type(ui.rolling.gotoPage) == "function" then
        ui.rolling:gotoPage(1)
    elseif ui and ui.document and type(ui.document.gotoPage) == "function" then
        ui.document:gotoPage(1)
    end
    UIManager:setDirty(ui, "full")
end

function Ilb:showTaskList()
    local buttons = {}
    for _, t in ipairs(self.tasks) do
        local status = (self.progress and self.progress:isPassed(t.id)) and " ✓" or ""
        table.insert(buttons, {{
            text = (t.title or t.id) .. status,
            callback = function()
                UIManager:close(self.list_dialog)
                self:openTask(t.id)
            end,
        }})
    end
    if #buttons == 0 then
        UIManager:show(InfoMessage:new{ text = _("No tasks.") })
        return
    end
    self.list_dialog = ButtonDialog:new{
        title = _("Tasks"),
        buttons = buttons,
    }
    UIManager:show(self.list_dialog)
end

function Ilb:showStatistics(week_start)
    if not self.progress then
        UIManager:show(InfoMessage:new{ text = _("No progress data."), timeout = 2 })
        return
    end

    local ok, WidgetClass = pcall(require, "lib/statisticswidget")
    if not ok then
        logger.err("lessons: failed to load statisticswidget: " .. tostring(WidgetClass))
        UIManager:show(InfoMessage:new{ text = "statisticswidget load error: " .. tostring(WidgetClass) })
        return
    end

    local widget
    widget = WidgetClass:new{
        tasks = self.tasks,
        progress = self.progress,
        week_start = week_start,
        statistics_config = self.statistics_config,
        styles = self.styles,
        open_task = function(id)
            UIManager:close(widget)
            self:openTask(id)
        end,
        on_week_change = function(next_week_start)
            UIManager:close(widget)
            self:showStatistics(next_week_start)
        end,
    }
    self.statistics_widget = widget
    UIManager:show(widget)
end

function Ilb:resetProgress()
    if self.progress then
        self.progress:reset()
    end
    UIManager:show(InfoMessage:new{ text = _("Progress reset."), timeout = 2 })
end

return Ilb
