local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ButtonDialog = require("ui/widget/buttondialog")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local logger = require("logger")

local function shuffle(list)
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
end

local Screen = Device.screen
local TaskWidget = InputContainer:extend{}

local function styleValue(styles, key, default)
    local value = styles and styles[key]
    if type(value) ~= "number" then return default end
    return value
end

local function option_mark(self, choice, correct)
    local reveal_correct = self.passed or self.show_correct_answers
    if self.checked or self.finished then
        if correct then
            if reveal_correct then return "✓" end
            return ""
        end
        if self.selected[choice] then return "✗" end
        return ""
    end
    if self.selected[choice] then return "✓" end
    return ""
end

local function match_mark(self, option)
    if self.matched[option.match] then return "✓" end
    if self.match_wrong[option.match] then return "✗" end
    if self.match_source and self.match_source == option.id then return "▶" end
    return ""
end

function TaskWidget:init()
    self.entry = self.entry or {}
    self.data = self.data or {}
    self.task_id = self.entry.id or self.data.id
    self.styles = self.styles and self.styles.task or {}
    self.selected = {}
    self.checked = false
    self.passed = false
    self.wrong_count = 0
    self.status = nil
    self.finished = false
    self.mandatory = self.mandatory == true
    self.retry_count = self.retry_count or 0
    self.kind = self.data.kind
    self.multiple = self.kind == "multiple_choice"
    self.match_mode = self.kind == "matching"
    self.matched = {}
    self.match_wrong = {}
    self.match_source = nil
    local settings = self.data.settings or {}
    self.show_correct_answers = settings.show_correct_answers == true
    local options = {}
    for _, option in ipairs(self.data.options or {}) do
        table.insert(options, option)
    end
    math.randomseed(os.time() + math.floor((os.clock() or 0) * 1000))
    if self.match_mode then
        local left = {}
        local right = {}
        for _, option in ipairs(options) do
            if option.side == "right" then
                table.insert(right, option)
            else
                table.insert(left, option)
            end
        end
        shuffle(left)
        shuffle(right)
        self.options = {}
        for _, option in ipairs(left) do table.insert(self.options, option) end
        for _, option in ipairs(right) do table.insert(self.options, option) end
    else
        shuffle(options)
        self.options = options
    end
    self.layout_logged = false
    self:rebuild()
end

function TaskWidget:optionButton(option, width)
    local mark = self:markFor(option)
    local padding = Screen:scaleBySize(styleValue(self.styles, "option_padding", 12))
    local margin = Screen:scaleBySize(styleValue(self.styles, "option_margin", 6))
    local border = Screen:scaleBySize(styleValue(self.styles, "border_width", 1))
    local gap = Screen:scaleBySize(8)
    local icon_width = Screen:scaleBySize(32)
    local text_width = width - (padding + border + margin) * 2 - icon_width - gap
    if text_width < Screen:scaleBySize(24) then text_width = Screen:scaleBySize(24) end

    local text_widget = TextBoxWidget:new{
        text = option.text,
        face = Font:getFace("infofont", styleValue(self.styles, "option_font_size", 22)),
        width = text_width,
        line_height = 0.2,
    }
    local icon_widget = TextWidget:new{
        text = mark ~= "" and mark or " ",
        face = Font:getFace("infofont", styleValue(self.styles, "option_font_size", 22)),
    }
    local row = HorizontalGroup:new{
        align = "center",
        text_widget,
        HorizontalSpan:new{ width = gap },
        icon_widget,
        HorizontalSpan:new{ width = math.max(0, icon_width - icon_widget:getSize().w) },
    }
    local frame = FrameContainer:new{
        width = width,
        bordersize = border,
        radius = 0,
        padding = padding,
        margin = margin,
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
        self:onOptionTap(option.id)
        return true
    end
    return container
end

function TaskWidget:buildContentBlocks(width)
    local group = VerticalGroup:new{ align = "left" }
    local padding = Screen:scaleBySize(styleValue(self.styles, "content_padding", 14))
    local spacing = Screen:scaleBySize(styleValue(self.styles, "spacing", 12))
    for index, block in ipairs(self.data.content or {}) do
        local is_heading = block.type == "heading" or block.role == "question"
        local face_size = is_heading
            and styleValue(self.styles, "heading_font_size", 28)
            or styleValue(self.styles, "content_font_size", 22)
        table.insert(group, TextBoxWidget:new{
            text = block.text,
            face = Font:getFace("infofont", face_size),
            bold = is_heading,
            width = width - padding * 2,
            line_height = 0.2,
        })
        if index < #self.data.content then
            table.insert(group, VerticalSpan:new{ width = spacing })
        end
    end
    return FrameContainer:new{
        width = width,
        radius = 0,
        bordersize = 0,
        margin = 0,
        padding = padding,
        background = Blitbuffer.COLOR_WHITE,
        group,
    }
end

function TaskWidget:buildOptions(width)
    local group = VerticalGroup:new{ align = "center" }
    if self.match_mode then
        local gap = Screen:scaleBySize(8)
        local column_width = math.floor((width - gap) / 2)
        local left = VerticalGroup:new{ align = "center" }
        local right = VerticalGroup:new{ align = "center" }
        for _, option in ipairs(self.options) do
            local target = option.side == "right" and right or left
            table.insert(target, self:optionButton(option, column_width))
        end
        table.insert(group, HorizontalGroup:new{
            align = "top",
            left,
            HorizontalSpan:new{ width = gap },
            right,
        })
    else
        for _, option in ipairs(self.options) do
            table.insert(group, self:optionButton(option, width))
        end
    end
    return group
end

function TaskWidget:buildFooter(width)
    local footer = VerticalGroup:new{ align = "center" }
    if self.multiple and not self.finished then
        local submit_label = (self.get_string and self.get_string("submit", "Check")) or "Check"
        table.insert(footer, Button:new{
            text = submit_label,
            width = Screen:scaleBySize(200),
            callback = function() self:verify() end,
            show_parent = self,
        })
    end
    if self.status and self.status ~= "" then
        table.insert(footer, TextBoxWidget:new{
            text = self.status,
            face = Font:getFace("infofont", styleValue(self.styles, "content_font_size", 22)),
            width = width,
            alignment = "center",
            line_height = 0.2,
            dialog = self,
        })
    end

    local show_continue = self.finished
        or (not self.multiple and not self.mandatory and self.status ~= nil)
    if show_continue then
        local continue_label = (self.get_string and self.get_string("continue", "Continue")) or _("Continue")
        table.insert(footer, Button:new{
            text = continue_label,
            width = Screen:scaleBySize(240),
            callback = function()
                local next_id = self.next_task_id
                local open_task = self.open_task
                if next_id and open_task then
                    open_task(next_id)
                    self:close()
                else
                    self:onSkip()
                end
            end,
            show_parent = self,
        })
    end
    if #footer == 0 then
        table.insert(footer, VerticalSpan:new{ width = Screen:scaleBySize(16) })
    else
        table.insert(footer, 1, VerticalSpan:new{ width = Screen:scaleBySize(12) })
        table.insert(footer, VerticalSpan:new{ width = Screen:scaleBySize(12) })
    end
    return footer
end

function TaskWidget:buildContent()
    local screen_w = Screen:getWidth()
    local screen_h = Screen:getHeight()
    local titlebar = TitleBar:new{
        title = (self.entry and self.entry.title) or (self.data and self.data.title) or _("Task"),
        with_bottom_line = true,
        close_callback = function() self:onSkip() end,
        show_parent = self,
        width = screen_w,
    }

    local outer_padding = Screen:scaleBySize(12)
    local viewport_width = math.max(1, screen_w - outer_padding * 2)
    local scroll_bar_width = Screen:scaleBySize(4)
    local scroll_gutter = 3 * scroll_bar_width
    local content_width = math.max(1, viewport_width - scroll_gutter)
    local content = VerticalGroup:new{ align = "center" }
    table.insert(content, self:buildContentBlocks(content_width))
    table.insert(content, self:buildOptions(content_width))
    table.insert(content, self:buildFooter(content_width))

    local viewport_height = math.max(Screen:scaleBySize(40), screen_h - titlebar:getHeight())
    local scroll = ScrollableContainer:new{
        dimen = Geom:new{ w = viewport_width, h = viewport_height },
        scroll_bar_width = scroll_bar_width,
        show_parent = self,
        content,
    }
    self.cropping_widget = scroll

    if not self.layout_logged then
        local content_size = content:getSize()
        logger.info(string.format(
            "lessons: native task layout device=%dx%d frame=%dx%d titlebar=%d viewport=%dx%d content=%dx%d options=%d",
            screen_w,
            screen_h,
            screen_w,
            screen_h,
            titlebar:getHeight(),
            viewport_width,
            viewport_height,
            content_size.w,
            content_size.h,
            #self.options
        ))
        self.layout_logged = true
    end

    local scroll_row = HorizontalGroup:new{
        align = "center",
        HorizontalSpan:new{ width = outer_padding },
        scroll,
        HorizontalSpan:new{ width = outer_padding },
    }
    local body = VerticalGroup:new{ align = "center", titlebar, scroll_row }
    local frame = FrameContainer:new{
        width = screen_w,
        height = screen_h,
        radius = 0,
        bordersize = 0,
        padding = 0,
        margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        body,
    }
    return WidgetContainer:new{
        dimen = Geom:new{ w = screen_w, h = screen_h },
        frame,
    }
end

function TaskWidget:rebuild()
    self[1] = self:buildContent()
    UIManager:setDirty(self, "ui")
end

function TaskWidget:findOption(choice)
    for _, option in ipairs(self.options) do
        if option.id == choice then return option end
    end
    return nil
end

function TaskWidget:onMatchSelect(choice)
    local option = self:findOption(choice)
    if not option then return end
    if option.side == "left" then
        self.match_source = choice
        self.match_wrong = {}
        self:rebuild()
        return
    end
    if not self.match_source then return end
    local source = self:findOption(self.match_source)
    if source and source.match == option.match and not self.matched[option.match] then
        self.matched[option.match] = true
        self.match_source = nil
        local all_done = true
        for _, pair in ipairs(self.options) do
            if not self.matched[pair.match] then all_done = false end
        end
        if all_done then
            self:onPass()
        else
            self:rebuild()
        end
    else
        self.match_wrong[option.match] = true
        self.match_source = nil
        self:onWrong()
    end
end

function TaskWidget:verify()
    self.checked = true
    local correct = {}
    for _, option in ipairs(self.options) do
        if option.correct then correct[option.id] = true end
    end
    local is_correct = true
    for id in pairs(correct) do
        if not self.selected[id] then is_correct = false end
    end
    for id in pairs(self.selected) do
        if not correct[id] then is_correct = false end
    end
    if #self.options == 0 then is_correct = false end
    if is_correct then
        self:onPass()
    else
        self:onWrong()
    end
end

function TaskWidget:markFor(option)
    if self.match_mode then return match_mark(self, option) end
    return option_mark(self, option.id, option.correct)
end

function TaskWidget:onOptionTap(id)
    if self.finished then return end
    if self.match_mode then
        self:onMatchSelect(id)
        return
    end
    if self.multiple then
        self.checked = false
        if self.selected[id] then
            self.selected[id] = nil
        else
            self.selected[id] = true
        end
        self:rebuild()
        return
    end
    self.selected = { [id] = true }
    self:verify()
end

function TaskWidget:onWrong()
    self.wrong_count = self.wrong_count + 1
    local retry_limit = math.max(1, self.retry_count)
    if self.wrong_count >= retry_limit then
        self:onFail()
        return
    end
    local message = self.get_message and self.get_message("task_failed")
    self.status = (message and (message.title or message.text)) or _("Wrong answer")
    self:rebuild()
end

function TaskWidget:onPass()
    if self.on_pass then self.on_pass(self.entry.id) end
    local message = self.get_message and self.get_message("task_done")
    self.status = (message and (message.title or message.text)) or _("Well done")
    self.passed = true
    self.finished = true
    self:rebuild()
end

function TaskWidget:onFail()
    local message = self.get_message and self.get_message("task_failed")
    self.status = (message and (message.title or message.text)) or _("Wrong answer")
    if self.on_fail then self.on_fail(self.entry.id) end
    if self.mandatory then
        self.finished = false
        self:rebuild()
        self:showMandatoryPrompt()
        self.wrong_count = 0
        return
    end
    self.finished = true
    self:rebuild()
end

function TaskWidget:onSkip()
    if self.mandatory and not self.finished then
        self:showMandatoryPrompt()
        return
    end
    self:close()
end

function TaskWidget:showMandatoryPrompt()
    UIManager:show(ButtonDialog:new{
        title = _("Mandatory task"),
        text = _("You did not pass this task. Repeat the chapter or restart the test."),
        buttons = {
            {
                {
                    text = _("Try again"),
                    callback = function()
                        self.selected = {}
                        self.checked = false
                        self.matched = {}
                        self.match_wrong = {}
                        self.match_source = nil
                        self.status = nil
                        self:rebuild()
                    end,
                },
            },
            {
                {
                    text = _("Restart test"),
                    callback = function()
                        if self.open_task then self.open_task(self.entry.id) end
                        self:close()
                    end,
                },
            },
            {
                {
                    text = _("Repeat chapter"),
                    callback = function()
                        if self.repeat_chapter then self.repeat_chapter() end
                        self:close()
                    end,
                },
            },
        },
    })
end

function TaskWidget:close()
    UIManager:close(self)
    UIManager:setDirty("all", "full")
    if self.on_close then self.on_close() end
end

return TaskWidget
