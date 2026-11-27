local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local _ = require("gettext")
local logger = require("logger")

local Screen = Device.screen
local StatisticsWidget = InputContainer:extend{}

local DEFAULT_SECTIONS = { "week_title", "legend", "chart", "week_navigation", "task_list" }

local BarSegment = Widget:extend{}

function BarSegment:getSize()
    return self.dimen
end

function BarSegment:paintTo(bb, x, y)
    local width = self.dimen.w
    local height = self.dimen.h
    local border = self.border_width or 0
    bb:paintRect(x, y, width, height, Blitbuffer.COLOR_WHITE)
    if width > border * 2 and height > border * 2 then
        if self.pattern == "hatched" then
            bb:hatchRect(x + border, y + border, width - border * 2, height - border * 2,
                self.hatch_width, Blitbuffer.COLOR_BLACK)
        elseif self.pattern == "solid" then
            bb:paintRect(x + border, y + border, width - border * 2, height - border * 2,
                self.fill_color or Blitbuffer.COLOR_DARK_GRAY)
        end
    end
    if border > 0 then
        bb:paintBorder(x, y, width, height, border, Blitbuffer.COLOR_BLACK)
    end
end

local function startOfWeek(timestamp)
    -- @assume date: table
    local date = os.date("*t", timestamp or os.time())
    date.day = date.day - ((date.wday + 5) % 7)
    date.hour = 12
    date.min = 0
    date.sec = 0
    return os.time(date)
end

local function shiftDate(timestamp, days)
    -- @assume date: table
    local date = os.date("*t", timestamp)
    date.day = date.day + days
    date.hour = 12
    date.min = 0
    date.sec = 0
    return os.time(date)
end

local function styleValue(styles, key, default)
    local value = styles and styles[key]
    if type(value) ~= "number" then return default end
    return value
end

local function countById(records)
    local counts = {}
    for _, record in ipairs(records or {}) do
        local id = type(record) == "table" and record.id or record
        if id then
            local count = type(record) == "table" and tonumber(record.count) or 1
            counts[id] = (counts[id] or 0) + math.max(0, count or 1)
        end
    end
    return counts
end

function StatisticsWidget:init()
    self.tasks = self.tasks or {}
    self.progress = self.progress or { passed = {}, failed = {} }
    self.open_task = self.open_task or function(task_id) end
    self.on_week_change = self.on_week_change or function(week_start) end
    self.week_start = startOfWeek(self.week_start)
    self.current_week_start = startOfWeek(os.time())
    self.statistics_config = self.statistics_config or { sections = DEFAULT_SECTIONS }
    self.statistics_styles = self.styles and self.styles.statistics or {}
    self.dimen = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() }
    self:rebuild()
end

function StatisticsWidget:getTasksSorted()
    local passed = countById(self.progress.passed)
    local failed = countById(self.progress.failed)
    local tasks = {}
    for index, task in ipairs(self.tasks) do
        local task_failed = failed[task.id] or 0
        local task_passed = passed[task.id] or 0
        if task_failed > 0 or task_passed > 0 then
            table.insert(tasks, {
                id = task.id,
                title = task.title or task.id,
                failed = task_failed,
                passed = task_passed,
                order = index,
            })
        end
    end
    table.sort(tasks, function(a, b)
        if a.failed ~= b.failed then return a.failed > b.failed end
        return a.order < b.order
    end)
    return tasks
end

function StatisticsWidget:getWeekDays()
    local days = {}
    local maximum = 0
    for index = 1, 7 do
        local timestamp = shiftDate(self.week_start, index - 1)
        -- @assume date: table
        local date = os.date("%Y-%m-%d", timestamp)
        local passed, failed = self.progress:getDailyOutcomes(date)
        local total = passed + failed
        maximum = math.max(maximum, total)
        days[index] = {
            weekday = os.date("%a", timestamp),
            -- @assume date: string
        date = os.date("%d %b", timestamp):gsub("^0", ""),
            passed = passed,
            failed = failed,
            total = total,
        }
    end
    return days, maximum
end

function StatisticsWidget:buildWeekTitle(width)
    local end_date = shiftDate(self.week_start, 6)
    return TextBoxWidget:new{
        text = os.date("%d %b %Y", self.week_start) .. " - " .. os.date("%d %b %Y", end_date),
        face = Font:getFace("infofont", styleValue(self.statistics_styles, "title_font_size", 18)),
        bold = true,
        width = width,
        alignment = "center",
        line_height = 0.2,
    }
end

function StatisticsWidget:buildSwatch(pattern)
    local size = Screen:scaleBySize(14)
    local border = Screen:scaleBySize(styleValue(self.statistics_styles, "border_width", 1))
    return BarSegment:new{
        dimen = Geom:new{ w = size, h = size },
        pattern = pattern,
        fill_color = Blitbuffer.COLOR_DARK_GRAY,
        border_width = border,
        hatch_width = Screen:scaleBySize(styleValue(self.statistics_styles, "hatch_width", 4)),
    }
end

function StatisticsWidget:buildLegend(width)
    local font_size = styleValue(self.statistics_styles, "body_font_size", 16)
    local gap = Screen:scaleBySize(styleValue(self.statistics_styles, "legend_spacing", 8))
    local passed = HorizontalGroup:new{
        align = "center",
        self:buildSwatch(self.statistics_styles.passed_pattern or "outline"),
        HorizontalSpan:new{ width = gap },
        TextWidget:new{ text = _("Passed"), face = Font:getFace("infofont", font_size) },
    }
    local failed = HorizontalGroup:new{
        align = "center",
        self:buildSwatch(self.statistics_styles.failed_pattern or "hatched"),
        HorizontalSpan:new{ width = gap },
        TextWidget:new{ text = _("Failed"), face = Font:getFace("infofont", font_size) },
    }
    return CenterContainer:new{
        dimen = Geom:new{ w = width, h = math.max(passed:getSize().h, failed:getSize().h) },
        HorizontalGroup:new{
            align = "center",
            passed,
            HorizontalSpan:new{ width = Screen:scaleBySize(styleValue(self.statistics_styles, "legend_spacing", 8) * 2) },
            failed,
        },
    }
end

function StatisticsWidget:buildAxis(width, height, maximum)
    local small_face = Font:getFace("infofont", styleValue(self.statistics_styles, "small_font_size", 13))
    local label_height_for_padding = TextWidget:new{ text = "0", face = small_face }:getSize().h
    local padding = math.floor(label_height_for_padding / 2)
    local available_height = math.max(1, height - padding * 2)
    local ticks = {}
    if maximum <= 0 then
        ticks = { 0 }
    elseif maximum <= 5 then
        for value = 0, maximum do
            table.insert(ticks, value)
        end
    else
        local nice_steps = { 1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000, 10000 }
        local step = nice_steps[#nice_steps]
        for _, candidate in ipairs(nice_steps) do
            if maximum / candidate <= 4 then
                step = candidate
                break
            end
        end
        local top = math.floor(maximum / step) * step
        if top < step then top = step end
        for value = 0, top, step do
            table.insert(ticks, value)
        end
    end

    local descending = {}
    for index = #ticks, 1, -1 do
        table.insert(descending, ticks[index])
    end

    local tick_width = Screen:scaleBySize(6)
    local widgets = {}
    for _, value in ipairs(descending) do
        local label = TextWidget:new{
            text = tostring(value),
            face = small_face,
        }
        local tick = LineWidget:new{
            dimen = Geom:new{ w = tick_width, h = Screen:scaleBySize(1) },
            background = Blitbuffer.COLOR_BLACK,
        }
        table.insert(widgets, HorizontalGroup:new{
            align = "center",
            label,
            HorizontalSpan:new{ width = Screen:scaleBySize(4) },
            tick,
        })
    end

    local content = VerticalGroup:new{ align = "right" }
    local previous_bottom = 0
    for index, widget in ipairs(widgets) do
        local tick = descending[index]
        local label_height = widget:getSize().h
        local center = height - padding - math.floor((tick / math.max(maximum, 1)) * available_height + 0.5)
        local top = center - math.floor(label_height / 2)
        if tick == descending[1] then top = padding - math.floor(label_height / 2) end
        if tick == 0 then top = height - label_height + (label_height % 2) end
        if top < 0 then top = 0 end
        if top > height - label_height then top = height - label_height end
        local gap = top - previous_bottom
        if gap < 0 then gap = 0 end
        if index > 1 then
            table.insert(content, VerticalSpan:new{ width = gap })
        elseif top > 0 then
            table.insert(content, VerticalSpan:new{ width = top })
        end
        table.insert(content, widget)
        previous_bottom = (index == 1 and (top + label_height) or (previous_bottom + gap + label_height))
    end
    local content_width = content:getSize().w
    local aligned = HorizontalGroup:new{
        align = "top",
        HorizontalSpan:new{ width = math.max(0, width - content_width) },
        content,
    }
    return FrameContainer:new{
        width = width,
        height = height,
        radius = 0,
        bordersize = 0,
        padding = 0,
        margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        aligned,
    }
end

function StatisticsWidget:buildBarSegment(width, height, pattern)
    if height <= 0 then return nil end
    return BarSegment:new{
        dimen = Geom:new{ w = width, h = height },
        pattern = pattern,
        fill_color = Blitbuffer.COLOR_DARK_GRAY,
        border_width = Screen:scaleBySize(styleValue(self.statistics_styles, "border_width", 1)),
        hatch_width = Screen:scaleBySize(styleValue(self.statistics_styles, "hatch_width", 4)),
    }
end

function StatisticsWidget:buildChart(width)
    local days, maximum = self:getWeekDays()
    local chart_height = Screen:scaleBySize(styleValue(self.statistics_styles, "chart_height", 300))
    local border = Screen:scaleBySize(styleValue(self.statistics_styles, "border_width", 1))
    local small_face = Font:getFace("infofont", styleValue(self.statistics_styles, "small_font_size", 13))
    local label_height = TextWidget:new{ text = "0", face = small_face }:getSize().h
    local padding = math.floor(label_height / 2)
    local available_height = math.max(1, chart_height - padding * 2)
    local axis_label = TextWidget:new{
        text = "000",
        face = small_face,
    }
    local axis_width = axis_label:getSize().w + Screen:scaleBySize(8) + Screen:scaleBySize(6) + Screen:scaleBySize(4)
    axis_label:free()
    axis_width = math.min(axis_width, math.floor(width / 3))
    local day_width = math.max(1, math.floor((width - axis_width - Screen:scaleBySize(1) - border * 2) / 7))
    local bar_width = math.max(1, day_width - Screen:scaleBySize(8))
    bar_width = math.max(1, math.floor(bar_width * styleValue(self.statistics_styles, "bar_width_percent", 100) / 100))
    local scale = math.max(maximum, 1)
    local columns = HorizontalGroup:new{ align = "top" }
    table.insert(columns, self:buildAxis(axis_width, chart_height, maximum))
    table.insert(columns, LineWidget:new{
        dimen = Geom:new{ w = Screen:scaleBySize(1), h = chart_height },
        background = Blitbuffer.COLOR_BLACK,
    })

    for _, day in ipairs(days) do
        local total_height = math.floor((day.total * available_height / scale) + 0.5)
        if day.total > 0 then total_height = math.max(total_height, 1) end
        if day.passed > 0 and day.failed > 0 then total_height = math.max(total_height, 2) end
        local passed_height = 0
        if day.passed > 0 then
            if day.failed == 0 then
                passed_height = total_height
            else
                passed_height = math.floor((day.passed * available_height / scale) + 0.5)
                passed_height = math.max(1, math.min(passed_height, total_height - 1))
            end
        end
        local failed_height = total_height - passed_height
        local stack = VerticalGroup:new{ align = "center" }
        table.insert(stack, VerticalSpan:new{ width = math.max(0, chart_height - padding - total_height) })
        local failed_segment = self:buildBarSegment(bar_width, failed_height, self.statistics_styles.failed_pattern or "hatched")
        local passed_segment = self:buildBarSegment(bar_width, passed_height, self.statistics_styles.passed_pattern or "outline")
        if failed_segment then table.insert(stack, failed_segment) end
        if passed_segment then table.insert(stack, passed_segment) end
        table.insert(stack, VerticalSpan:new{ width = padding })
        table.insert(columns, CenterContainer:new{
            dimen = Geom:new{ w = day_width, h = chart_height },
            stack,
        })
    end

    local plot = FrameContainer:new{
        width = width,
        radius = 0,
        bordersize = border,
        padding = 0,
        margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        columns,
    }
    local labels = HorizontalGroup:new{ align = "top" }
    table.insert(labels, HorizontalSpan:new{ width = axis_width })
    local label_face = Font:getFace("infofont", styleValue(self.statistics_styles, "small_font_size", 13))
    local tick_height = Screen:scaleBySize(6)
    for _, day in ipairs(days) do
        local tick = LineWidget:new{
            dimen = Geom:new{ w = Screen:scaleBySize(1), h = tick_height },
            background = Blitbuffer.COLOR_BLACK,
        }
        local label = TextBoxWidget:new{
            text = day.weekday .. "\n" .. day.date,
            face = label_face,
            width = day_width,
            alignment = "center",
            line_height = 0.1,
        }
        table.insert(labels, CenterContainer:new{
            dimen = Geom:new{ w = day_width, h = tick_height + Screen:scaleBySize(4) + label:getSize().h },
            VerticalGroup:new{
                align = "center",
                tick,
                VerticalSpan:new{ width = Screen:scaleBySize(4) },
                label,
            },
        })
    end
    return VerticalGroup:new{ align = "center", plot, labels }
end

function StatisticsWidget:buildWeekNavigation(width)
    local button_padding = Screen:scaleBySize(styleValue(self.statistics_styles, "row_padding", 5))
    local previous = Button:new{
        text = "◀",
        width = Screen:scaleBySize(112),
        padding = button_padding,
        bordersize = Screen:scaleBySize(styleValue(self.statistics_styles, "border_width", 1)),
        callback = function() self.on_week_change(shiftDate(self.week_start, -7)) end,
        show_parent = self,
    }
    local next_week = shiftDate(self.week_start, 7)
    local next_enabled = next_week <= self.current_week_start
    local next_button = Button:new{
        text = "▶",
        width = Screen:scaleBySize(112),
        padding = button_padding,
        bordersize = Screen:scaleBySize(styleValue(self.statistics_styles, "border_width", 1)),
        enabled = next_enabled,
        callback = function()
            if next_enabled then self.on_week_change(next_week) end
        end,
        show_parent = self,
    }
    return CenterContainer:new{
        dimen = Geom:new{ w = width, h = math.max(previous:getSize().h, next_button:getSize().h) },
        HorizontalGroup:new{
            align = "center",
            previous,
            HorizontalSpan:new{ width = Screen:scaleBySize(styleValue(self.statistics_styles, "legend_spacing", 8) * 4) },
            next_button,
        },
    }
end

function StatisticsWidget:buildTaskRow(task, index, width)
    local number = TextWidget:new{
        text = tostring(index) .. ".",
        face = Font:getFace("infofont", styleValue(self.statistics_styles, "body_font_size", 16)),
    }
    local counts = TextWidget:new{
        text = tostring(task.failed) .. "/" .. tostring(task.passed),
        face = Font:getFace("infofont", styleValue(self.statistics_styles, "small_font_size", 13)),
    }
    local padding = Screen:scaleBySize(styleValue(self.statistics_styles, "row_padding", 5))
    local border = Screen:scaleBySize(styleValue(self.statistics_styles, "border_width", 1))
    local gap = Screen:scaleBySize(8)
    local title_width = math.max(Screen:scaleBySize(40), width - number:getSize().w - counts:getSize().w - gap * 2 - padding * 2 - border * 2)
    local title = TextBoxWidget:new{
        text = task.title,
        face = Font:getFace("infofont", styleValue(self.statistics_styles, "body_font_size", 16)),
        width = title_width,
        line_height = 0.2,
    }
    local row = HorizontalGroup:new{
        align = "center",
        number,
        HorizontalSpan:new{ width = gap },
        title,
        HorizontalSpan:new{ width = gap },
        counts,
    }
    local frame = FrameContainer:new{
        width = width,
        radius = 0,
        bordersize = border,
        padding = padding,
        margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        row,
    }
    local size = frame:getSize()
    local container = InputContainer:new{
        dimen = Geom:new{ w = size.w, h = size.h },
        frame,
    }
    container.ges_events = {
        Tap = {
            GestureRange:new{
                ges = "tap",
                range = container.dimen,
            },
        },
    }
    container.onTap = function()
        UIManager:close(self)
        self.open_task(task.id)
        return true
    end
    return container
end

function StatisticsWidget:buildTaskList(width)
    local group = VerticalGroup:new{ align = "center" }
    local title_width = math.floor(width * 0.68)
    local counts = TextWidget:new{
        text = _("Failed") .. "/" .. _("Passed"),
        face = Font:getFace("infofont", styleValue(self.statistics_styles, "small_font_size", 13)),
    }
    local header = HorizontalGroup:new{
        align = "center",
        TextBoxWidget:new{
            text = _("Lessons to repeat"),
            face = Font:getFace("infofont", styleValue(self.statistics_styles, "body_font_size", 16)),
            bold = true,
            width = title_width,
            line_height = 0.2,
        },
        HorizontalSpan:new{ width = math.max(0, width - title_width - counts:getSize().w) },
        counts,
    }
    table.insert(group, header)
    table.insert(group, LineWidget:new{
        dimen = Geom:new{ w = width, h = Screen:scaleBySize(1) },
        background = Blitbuffer.COLOR_BLACK,
    })
    local row_padding = Screen:scaleBySize(styleValue(self.statistics_styles, "row_padding", 5))
    for index, task in ipairs(self:getTasksSorted()) do
        table.insert(group, VerticalSpan:new{ width = row_padding })
        table.insert(group, self:buildTaskRow(task, index, width))
    end
    return group
end

function StatisticsWidget:buildSection(section, width)
    if section == "week_title" then return self:buildWeekTitle(width) end
    if section == "legend" then return self:buildLegend(width) end
    if section == "chart" then return self:buildChart(width) end
    if section == "week_navigation" then return self:buildWeekNavigation(width) end
    if section == "task_list" then return self:buildTaskList(width) end
    return nil
end

function StatisticsWidget:buildContent()
    local width = Screen:getWidth()
    local height = Screen:getHeight()
    local titlebar = TitleBar:new{
        title = _("Statistics"),
        with_bottom_line = true,
        close_callback = function() UIManager:close(self) end,
        show_parent = self,
        width = width,
    }
    local padding = Screen:scaleBySize(styleValue(self.statistics_styles, "content_padding", 0))
    local viewport_width = math.max(1, width - padding * 2)
    local scroll_bar_width = Screen:scaleBySize(4)
    local content_width = math.max(1, viewport_width - 3 * scroll_bar_width)
    local sections = VerticalGroup:new{ align = "center" }
    local section_names = self.statistics_config.sections or DEFAULT_SECTIONS
    for index, section in ipairs(section_names) do
        local widget = self:buildSection(section, content_width)
        if widget then
            table.insert(sections, widget)
            if index < #section_names then
                table.insert(sections, VerticalSpan:new{
                    width = Screen:scaleBySize(styleValue(self.statistics_styles, "section_spacing", 8)),
                })
            end
        end
    end
    if #sections == 0 then
        table.insert(sections, TextWidget:new{
            text = _("Statistics are not configured."),
            face = Font:getFace("infofont", styleValue(self.statistics_styles, "body_font_size", 16)),
        })
    end
    local viewport_height = math.max(Screen:scaleBySize(40), height - titlebar:getHeight())
    local scroll = ScrollableContainer:new{
        dimen = Geom:new{ w = viewport_width, h = viewport_height },
        scroll_bar_width = scroll_bar_width,
        show_parent = self,
        sections,
    }
    self.cropping_widget = scroll
    local sections_size = sections:getSize()
    logger.info(string.format(
        "lessons: native statistics layout device=%dx%d frame=%dx%d titlebar=%d viewport=%dx%d content=%dx%d sections=%d",
        width,
        height,
        width,
        height,
        titlebar:getHeight(),
        viewport_width,
        viewport_height,
        sections_size.w,
        sections_size.h,
        #section_names
    ))

    local scroll_row = HorizontalGroup:new{
        align = "center",
        HorizontalSpan:new{ width = padding },
        scroll,
        HorizontalSpan:new{ width = padding },
    }
    local body = VerticalGroup:new{ align = "center", titlebar, scroll_row }
    return FrameContainer:new{
        width = width,
        height = height,
        radius = 0,
        bordersize = 0,
        padding = 0,
        margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        body,
    }
end

function StatisticsWidget:rebuild()
    self[1] = self:buildContent()
    UIManager:setDirty(self, "ui")
end

return StatisticsWidget
