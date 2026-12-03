local core = require("rax.core")

local function test_tree(name, run)
    local tree = core.new()
    local ok, err = xpcall(run, debug.traceback, tree)
    core.destroy(tree)
    assert(ok, name .. ": " .. tostring(err))
    print("ok - " .. name)
end

local function check_prefixes(actual, expected)
    assert(#actual == #expected)
    for i, id in ipairs(expected) do
        assert(actual[i] == id, ("prefix %d expected %d, got %d"):format(i, id, actual[i]))
    end
end

test_tree("exact lookups and replacing an existing value", function(tree)
    assert(core.find(tree, "/empty") == nil)
    assert(core.insert(tree, "/zero", 0))
    assert(core.find(tree, "/zero") == 0)
    assert(not core.insert(tree, "/zero", 27))
    assert(core.find(tree, "/zero") == 27)
    assert(core.find(tree, "/ze") == nil)
    assert(core.find(tree, "/zero/child") == nil)
end)

test_tree("prefix lookup results and buffer reuse", function(tree)
    local buffer = {}
    assert(core.prefixes(tree, "/missing") == nil)
    assert(core.prefixes(tree, "/missing", buffer) == 0)
    assert(core.insert(tree, "", 1))
    assert(core.insert(tree, "/alpha", 2))
    assert(core.insert(tree, "/alpha/beta", 3))
    assert(core.insert(tree, "/alpha/beta/gamma", 4))
    assert(core.insert(tree, "/alpha/other", 5))

    check_prefixes(core.prefixes(tree, "/alpha/beta/gamma/end"), { 1, 2, 3, 4 })
    check_prefixes(core.prefixes(tree, "/alpha/beta/ga"), { 1, 2, 3 })
    assert(core.prefixes(tree, "/unrelated") == 1)
    local count = core.prefixes(tree, "/alpha/beta/gamma", buffer)
    assert(count == 4)
    check_prefixes(buffer, { 1, 2, 3, 4 })
    assert(core.prefixes(tree, "/alpha/other", buffer) == 3)
    assert(buffer[1] == 1 and buffer[2] == 2 and buffer[3] == 5)
end)

test_tree("binary keys and prefix boundaries", function(tree)
    local key = "/bytes\0key"
    assert(core.insert(tree, "/bytes", 11))
    assert(core.insert(tree, key, 12))
    assert(core.find(tree, key) == 12)
    assert(core.find(tree, "/bytes\0kez") == nil)
    check_prefixes(core.prefixes(tree, key .. "\255"), { 11, 12 })
    assert(core.prefixes(tree, "/bytes\0kez") == 11)
end)

test_tree("reverse iteration skips non-prefix keys", function(tree)
    assert(core.insert(tree, "/blog/", 1))
    assert(core.insert(tree, "/blog/a/", 2))
    assert(core.insert(tree, "/blog/c/", 3))
    assert(core.insert(tree, "/blog/foo", 4))

    local it = core.newit(tree)
    local path = "/blog/a/one"
    assert(core.search(it, path))
    assert(core.prev(it, path) == 2)
    assert(core.prev(it, path) == 1)
    assert(core.prev(it, path) == -1)
    path = "/blog/z"
    assert(core.search(it, path))
    assert(core.prev(it, path) == 1)
    assert(core.prev(it, path) == -1)
    core.stop(it)
end)

test_tree("forward iterator checks the full prefix", function(tree)
    assert(core.insert(tree, "/catalog/banana", 7))
    assert(core.insert(tree, "/catalog/date", 8))
    local it = core.newit(tree)

    local path = "/catalog/banana/details"
    assert(core.search(it, path))
    assert(core.next(it, path) == 7)
    assert(core.next(it, path) == -1)

    path = "/catalog/carrot"
    assert(core.search(it, path))
    assert(core.next(it, path) == -1)

    path = "/catalog/date"
    assert(core.search(it, path))
    assert(core.next(it, path) == 8)
    core.stop(it)
end)
