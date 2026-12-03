local rax_core = require("rax.core")

local function gc_free(self)
    rax_core.destroy(self.tree)
end

local M = { VERSION = "0.0.2" }
local mt = { __index = M, __gc = gc_free }

local log_info = function() end
local log_debug = function() end
--local log_info = print
--local log_debug = print

local _METHOD_GET = 2
local _METHOD_POST = 2 << 1
local _METHOD_PUT = 2 << 2
local _METHOD_DELETE = 2 << 3
local _METHOD_PATCH = 2 << 4
local _METHOD_HEAD = 2 << 5
local _METHOD_OPTIONS = 2 << 6

local _METHODS = {
    GET = _METHOD_GET,
    POST = _METHOD_POST,
    PUT = _METHOD_PUT,
    DELETE = _METHOD_DELETE,
    PATCH = _METHOD_PATCH,
    HEAD = _METHOD_HEAD,
    OPTIONS = _METHOD_OPTIONS,
}

function M:new()
    local instance = {
        tree = rax_core.new(),
        match_data_index = 0,
        match_data = {},
        hash_path = {},
        hash_pattern = {},
    }
    return setmetatable(instance, mt)
end

local INDEX_MIN_ROUTES = 8
local MAX_PATTERN_CAPTURES = 32
local EMPTY = {}

local function required_literal(path)
    local captures, previous_literal, required = 0
    for segment in path:gmatch("[^/]+") do
        -- An internal literal is delimited by slashes in the generated
        -- pattern even when the legacy match starts or ends mid-segment.
        required = previous_literal or required
        if segment:match("^[A-Za-z0-9_]+$") then
            previous_literal = captures > 0 and segment or nil
        elseif segment:match("^:[A-Za-z0-9_]+$") then
            captures = captures + 1
            -- Leave over-limit patterns to the legacy matcher and its error handling.
            if captures > MAX_PATTERN_CAPTURES then
                return nil
            end
            previous_literal = nil
        else
            return nil
        end
    end
    if required then
        return required, false
    end
    return previous_literal, true
end

local function add_to_literal_index(index, route, position)
    local literal, terminal
    if route.param then
        literal, terminal = required_literal(route.path_org)
    end
    local positions = index.fallback
    if literal then
        local by_literal = index.internal
        if terminal then
            local length = #literal
            by_literal = index.terminal[length]
            if not by_literal then
                by_literal = {}
                index.terminal[length] = by_literal
            end
        end
        positions = by_literal[literal]
        if not positions then
            positions = {}
            by_literal[literal] = positions
        end
    end
    positions[#positions + 1] = position
end

local function append_route(routes, route)
    local position = #routes + 1
    routes[position] = route
    if routes.literal_index then
        add_to_literal_index(routes.literal_index, route, position)
    elseif position == INDEX_MIN_ROUTES then
        local index = { internal = {}, terminal = {}, fallback = {} }
        for i, candidate in ipairs(routes) do
            add_to_literal_index(index, candidate, i)
        end
        routes.literal_index = index
    end
end

function M:insert(method, path, data)
    if type(path) ~= "string" then
        error("invalid argument path")
    end

    if (not method) or not path or not data then
        error("invalid argument of route")
    end

    local bit_methods
    if type(method) ~= "table" then
        bit_methods = method and _METHODS[method] or 0
    else
        bit_methods = 0
        for _, m in ipairs(method) do
            bit_methods = bit_methods | _METHODS[m]
        end
    end

    local opts = {
        data = data,
        method = bit_methods,
        path_org = path,
        param = false,
    }
    local pos = path:find(":", 1, true)
    if pos then
        path = path:sub(1, pos - 1)
        opts.path_op = "<="
        opts.path = path
        opts.param = true
    else
        pos = path:find("*", 1, true)
        if pos then
            if pos ~= #path then
                opts.param = true
            end
            path = path:sub(1, pos - 1)
            opts.path = "<="
        else
            opts.path_op = "="
        end
        opts.path = path
    end

    if opts.path_op == "=" then
        if not self.hash_path[path] then
            self.hash_path[path] = { opts }
        else
            table.insert(self.hash_path[path], opts)
        end
        return true
    end

    local idx = rax_core.find(self.tree, path)
    if idx ~= nil then
        local routes = self.match_data[idx]
        if routes and routes[1].path == path then
            append_route(routes, opts)
            return true
        end
    end

    self.match_data_index = self.match_data_index + 1
    self.match_data[self.match_data_index] = { opts }
    log_info("insert route path: ", path, " dataprt: ", self.match_data_index)
    return rax_core.insert(self.tree, path, self.match_data_index)
end

-- compat for lua-r3
function M:compile()
    return true
end

local function allows_method(route, method_mask)
    return route.method == 0 or route.method & method_mask ~= 0
end

function M:_fetch_pat(path)
    local pat = self.hash_pattern[path]
    if pat then
        return pat[1], pat[2] -- pat, names
    end

    local i = 0
    local j = 0
    local nameidx = 0
    local names = {}
    local res = {}
    for item in path:gmatch("[^/]+") do
        j = j + 1
        res[j] = item

        local first_byte = item:byte(1, 1)
        if first_byte == string.byte(":") then
            i = i + 1
            names[i] = item:sub(2)
            -- See https://www.rfc-editor.org/rfc/rfc1738.txt BNF for specific URL schemes
            res[j] = [=[([%w%-_;:@&=!',%%%$%.%+%*%(%)]+)]=]
        elseif first_byte == string.byte("*") then
            local name = item:sub(2)
            if name == "" then
                nameidx = nameidx + 1
                name = nameidx
            end
            i = i + 1
            names[i] = name
            -- '.' matches any character except newline
            res[j] = [=[(.*)]=]
        end
    end
    pat = table.concat(res, [[/]])
    self.hash_pattern[path] = { pat, names }
    return pat, names
end

function M:_compare_param(req_path, route, opts)
    if not route.param then
        return true
    end

    local pat, names = self:_fetch_pat(route.path_org)
    log_debug("pat: ", pat)
    if #names == 0 then
        return true
    end

    local m = table.pack(string.gmatch(req_path, pat)())
    if not m[1] then
        return false
    end

    for i, v in ipairs(m) do
        local name = names[i]
        if name and v then
            opts.matched[name] = v
        end
    end
    return true
end

local function match_route(self, route, path, opts)
    if allows_method(route, opts.method_mask) then
        opts.matched._method = opts.method
        if self:_compare_param(path, route, opts) then
            opts.matched._path = route.path_org
            return route
        end
    end
end

local function add_matches(selection, positions)
    if not positions or selection.seen[positions] then
        return
    end
    selection.seen[positions] = true
    if not selection.first then
        selection.first = positions
    else
        local all = selection.all or table.move(selection.first, 1, #selection.first, 1, {})
        table.move(positions, 1, #positions, #all + 1, all)
        selection.all = all
    end
end

function M:_match_from_routes(routes, path, opts)
    local index = routes.literal_index
    if not index or #index.fallback == #routes then
        for _, candidate in ipairs(routes) do
            local route = match_route(self, candidate, path, opts)
            if route then
                return route
            end
        end
        return
    end

    local selection = { seen = {} }
    for segment in string.gmatch(path, "[^/]+") do
        add_matches(selection, index.internal[segment])
        -- A legacy pattern may match only the beginning of the final segment.
        for length, by_literal in pairs(index.terminal) do
            if #segment >= length then
                add_matches(selection, by_literal[segment:sub(1, length)])
            end
        end
    end
    if selection.all then
        table.sort(selection.all)
    end
    local matches = selection.all or selection.first or EMPTY

    -- Merge indexed and fallback candidates in registration order.
    local fallback = index.fallback
    local i, j = 1, 1
    while matches[i] or fallback[j] do
        local position
        if not fallback[j] or (matches[i] and matches[i] < fallback[j]) then
            position = matches[i]
            i = i + 1
        else
            position = fallback[j]
            j = j + 1
        end
        local route = match_route(self, routes[position], path, opts)
        if route then
            return route
        end
    end
end

function M:match(path, method)
    local method_mask = _METHODS[method] or 0
    local routes = self.hash_path[path]
    if routes then
        for _, route in ipairs(routes) do
            if allows_method(route, method_mask) then
                return route.data, { _path = path, _method = method }
            end
        end
    end

    local prefixes = rax_core.prefixes(self.tree, path)
    if not prefixes then
        return
    end
    local opts = { method = method, method_mask = method_mask, matched = {} }
    local route
    if type(prefixes) == "number" then
        route = self:_match_from_routes(self.match_data[prefixes], path, opts)
    else
        for i = #prefixes, 1, -1 do
            route = self:_match_from_routes(self.match_data[prefixes[i]], path, opts)
            if route then
                break
            end
        end
    end
    if route then
        return route.data, opts.matched
    end
end

function M:dump()
    rax_core.dump(self.tree)
end

return M
