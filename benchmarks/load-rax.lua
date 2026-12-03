return function(dir)
    local lua_file = dir .. "/rax.lua"
    local shared_lib = dir .. "/rax.so"
    local file = io.open(lua_file, "r")
    if file then
        file:close()
    else
        lua_file = dir .. "/lualib/rax.lua"
        shared_lib = dir .. "/luaclib/rax.so"
    end

    local open_core = assert(package.loadlib(shared_lib, "luaopen_rax_core"))
    local core = open_core()
    local env = setmetatable({
        require = function(name)
            if name == "rax.core" then
                return core
            end
            return require(name)
        end,
    }, { __index = _G })
    return assert(loadfile(lua_file, "t", env))(), core
end
