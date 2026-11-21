local DocSettings = require("docsettings")

local Progress = {}
Progress.__index = Progress

local PASSED_KEY = "lessons_passed"
local FAILED_KEY = "lessons_failed"
local DAILY_KEY = "lessons_daily_outcomes"

local function nonnegativeInteger(value)
    local number = tonumber(value)
    if not number or number < 0 then return 0 end
    return math.floor(number)
end

local function normalizeDailyOutcomes(raw)
    local outcomes = {}
    if type(raw) ~= "table" then return outcomes end
    for date, counts in pairs(raw) do
        if type(date) == "string" and date:match("^%d%d%d%d%-%d%d%-%d%d$") and type(counts) == "table" then
            outcomes[date] = {
                passed = nonnegativeInteger(counts.passed),
                failed = nonnegativeInteger(counts.failed),
            }
        end
    end
    return outcomes
end

function Progress:new(file)
    local ds = DocSettings:open(file)
    local daily_outcomes = normalizeDailyOutcomes(ds:readSetting(DAILY_KEY))
    local raw_failed = ds:readSetting(FAILED_KEY) or {}
    local failed = {}
    local fby_id = {}
    for _, e in ipairs(raw_failed) do
        if type(e) == "string" then
            if not fby_id[e] then
                fby_id[e] = { id = e, count = 1, timestamp = os.time() }
                table.insert(failed, fby_id[e])
            end
        elseif type(e) == "table" and e.id then
            if fby_id[e.id] then
                fby_id[e.id].count = (fby_id[e.id].count or 0) + (e.count or 1)
                fby_id[e.id].timestamp = math.max(fby_id[e.id].timestamp or 0, e.timestamp or 0)
            else
                fby_id[e.id] = { id = e.id, count = e.count or 1, timestamp = e.timestamp or os.time() }
                table.insert(failed, fby_id[e.id])
            end
        end
    end

    local raw_passed = ds:readSetting(PASSED_KEY) or {}
    local passed = {}
    local pby_id = {}
    for _, e in ipairs(raw_passed) do
        if type(e) == "string" then
            if not pby_id[e] then
                pby_id[e] = { id = e, count = 1, timestamp = os.time() }
                table.insert(passed, pby_id[e])
            else
                pby_id[e].count = (pby_id[e].count or 0) + 1
            end
        elseif type(e) == "table" and e.id then
            if pby_id[e.id] then
                pby_id[e.id].count = (pby_id[e.id].count or 0) + (e.count or 1)
                pby_id[e.id].timestamp = math.max(pby_id[e.id].timestamp or 0, e.timestamp or 0)
            else
                pby_id[e.id] = { id = e.id, count = e.count or 1, timestamp = e.timestamp or os.time() }
                table.insert(passed, pby_id[e.id])
            end
        end
    end

    return setmetatable({
        ds = ds,
        passed = passed,
        failed = failed,
        daily_outcomes = daily_outcomes,
    }, self)
end

function Progress:isPassed(id)
    for _, e in ipairs(self.passed) do
        if (type(e) == "table" and e.id == id) or e == id then return true end
    end
    return false
end

function Progress:recordOutcome(id, outcome)
    if outcome ~= "passed" and outcome ~= "failed" then return end
    local timestamp = os.time()
    local records = outcome == "passed" and self.passed or self.failed
    local found = false
    for _, e in ipairs(records) do
        if e.id == id then
            e.count = (e.count or 0) + 1
            e.timestamp = timestamp
            found = true
            break
        end
    end
    if not found then
        table.insert(records, { id = id, count = 1, timestamp = timestamp })
    end

    local date = os.date("%Y-%m-%d", timestamp)
    local counts = self.daily_outcomes[date] or { passed = 0, failed = 0 }
    counts[outcome] = counts[outcome] + 1
    self.daily_outcomes[date] = counts
    self:save()
end

function Progress:markPassed(id)
    self:recordOutcome(id, "passed")
end

function Progress:markFailed(id)
    self:recordOutcome(id, "failed")
end

function Progress:getDailyOutcomes(date)
    local counts = self.daily_outcomes[date]
    return (counts and counts.passed or 0), (counts and counts.failed or 0)
end

function Progress:getFailedSorted()
    local t = {}
    for _, e in ipairs(self.failed) do
        table.insert(t, e)
    end
    table.sort(t, function(a, b)
        if (a.count or 0) ~= (b.count or 0) then
            return (a.count or 0) > (b.count or 0)
        end
        return (a.timestamp or 0) > (b.timestamp or 0)
    end)
    return t
end

function Progress:getTopFailedId()
    local s = self:getFailedSorted()
    if s and s[1] then return s[1].id end
    return nil
end

function Progress:getPassedSorted()
    local t = {}
    for _, e in ipairs(self.passed) do
        table.insert(t, e)
    end
    table.sort(t, function(a, b)
        if (a.count or 0) ~= (b.count or 0) then
            return (a.count or 0) > (b.count or 0)
        end
        return (a.timestamp or 0) > (b.timestamp or 0)
    end)
    return t
end

function Progress:getTopPassedId()
    local s = self:getPassedSorted()
    if s and s[1] then return s[1].id end
    return nil
end

function Progress:reset()
    self.passed = {}
    self.failed = {}
    self.daily_outcomes = {}
    self:save()
end

function Progress:save()
    self.ds:saveSetting(PASSED_KEY, self.passed)
    self.ds:saveSetting(FAILED_KEY, self.failed)
    self.ds:saveSetting(DAILY_KEY, self.daily_outcomes)
    self.ds:flush()
end

return Progress
