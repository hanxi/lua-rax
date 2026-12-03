local baseline_dir, optimized_dir, github_routes = table.unpack(arg)
assert(
    baseline_dir and optimized_dir,
    "Usage: lua benchmarks/router-compat.lua LUA_RAX_DIR OPTIMIZED_DIR [GITHUB_APIS_TXT]"
)

local script_dir = arg[0]:match("^(.*[/\\])") or ""
local load_rax = dofile(script_dir .. "load-rax.lua")
local baseline = load_rax(baseline_dir)
local optimized, core = load_rax(optimized_dir)

local tree = core.new()
local results = {}
assert(core.prefixes(tree, "/no-prefix", results) == 0)
assert(core.prefixes(tree, "/no-prefix") == nil)
assert(core.insert(tree, "", 1))
assert(core.insert(tree, "/api", 2))
assert(core.insert(tree, "/api/v1", 3))
assert(core.insert(tree, "/api/v1/users", 4))
assert(core.insert(tree, "/api/zzz", 5))
assert(core.prefixes(tree, "/api/v1/users", results) == 4)
for i = 1, 4 do
    assert(results[i] == i)
end
assert(core.prefixes(tree, "/api/v1/u", results) == 3)
assert(core.prefixes(tree, "/api/v2", results) == 2)
assert(core.prefixes(tree, "", results) == 1)
assert(core.prefixes(tree, "") == 1)
local snapshot = core.prefixes(tree, "/api/v1/users")
assert(#snapshot == 4 and snapshot[4] == 4)
assert(#core.prefixes(tree, "/api/v2") == 2)
assert(#snapshot == 4 and snapshot[4] == 4)
for i = 1, 64 do
    assert(core.insert(tree, ("y"):rep(i), i + 5))
end
local deep_prefixes = core.prefixes(tree, ("y"):rep(65))
assert(#deep_prefixes == 65 and deep_prefixes[1] == 1 and deep_prefixes[65] == 69)
core.destroy(tree)

local function add(routers, method, path, handler)
    for _, router in ipairs(routers) do
        assert(router:insert(method, path, handler))
    end
end

local function same_params(old, new)
    if not old or not new then
        return old == new
    end
    for name, value in pairs(old) do
        if new[name] ~= value then
            return false
        end
    end
    for name, value in pairs(new) do
        if old[name] ~= value then
            return false
        end
    end
    return true
end

local function check(routers, path, method)
    local old, old_params = routers[1]:match(path, method)
    local new, new_params = routers[2]:match(path, method)
    assert(
        old == new and same_params(old_params, new_params),
        ("different match for %s %s: %s vs %s"):format(tostring(method), path, tostring(old), tostring(new))
    )
    return new, new_params
end

local routers = { baseline:new(), optimized:new() }
add(routers, "GET", "/a*", "short-prefix")
add(routers, "POST", "/api/v1/*path", "long-prefix")
add(routers, "GET", "/api/v1/known", "static")
add(routers, "ANY", "/meta/:_method/item", "unrestricted")
add(routers, "GET", "/books/:id/a.b/end", "pattern-fallback")
add(routers, "GET", "/priority/:id/item01/end", "first-indexed")
add(routers, "GET", "/priority/:id/:item/end", "earlier-fallback")
for i = 1, 12 do
    local suffix = ("item%02d"):format(i)
    add(routers, "GET", "/books/:id/" .. suffix .. "/end", i)
    add(routers, "GET", "/tail/:id/" .. suffix, i)
    if i > 1 then
        add(routers, "GET", "/priority/:id/" .. suffix .. "/end", i)
    end
end
add(routers, { "POST", "PUT" }, "/books/:name/item12/end", "separate-method")
for _, router in ipairs(routers) do
    assert(router:compile())
end
add(routers, "GET", "/books/:id/item13/end", 13)
add(routers, "GET", "/books/:id/*path", "catch-all")

assert(check(routers, "/api/v1/known", "GET") == "static")
assert(check(routers, "/api/v1/known", "POST") == "long-prefix")
assert(check(routers, "/api/v1/missing", "GET") == "short-prefix")
assert(check(routers, "/books/abc/axb/end", "GET") == "pattern-fallback")
local handler, params = check(routers, "/books/abc/item12/end", "POST")
assert(handler == "separate-method" and params.name == "abc")
handler, params = check(routers, "/meta/value/item", nil)
assert(handler == "unrestricted" and params._method == "value")
assert(check(routers, "/books/abc/item13/ending", "GET") == 13)
assert(check(routers, "/books/abc/unknown/path", "GET") == "catch-all")
assert(check(routers, "/priority/abc/item01/end", "GET") == "first-indexed")
assert(check(routers, "/priority/abc/item02/end", "GET") == "earlier-fallback")
assert(check(routers, "/tail/abc/item12extra", "GET") == 12)
assert(check(routers, "/tail/abc/item12/tail/xyz/item01", "GET") == 1)
assert(check(routers, "/tail/abc/item01/tail/xyz/item01", "GET") == 1)
assert(check(routers, "/tail/abc/unknown", "GET") == nil)
assert(check(routers, "/zzzz", "GET") == nil)

local nested = { baseline:new(), optimized:new() }
add(nested, "GET", "/a*", "shorter-prefix")
add(nested, "GET", "/alpha/:id/required", "longer-prefix")
add(nested, "GET", "/beta*", "nested-only")
for _, router in ipairs(nested) do
    local compare = router._compare_param
    local reentered = false
    function router:_compare_param(path, route, opts)
        if route.param and not reentered then
            reentered = true
            assert(self:match("/beta/value", "GET") == "nested-only")
        end
        return compare(self, path, route, opts)
    end
end
assert(check(nested, "/alpha/value", "GET") == "shorter-prefix")

local deep = { baseline:new(), optimized:new() }
local names, values = {}, {}
for i = 1, 33 do
    names[i] = "p" .. i
    values[i] = "x"
end
local capture_template = "/captures/:" .. table.concat(names, "/:")
for i = 1, 8 do
    add(deep, "GET", capture_template .. "/item" .. i, i)
end
local request = "/captures/" .. table.concat(values, "/") .. "/absent"
local old_ok, old_result = pcall(deep[1].match, deep[1], request, "GET")
local new_ok, new_result = pcall(deep[2].match, deep[2], request, "GET")
assert(old_ok == new_ok)
if old_ok then
    assert(old_result == new_result)
else
    assert(old_result:find("too many captures", 1, true) and new_result:find("too many captures", 1, true))
end
print("Route compatibility cases passed")

if github_routes then
    local paths = {}
    routers = { baseline:new(), optimized:new() }
    for template in io.lines(github_routes) do
        local route = template:gsub("{([A-Za-z0-9_]+)}", ":%1")
        add(routers, "GET", route, #paths + 1)
        local param = 0
        paths[#paths + 1] = (
            template:gsub("{([A-Za-z0-9_]+)}", function()
                param = param + 1
                return "benchvalue" .. param
            end)
        )
    end
    assert(#paths > 0, "empty GitHub route list")
    for _, path in ipairs(paths) do
        check(routers, path, "GET")
    end
    print(("GitHub fixture: %d requests selected identical handlers and parameters"):format(#paths))
end
