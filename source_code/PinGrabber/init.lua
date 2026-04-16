-- Made by @bxne0
-- ==========================================================
-- PIN GRABBER (v5.2 - AM/PM + /pintimer interval)
-- Network timezone (cached) + 12-hour timestamp formatting (with AM/PM)
-- ==========================================================

local json_status, json = pcall(require, "chatterino.json")
if not json_status then
    print("[PinGrabber] CRITICAL: Failed to load chatterino.json.")
    return
    end

    local CLIENT_ID = "kimne78kx3ncx6brgo4mv6wki5h1ko"

    -- Persistent Tables
    _G.pin_reqs = _G.pin_reqs or {}

    -- pin_trackers now stores per-channel timer state:
    -- _G.pin_trackers[channelName] = { channel=..., interval_ms=..., token=... }
    _G.pin_trackers = _G.pin_trackers or {}

    -- Timezone cache/state
    _G.pin_tz = _G.pin_tz or {
        offset_sec = nil,   -- e.g. -18000
        inflight = false,
        token = 0,
        waiters = {},
        source = nil,
        last_ok_ms = 0,
    }

    print("[PinGrabber] Loaded v5.2.")

    -- ==========================================================
    -- CONFIG
    -- ==========================================================

    local USE_12H_CLOCK = true              -- makes 22:02 -> 10:02 PM
    local TZ_CACHE_MS = 6 * 60 * 60 * 1000  -- refresh every 6 hours
    local TZ_REQ_TIMEOUT_MS = 3000          -- prevent /pin "dead" behavior if provider hangs
    local TZ_OUTER_WAIT_MS = 2000           -- how long we wait to try for local time before falling back

    -- /pintimer defaults/limits
    local DEFAULT_TIMER_MS = 120000         -- 2 minutes
    local MIN_TIMER_MS = 10 * 1000
    local MAX_TIMER_MS = 6 * 60 * 60 * 1000 -- 6 hours

    -- ==========================================================
    -- HELPERS
    -- ==========================================================

    local function msg_chat(channel, text)
    if channel then channel:add_system_message(text) end
        end

        local function msg_log(text)
        print("[PinGrabber] " .. text)
        end

        local function one_line(s)
        if not s then return s end
            s = tostring(s)
            s = s:gsub("\r\n", " "):gsub("\n", " "):gsub("\t", " ")
            return s
            end

            -- Millisecond clock without os.time (safe for sandbox)
            local function now_ms()
            -- c2.now exists in some builds; if missing we just return 0 (cache still works enough)
            if c2 and type(c2.now) == "function" then
                -- usually returns ms since epoch
                return c2.now()
                end
                return 0
                end

                -- ==========================================================
                -- TIMEZONE FETCH (NETWORK, WITH FALLBACK + TIMEOUT)
                -- ==========================================================

                local function parse_offset_worldtimeapi(utc_offset)
                -- "+00:00", "-05:00"
                if type(utc_offset) ~= "string" then return nil end
                    local sign, hh, mm = utc_offset:match("^([+-])(%d%d):(%d%d)$")
                    if not sign then return nil end
                        local sec = tonumber(hh) * 3600 + tonumber(mm) * 60
                        if sign == "-" then sec = -sec end
                            return sec
                            end

                            local function parse_offset_ipapi(utc_offset)
                            -- "+0000", "-0500"
                            if type(utc_offset) ~= "string" then return nil end
                                local sign, hh, mm = utc_offset:match("^([+-])(%d%d)(%d%d)$")
                                if not sign then return nil end
                                    local sec = tonumber(hh) * 3600 + tonumber(mm) * 60
                                    if sign == "-" then sec = -sec end
                                        return sec
                                        end

                                        local function resolve_tz_waiters()
                                        local waiters = _G.pin_tz.waiters
                                        _G.pin_tz.waiters = {}
                                        for _, fn in ipairs(waiters) do
                                            pcall(fn)
                                            end
                                            end

                                            local function set_tz_offset(sec, source)
                                            _G.pin_tz.offset_sec = sec
                                            _G.pin_tz.source = source
                                            _G.pin_tz.last_ok_ms = now_ms()
                                            end

                                            local function tz_cache_valid()
                                            if type(_G.pin_tz.offset_sec) ~= "number" then return false end
                                                local t = now_ms()
                                                if t == 0 then
                                                    -- can't measure age; treat as valid once fetched
                                                    return true
                                                    end
                                                    return (t - (_G.pin_tz.last_ok_ms or 0)) < TZ_CACHE_MS
                                                    end

                                                    local function fetch_tz_async(cb)
                                                    cb = cb or function() end

                                                    if tz_cache_valid() then
                                                        cb()
                                                        return
                                                        end

                                                        table.insert(_G.pin_tz.waiters, cb)
                                                        if _G.pin_tz.inflight then return end

                                                            _G.pin_tz.inflight = true
                                                            _G.pin_tz.token = (_G.pin_tz.token or 0) + 1
                                                            local token = _G.pin_tz.token

                                                            local done = false
                                                            local function finish()
                                                            if done then return end
                                                                done = true
                                                                if _G.pin_tz.token == token then
                                                                    _G.pin_tz.inflight = false
                                                                    resolve_tz_waiters()
                                                                    end
                                                                    end

                                                                    -- Hard timeout so we never "hang" /pin waiting for timezone
                                                                    c2.later(function()
                                                                    if _G.pin_tz.inflight and _G.pin_tz.token == token then
                                                                        msg_log("Timezone fetch timed out; continuing without new offset.")
                                                                        finish()
                                                                        end
                                                                        end, TZ_REQ_TIMEOUT_MS)

                                                                    -- Provider 1: worldtimeapi.org
                                                                    local req1 = c2.HTTPRequest.create(c2.HTTPMethod.Get, "https://worldtimeapi.org/api/ip")
                                                                    req1:set_header("User-Agent", "Chatterino PinGrabber")

                                                                    req1:on_success(function(resp)
                                                                    if done or _G.pin_tz.token ~= token then return end
                                                                        local ok = pcall(function()
                                                                        local data = json.parse(resp:data())
                                                                        local sec = parse_offset_worldtimeapi(data and data.utc_offset)
                                                                        if type(sec) == "number" then
                                                                            set_tz_offset(sec, "worldtimeapi")
                                                                            msg_log("Timezone loaded from worldtimeapi: " .. tostring(sec))
                                                                            finish()
                                                                            end
                                                                            end)
                                                                        if not ok then
                                                                            -- ignore; fallback provider may still succeed
                                                                            end
                                                                            end)

                                                                    req1:on_error(function(_)
                                                                    -- ignore; fallback provider may still succeed
                                                                    end)

                                                                    req1:execute()

                                                                    -- Provider 2: ipapi.co
                                                                    local req2 = c2.HTTPRequest.create(c2.HTTPMethod.Get, "https://ipapi.co/json/")
                                                                    req2:set_header("User-Agent", "Chatterino PinGrabber")

                                                                    req2:on_success(function(resp)
                                                                    if done or _G.pin_tz.token ~= token then return end
                                                                        local ok = pcall(function()
                                                                        local data = json.parse(resp:data())
                                                                        local sec = parse_offset_ipapi(data and data.utc_offset)
                                                                        if type(sec) == "number" then
                                                                            set_tz_offset(sec, "ipapi")
                                                                            msg_log("Timezone loaded from ipapi: " .. tostring(sec))
                                                                            finish()
                                                                            end
                                                                            end)
                                                                        if not ok then
                                                                            -- ignore
                                                                            end
                                                                            end)

                                                                    req2:on_error(function(_)
                                                                    -- ignore
                                                                    end)

                                                                    req2:execute()

                                                                    -- If neither provider succeeds quickly, finish() will be triggered by timeout
                                                                    end

                                                                    -- Kick off timezone fetch once (non-blocking)
                                                                    fetch_tz_async()

                                                                    -- ==========================================================
                                                                    -- TIME FORMAT (ISO UTC -> local HH:MM AM/PM)
                                                                    -- ==========================================================

                                                                    local function format_time_from_iso(iso)
                                                                    if not iso then return "?" end

                                                                        local h, m, s = iso:match("T(%d%d):(%d%d):(%d%d)")
                                                                        if not (h and m and s) then
                                                                            local hh, mm = iso:match("T(%d%d):(%d%d)")
                                                                            if hh and mm then return hh .. ":" .. mm end
                                                                                return "?"
                                                                                end

                                                                                h, m, s = tonumber(h), tonumber(m), tonumber(s)

                                                                                local off = _G.pin_tz.offset_sec
                                                                                if type(off) ~= "number" then
                                                                                    -- no offset yet -> show UTC time-of-day (still formatted)
                                                                                    off = 0
                                                                                    end

                                                                                    local total = (h * 3600 + m * 60 + s) + off
                                                                                    total = total % 86400
                                                                                    local H24 = math.floor(total / 3600)
                                                                                    local M = math.floor((total % 3600) / 60)

                                                                                    if USE_12H_CLOCK then
                                                                                        local ampm = (H24 >= 12) and "PM" or "AM"
                                                                                        local H12 = H24 % 12
                                                                                        if H12 == 0 then H12 = 12 end
                                                                                            return string.format("%d:%02d %s", H12, M, ampm)
                                                                                            else
                                                                                                return string.format("%02d:%02d", H24, M)
                                                                                                end
                                                                                                end

                                                                                                -- ==========================================================
                                                                                                -- CORE FETCH LOGIC
                                                                                                -- ==========================================================

                                                                                                local function emit_pin(channel_obj, sentAt, text, sender)
                                                                                                local time_str = format_time_from_iso(sentAt)

                                                                                                local out = string.format(
                                                                                                    "[%s] 📌 Pinned: %s — (@%s) (twitch.tv/%s)",
                                                                                                                          time_str,
                                                                                                                          one_line(text),
                                                                                                                          sender,
                                                                                                                          sender
                                                                                                )
                                                                                                msg_chat(channel_obj, out)
                                                                                                end

                                                                                                function run_check(channel_obj, silent_mode)
                                                                                                if not channel_obj then return end
                                                                                                    local chan_name = channel_obj:get_name()
                                                                                                    if chan_name == "" then return end

                                                                                                        local clean_name = string.lower(chan_name)
                                                                                                        local req_id = "req_" .. clean_name

                                                                                                        local gql_query =
                                                                                                        "query GetPins($login:String!){user(login:$login){channel{pinnedChatMessages(first:1){edges{node{pinnedMessage{sentAt content{text}sender{login}}}}}}}}"

                                                                                                        local payload_tbl = {
                                                                                                            operationName = "GetPins",
                                                                                                            query = gql_query,
                                                                                                            variables = { login = clean_name }
                                                                                                        }

                                                                                                        local req = c2.HTTPRequest.create(c2.HTTPMethod.Post, "https://gql.twitch.tv/gql")
                                                                                                        req:set_header("Client-Id", CLIENT_ID)
                                                                                                        req:set_header("Content-Type", "application/json")
                                                                                                        req:set_header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/100.0.0.0 Safari/537.36")
                                                                                                        req:set_payload(json.stringify(payload_tbl))

                                                                                                        _G.pin_reqs[req_id] = req

                                                                                                        req:on_success(function(resp)
                                                                                                        _G.pin_reqs[req_id] = nil

                                                                                                        local ok, err = xpcall(function()
                                                                                                        local data = json.parse(resp:data())

                                                                                                        if data and data.errors then
                                                                                                            if not silent_mode then
                                                                                                                msg_chat(channel_obj, "❌ API Error: " .. ((data.errors[1] and data.errors[1].message) or "?"))
                                                                                                                end
                                                                                                                return
                                                                                                                end

                                                                                                                if not data or not data.data or not data.data.user or not data.data.user.channel then
                                                                                                                    if not silent_mode then msg_chat(channel_obj, "❌ Channel not found.") end
                                                                                                                        return
                                                                                                                        end

                                                                                                                        local edges = data.data.user.channel.pinnedChatMessages.edges
                                                                                                                        if edges and #edges > 0 then
                                                                                                                            local pm = edges[1].node.pinnedMessage
                                                                                                                            if pm then
                                                                                                                                local text = (pm.content and pm.content.text) or "(Image)"
                                                                                                                                local sender = (pm.sender and pm.sender.login) or "unknown"
                                                                                                                                local sentAt = pm.sentAt

                                                                                                                                -- If we already have a fresh offset, print immediately
                                                                                                                                if tz_cache_valid() then
                                                                                                                                    emit_pin(channel_obj, sentAt, text, sender)
                                                                                                                                    return
                                                                                                                                    end

                                                                                                                                    -- Otherwise, try to fetch timezone, but NEVER block forever.
                                                                                                                                    -- We'll wait briefly, then fall back to printing with whatever we have.
                                                                                                                                    local printed = false
                                                                                                                                    local function print_now()
                                                                                                                                    if printed then return end
                                                                                                                                        printed = true
                                                                                                                                        emit_pin(channel_obj, sentAt, text, sender)
                                                                                                                                        end

                                                                                                                                        fetch_tz_async(function()
                                                                                                                                        print_now()
                                                                                                                                        end)

                                                                                                                                        -- fallback after TZ_OUTER_WAIT_MS so /pin never "does nothing"
                                                                                                                                        c2.later(function()
                                                                                                                                        print_now()
                                                                                                                                        end, TZ_OUTER_WAIT_MS)

                                                                                                                                        return
                                                                                                                                        end
                                                                                                                                        end

                                                                                                                                        if not silent_mode then
                                                                                                                                            msg_chat(channel_obj, "PinGrabber: No pinned messages found.")
                                                                                                                                            end
                                                                                                                                            end, debug.traceback)

                                                                                                        if not ok then
                                                                                                            msg_log("Script Error: " .. tostring(err))
                                                                                                            if not silent_mode then
                                                                                                                msg_chat(channel_obj, "❌ PinGrabber Script Error (check F4 console).")
                                                                                                                end
                                                                                                                end
                                                                                                                end)

                                                                                                        req:on_error(function(resp)
                                                                                                        _G.pin_reqs[req_id] = nil
                                                                                                        if not silent_mode then
                                                                                                            msg_chat(channel_obj, "❌ Network Error: " .. tostring(resp:status_code()))
                                                                                                            end
                                                                                                            end)

                                                                                                        req:execute()
                                                                                                        end

                                                                                                        -- ==========================================================
                                                                                                        -- /pintimer interval parsing + per-channel scheduling
                                                                                                        -- ==========================================================

                                                                                                        local function format_interval(ms)
                                                                                                        if ms % 3600000 == 0 then return tostring(ms / 3600000) .. "h" end
                                                                                                            if ms % 60000 == 0 then return tostring(ms / 60000) .. "min" end
                                                                                                                if ms % 1000 == 0 then return tostring(ms / 1000) .. "s" end
                                                                                                                    return tostring(ms) .. "ms"
                                                                                                                    end

                                                                                                                    local function parse_duration_ms(arg)
                                                                                                                    if not arg or arg == "" then
                                                                                                                        return DEFAULT_TIMER_MS
                                                                                                                        end

                                                                                                                        local s = tostring(arg):lower():gsub("%s+", "")
                                                                                                                        local num, unit = s:match("^(%d+)([a-z]*)$")
                                                                                                                        if not num then return nil end
                                                                                                                            num = tonumber(num)
                                                                                                                            if not num then return nil end

                                                                                                                                if unit == "" then
                                                                                                                                    -- If they do /pintimer 10, treat as 10 minutes
                                                                                                                                    return num * 60000
                                                                                                                                    end

                                                                                                                                    if unit == "ms" then return num end
                                                                                                                                        if unit == "s" or unit == "sec" or unit == "secs" or unit == "second" or unit == "seconds" then
                                                                                                                                            return num * 1000
                                                                                                                                            end
                                                                                                                                            if unit == "m" or unit == "min" or unit == "mins" or unit == "minute" or unit == "minutes" then
                                                                                                                                                return num * 60000
                                                                                                                                                end
                                                                                                                                                if unit == "h" or unit == "hr" or unit == "hrs" or unit == "hour" or unit == "hours" then
                                                                                                                                                    return num * 3600000
                                                                                                                                                    end

                                                                                                                                                    return nil
                                                                                                                                                    end

                                                                                                                                                    local function start_pin_timer(channel_obj, interval_ms)
                                                                                                                                                    local name = channel_obj:get_name()

                                                                                                                                                    local prev = _G.pin_trackers[name]
                                                                                                                                                    local new_token = ((prev and prev.token) or 0) + 1

                                                                                                                                                    _G.pin_trackers[name] = {
                                                                                                                                                        channel = channel_obj,
                                                                                                                                                        interval_ms = interval_ms,
                                                                                                                                                        token = new_token,
                                                                                                                                                    }

                                                                                                                                                    local function loop()
                                                                                                                                                    local entry = _G.pin_trackers[name]
                                                                                                                                                    if not entry or entry.token ~= new_token then
                                                                                                                                                        return -- stopped or restarted
                                                                                                                                                        end

                                                                                                                                                        if entry.channel and entry.channel:is_valid() then
                                                                                                                                                            run_check(entry.channel, true) -- silent check
                                                                                                                                                            c2.later(loop, entry.interval_ms)
                                                                                                                                                            else
                                                                                                                                                                _G.pin_trackers[name] = nil
                                                                                                                                                                end
                                                                                                                                                                end

                                                                                                                                                                -- First scheduled tick happens after interval
                                                                                                                                                                c2.later(loop, interval_ms)
                                                                                                                                                                end

                                                                                                                                                                -- ==========================================================
                                                                                                                                                                -- COMMANDS
                                                                                                                                                                -- ==========================================================

                                                                                                                                                                c2.register_command("/pin", function(ctx)
                                                                                                                                                                run_check(ctx.channel, false)
                                                                                                                                                                end)

                                                                                                                                                                c2.register_command("/pintimer", function(ctx)
                                                                                                                                                                local c = ctx.channel
                                                                                                                                                                if not c then return end

                                                                                                                                                                    local n = c:get_name()

                                                                                                                                                                    -- Grab first argument if present (commonly ctx.words[2] in Chatterino)
                                                                                                                                                                local arg = nil
                                                                                                                                                                if ctx and type(ctx.words) == "table" then
                                                                                                                                                                    arg = ctx.words[2]
                                                                                                                                                                    end

                                                                                                                                                                    local existing = _G.pin_trackers[n]

                                                                                                                                                                    -- If already tracking and no arg: toggle OFF
                                                                                                                                                                    if existing and (not arg or arg == "") then
                                                                                                                                                                        _G.pin_trackers[n] = nil
                                                                                                                                                                        msg_chat(c, "PinGrabber: ⏹ Tracking Stopped.")
                                                                                                                                                                        return
                                                                                                                                                                        end

                                                                                                                                                                        local ms = parse_duration_ms(arg)
                                                                                                                                                                        if not ms then
                                                                                                                                                                            msg_chat(c, "PinGrabber: ❌ Bad interval. Examples: /pintimer 10min | /pintimer 30s | /pintimer 2h")
                                                                                                                                                                            return
                                                                                                                                                                            end

                                                                                                                                                                            -- Clamp to sane limits
                                                                                                                                                                            if ms < MIN_TIMER_MS then ms = MIN_TIMER_MS end
                                                                                                                                                                                if ms > MAX_TIMER_MS then ms = MAX_TIMER_MS end

                                                                                                                                                                                    start_pin_timer(c, ms)

                                                                                                                                                                                    if existing then
                                                                                                                                                                                        msg_chat(c, "PinGrabber: Tracking Updated (" .. format_interval(ms) .. ").")
                                                                                                                                                                                        else
                                                                                                                                                                                            msg_chat(c, "PinGrabber: ▶ Tracking Started (" .. format_interval(ms) .. ").")
                                                                                                                                                                                            run_check(c, true) -- optional immediate check on start
                                                                                                                                                                                            end
                                                                                                                                                                                            end)
