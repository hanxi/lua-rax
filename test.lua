local rax = require("rax")

local function new_router(routes)
    local router = rax:new()
    for _, route in ipairs(routes) do
        assert(router:insert(table.unpack(route)))
    end
    assert(router:compile())
    return router
end

local function check(router, path, method, handler, template, captures)
    local actual, params = router:match(path, method)
    assert(actual == handler, ("%s %s expected %s, got %s"):format(method, path, tostring(handler), tostring(actual)))
    if handler == nil then
        assert(params == nil, "a miss must leave params absent")
        return
    end

    local expected = { _path = template, _method = method }
    for key, value in pairs(captures or {}) do
        expected[key] = value
    end
    for key, value in pairs(expected) do
        assert(params[key] == value, ("%s: incorrect parameter %s"):format(path, key))
    end
    for key in pairs(params) do
        assert(expected[key] ~= nil, ("%s: unexpected parameter %s"):format(path, key))
    end
    return params
end

local function case(name, run)
    local ok, err = xpcall(run, debug.traceback)
    assert(ok, name .. ": " .. tostring(err))
    print("ok - " .. name)
end

case("empty router and invalid registrations", function()
    local router = new_router({})
    check(router, "/", "GET")
    assert(not pcall(router.insert, router, "GET", false, "handler"))
    assert(not pcall(router.insert, router, nil, "/valid", "handler"))
    assert(not pcall(router.insert, router, "GET", "/valid", nil))
    assert(router:insert("GET", "/valid", "handler"))
    check(router, "/valid", "GET", "handler", "/valid")
end)

case("exact paths and handler identity", function()
    local handler = {}
    local router = new_router({
        { "GET", "/", "root" },
        { "GET", "/panel", handler },
        { "GET", "/clock/12:30", "clock" },
        { "GET", "/clock/12:30/:zone", "clock-zone" },
    })
    check(router, "/", "GET", "root", "/")
    check(router, "/panel", "GET", handler, "/panel")
    check(router, "/panel/", "GET")
    check(router, "/Panel", "GET")
    check(router, "/clock/12:30", "GET", "clock", "/clock/12:30")
    check(router, "/clock/12:31", "GET")
    check(router, "/clock/12:30extra", "GET")
    check(router, "/clock/12:30/UTC", "GET", "clock-zone", "/clock/12:30/:zone", { zone = "UTC" })
    check(router, "/clock/12:31/UTC", "GET")
end)

case("method masks and registration order", function()
    local router = new_router({
        { "GET", "/item", "first-get" },
        { "GET", "/item", "second-get" },
        { { "POST", "PUT" }, "/item", "write" },
        { "GET", "/records/fixed", "static" },
        { "POST", "/records/:id", "dynamic" },
    })
    check(router, "/item", "GET", "first-get", "/item")
    check(router, "/item", "POST", "write", "/item")
    check(router, "/item", "PUT", "write", "/item")
    check(router, "/item", "HEAD")
    check(router, "/records/fixed", "GET", "static", "/records/fixed")
    check(router, "/records/fixed", "POST", "dynamic", "/records/:id", { id = "fixed" })
end)

case("parameters and independent result tables", function()
    local template = "/account/:name/report/:id"
    local router = new_router({ { "GET", template, "report" } })
    check(router, "/account/alice/report/", "GET")
    check(router, "/account/alice/summary/42", "GET")

    local params = check(router, "/account/alice/report/a%20b", "GET", "report", template, {
        name = "alice",
        id = "a%20b",
    })
    params.name = "changed"
    check(router, "/account/alice/report/a%20b", "GET", "report", template, { name = "alice", id = "a%20b" })
    check(router, "/account/bob/report/42", "GET", "report", template, { name = "bob", id = "42" })
end)

case("static path and longest prefix precedence", function()
    local router = new_router({
        { "GET", "/blog/bar*", "bar-prefix" },
        { "GET", "/blog/foo/*", "foo-prefix" },
        { "GET", "/blog/foo/a/*", "a-prefix" },
        { "GET", "/blog/foo/c/*", "c-prefix" },
        { "GET", "/blog/foo/bar", "exact" },
    })
    check(router, "/blog/bar", "GET", "bar-prefix", "/blog/bar*")
    check(router, "/blog/bar/a/b", "GET", "bar-prefix", "/blog/bar*")
    check(router, "/blog/foo/bar", "GET", "exact", "/blog/foo/bar")
    check(router, "/blog/foo/a/b/c", "GET", "a-prefix", "/blog/foo/a/*")
    check(router, "/blog/foo/c/d", "GET", "c-prefix", "/blog/foo/c/*")
    check(router, "/blog/foo/gloo", "GET", "foo-prefix", "/blog/foo/*")
    check(router, "/blog/unknown", "GET")
end)

case("named, empty and unnamed wildcards", function()
    local partition = "/partition/:name/:group/*/*"
    local archive = "/archive/*folder/:version"
    local router = new_router({
        { { "GET", "POST" }, partition, "partition" },
        { "GET", "/files/*path", "file" },
        { "GET", archive, "archive" },
    })
    check(router, "/partition/ada/reports/first/second", "POST", "partition", partition, {
        name = "ada",
        group = "reports",
        [1] = "first",
        [2] = "second",
    })
    check(router, "/files/dir/sub/file.txt", "GET", "file", "/files/*path", { path = "dir/sub/file.txt" })
    check(router, "/files/", "GET", "file", "/files/*path", { path = "" })
    check(router, "/archive/docs/old/2", "GET", "archive", archive, { folder = "docs/old", version = "2" })
    check(router, "/archive/docs/old/2", "POST")
end)

case("adding routes across the indexing threshold", function()
    local fallback = "/index/:id/:item/end"
    local router = new_router({
        { "GET", "/index/:id/item01/end", "first" },
        { "GET", fallback, "fallback" },
    })
    for i = 2, 9 do
        local template = ("/index/:id/item%02d/end"):format(i)
        assert(router:insert("POST", template, i))
        check(router, "/index/user/item01/end", "GET", "first", "/index/:id/item01/end", { id = "user" })
        check(router, ("/index/user/item%02d/end"):format(i), "POST", i, template, { id = "user" })
        check(router, ("/index/user/item%02d/end"):format(i), "GET", "fallback", fallback, {
            id = "user",
            item = ("item%02d"):format(i),
        })
    end
    check(router, "/index/user/item10/end", "POST")
end)
