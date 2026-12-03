local rax_dir, fly_dir, sizes_arg, seconds_arg, rounds_arg, optimized_dir = table.unpack(arg)
if not rax_dir or not fly_dir or rax_dir == "--help" then
    print("Usage: lua benchmarks/router.lua LUA_RAX_DIR SKYNET_FLY_DIR [100,1000,10000] [0.15] [5] [OPTIMIZED_DIR]")
    os.exit(rax_dir == "--help" and 0 or 1)
end

local target_seconds = tonumber(seconds_arg or "0.15")
local rounds = math.tointeger(rounds_arg or "5")
assert(target_seconds and target_seconds > 0 and target_seconds < math.huge, "invalid sample duration")
assert(rounds and rounds >= 1, "rounds must be a positive integer")

local sizes = {}
sizes_arg = sizes_arg or "100,1000,10000"
for size in sizes_arg:gmatch("%d+") do
    local count = assert(math.tointeger(size), "invalid group count")
    assert(count >= 1 and count <= 999999, "group count must be in [1, 999999]")
    sizes[#sizes + 1] = count
end
assert(#sizes > 0 and table.concat(sizes, ",") == sizes_arg, "expected comma-separated group counts")

package.path = fly_dir .. "/lualib/?.lua;" .. package.path
local script_dir = arg[0]:match("^(.*[/\\])") or ""
local load_rax = dofile(script_dir .. "load-rax.lua")
local methods = { "GET" }
local contexts = { GET = { method = "GET" }, POST = { method = "POST" } }
local cases = {
    "static",
    "hot-static",
    "one-param",
    "two-params",
    "catch-all",
    "shared-hit",
    "shared-miss",
    "early-path-miss",
    "late-path-miss",
    "method-miss",
}

local function make_workload(groups)
    local routes = {}
    local queries = {}
    for _, name in ipairs(cases) do
        queries[name] = {}
    end

    local function add(rax_path, radix_path)
        local id = #routes + 1
        routes[id] = { rax_path = rax_path, radix_path = radix_path or rax_path, id = id }
        return id
    end

    local function query(name, path, id, params, method)
        local list = queries[name]
        list[#list + 1] = { path = path, id = id, params = params, method = method or "GET" }
    end

    -- Space the sampled paths evenly across route registration order.
    local samples = math.min(groups, 128)
    local sample = 0
    for index = 1, groups do
        local key = ("%06d"):format(index)
        local static = "/00static/" .. key
        local shared = "/10shared/"
        local shared_suffix = "/item" .. key .. "/end"
        local single = "/20single/" .. key .. "/"
        local double = "/30double/" .. key .. "/"
        local wildcard = "/40file/" .. key .. "/"
        local static_id = add(static)
        local shared_id = add(shared .. ":id" .. shared_suffix, shared .. "{id}" .. shared_suffix)
        local single_id = add(single .. ":id", single .. "{id}")
        local double_id = add(double .. ":id/v/:version", double .. "{id}/v/{version}")
        local wildcard_id = add(wildcard .. "*path", wildcard .. "{*path}")

        if index == 1 + sample * groups // samples then
            sample = sample + 1
            local user = "user" .. key
            query("static", static, static_id)
            query("one-param", single .. user, single_id, { id = user })
            query("two-params", double .. user .. "/v/42", double_id, { id = user, version = "42" })
            query("catch-all", wildcard .. "dir/subdir/file", wildcard_id, { path = "dir/subdir/file" })
            query("shared-hit", shared .. user .. shared_suffix, shared_id, { id = user })
            query("shared-miss", shared .. user .. "/item000000/end")
            query("early-path-miss", "/01missing/" .. key)
            query("late-path-miss", "/90missing/" .. key)
            query("method-miss", static, nil, nil, "POST")
        end
    end

    queries["hot-static"][1] = queries.static[(#queries.static + 1) // 2]
    return routes, queries
end

local function rax_builder(dir)
    local rax
    return function(routes)
        rax = rax or load_rax(dir)
        local router = rax:new()
        for _, route in ipairs(routes) do
            assert(router:insert("GET", route.rax_path, route.id))
        end
        assert(router:compile())
        return router
    end
end

local function build_radix(routes)
    local radix = require("radix-router.router")
    local input = {}
    for i, route in ipairs(routes) do
        input[i] = { methods = methods, paths = { route.radix_path }, handler = route.id }
    end
    return assert(radix.new(input))
end

local function match_rax(router, path, method)
    return router:match(path, method)
end

local function match_radix(router, path, method)
    local params = {}
    return router:match(path, contexts[method], params), params
end

local function match_radix_without_params(router, path, method)
    return router:match(path, contexts[method])
end

local function validate(name, match, router, queries, bind)
    for _, request in ipairs(queries) do
        local id, params = match(router, request.path, request.method)
        assert(
            id == request.id,
            ("%s %s %s: expected handler %s, got %s"):format(
                name,
                request.method,
                request.path,
                tostring(request.id),
                tostring(id)
            )
        )
        if bind and request.params then
            for key, value in pairs(request.params) do
                assert(params and params[key] == value, ("%s %s: wrong parameter %s"):format(name, request.path, key))
            end
        end
    end
end

local function run_batch(match, router, queries, cycles)
    local checksum = 0
    for _ = 1, cycles do
        for i = 1, #queries do
            local request = queries[i]
            checksum = checksum + (match(router, request.path, request.method) or 0)
        end
    end
    return checksum
end

local function measure(match, router, queries)
    collectgarbage("collect")
    local first, operations, checksum = os.clock(), 0, 0
    local elapsed
    local cycles = math.max(1, 128 // #queries)
    repeat
        checksum = checksum + run_batch(match, router, queries, cycles)
        operations = operations + #queries * cycles
        elapsed = os.clock() - first
    until elapsed >= target_seconds
    local expected = 0
    for _, request in ipairs(queries) do
        expected = expected + (request.id or 0)
    end
    assert(checksum == expected * (operations // #queries), "handler checksum changed during measurement")
    return 1e9 * elapsed / operations
end

local function median(values)
    table.sort(values)
    return (values[(#values + 1) // 2] + values[(#values + 2) // 2]) / 2
end

local implementations = {
    { name = "lua-rax", build = rax_builder(rax_dir), match = match_rax },
}
if optimized_dir then
    local build = rax_builder(optimized_dir)
    implementations[#implementations + 1] = { name = "optimized", build = build, match = match_rax }
end
implementations[#implementations + 1] = { name = "radix-router", build = build_radix, match = match_radix }

local rss_backend = os.getenv("ROUTER_RSS")
if rss_backend then
    assert(#sizes == 1, "RSS mode requires one route count per process")
    for _, impl in ipairs(implementations) do
        if impl.name == rss_backend then
            local router, count
            do
                local routes = make_workload(sizes[1])
                router, count = impl.build(routes), #routes
            end
            collectgarbage("collect")
            local status = assert(io.open("/proc/self/status"))
            local rss = assert(status:read("a"):match("VmRSS:%s+(%d+)"))
            status:close()
            assert(router)
            print(("%s: %d routes, %s KiB RSS"):format(impl.name, count, rss))
            return
        end
    end
    error("unknown ROUTER_RSS backend: " .. rss_backend)
end

print(("%s, %d rounds, at least %.3f CPU seconds per match sample"):format(_VERSION, rounds, target_seconds))
for _, groups in ipairs(sizes) do
    local routes, queries = make_workload(groups)
    local numbers = {}
    local no_bind = {}
    for i, impl in ipairs(implementations) do
        numbers[i] = { build = {} }
        for _, name in ipairs(cases) do
            numbers[i][name] = {}
        end
        local router = impl.build(routes)
        for _, name in ipairs(cases) do
            validate(impl.name, impl.match, router, queries[name], true)
        end
        if impl.match == match_radix then
            validate(impl.name, match_radix_without_params, router, queries["two-params"], false)
        end
    end

    for round = 1, rounds do
        -- Alternate which implementation runs first to reduce sensitivity to CPU drift.
        for offset = 0, #implementations - 1 do
            local i = (round - 1 + offset) % #implementations + 1
            local impl, result = implementations[i], numbers[i]
            collectgarbage("collect")
            local first = os.clock()
            local router = impl.build(routes)
            result.build[round] = (os.clock() - first) * 1e3

            for _, name in ipairs(cases) do
                run_batch(impl.match, router, queries[name], 1)
                result[name][round] = measure(impl.match, router, queries[name])
            end
            if impl.match == match_radix then
                no_bind[round] = measure(match_radix_without_params, router, queries["two-params"])
            end
        end
    end

    print(("\n%d routes (%d per family), up to %d paths per case"):format(#routes, groups, #queries.static))
    io.write(("%-18s"):format("case"))
    for _, impl in ipairs(implementations) do
        io.write((" %14s"):format(impl.name))
    end
    print((" %12s"):format("rax / radix"))
    for _, name in ipairs({ "build", table.unpack(cases) }) do
        io.write(("%-18s"):format(name))
        local row = {}
        for i, result in ipairs(numbers) do
            row[i] = median(result[name])
            io.write((name == "build" and " %11.2f ms" or " %11.1f ns"):format(row[i]))
        end
        print((" %11.2fx"):format(row[1] / row[#row]))
    end
    print(("two-params with radix-router, no parameter binding: %.1f ns/op"):format(median(no_bind)))
end
