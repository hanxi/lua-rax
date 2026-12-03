# lua-rax

[简体中文](README.md)

lua-rax is an HTTP router for Lua built on the Rax radix tree. It looks up handlers or other registered values by request method and path. It supports static paths, named parameters, and wildcards, and provides routing for wlua. [wlua project](https://github.com/hanxi/wlua)

## Installation

lua-rax supports Lua 5.3, 5.4, and 5.5. Installation requires a C compiler and development headers that match your Lua interpreter. Lua 5.5 requires LuaRocks 3.13.0 or later.

```sh
luarocks install lua-rax
```

To install from source, run the following command from the lua-rax repository root.

```sh
luarocks make rockspecs/lua-rax-0.0.2-1.rockspec
```

## Quick start

```lua
local rax = require("rax")
local router = rax:new()

router:insert("GET", "/users/me", "current_user")
router:insert({ "GET", "PATCH" }, "/users/:id", "user_by_id")
router:insert("GET", "/files/*path", "serve_file")

local handler, params = router:match("/users/42", "GET")
print(handler, params.id)                 -- user_by_id  42
print(params._path, params._method)       -- /users/:id  GET

local file_handler, file_params = router:match("/files/docs/intro.txt", "GET")
print(file_handler, file_params.path)     -- serve_file  docs/intro.txt

assert(router:match("/users/me", "GET") == "current_user")
assert(router:match("/users/42", "DELETE") == nil)
```

## Route matching

| Route | Example paths | Captures |
| --- | --- | --- |
| `/users/me` | `/users/me` | None |
| `/users/:id` | `/users/42` | `id = "42"` |
| `/files/*path` | `/files/docs/intro.txt` | `path = "docs/intro.txt"` |
| `/files/*` | `/files/docs/intro.txt` | None |
| `/blog/bar*` | `/blog/bar`, `/blog/bar/a`, `/blog/barista` | None |
| `/teams/:team/*` | `/teams/core/docs/intro.txt` | `team = "core"`, `[1] = "docs/intro.txt"` |

- Static paths are case-sensitive, and trailing slashes are significant.
- `:name` captures a nonempty value from one path segment. A named wildcard such as `*name` can capture multiple segments or an empty string. When combined with parameters or other wildcards, a standalone `*` stores its capture under an integer key, starting at `1` in route order.
- A route made up of a fixed prefix and a trailing `*` matches by string prefix. The prefix for `/files/*` is `/files/`, so it matches that path and any path beneath it.
- Pass the path portion of the URL to `match`. The caller handles URL decoding. Dynamic routes use Lua patterns, which can match part of a path. For example, `/users/:id` also captures `id = "42"` from `/users/42/edit`.

### Match order

1. Try exact static paths that allow the request method first.
2. Try dynamic routes from longest to shortest fixed prefix. The fixed prefix is everything before the first parameter segment or `*`. If the method or pattern fails to match, continue to the next candidate.
3. Routes with the same static path or fixed prefix are tried in registration order. The first match wins.

If you register both `GET /files/*` and `GET /files/docs/*`, then `GET /files/docs/intro.txt` matches `/files/docs/*`. If the longer route only allows `POST`, that request matches `/files/*`.

The routing rules draw on lua-resty-radixtree. [lua-resty-radixtree project](https://github.com/api7/lua-resty-radixtree)

## API

| Call | Description |
| --- | --- |
| `rax:new()` | Creates an empty router. |
| `router:insert(method, path, data)` | Registers a route and returns `true` on success. The path is a string. The data can be any truthy Lua value, such as a function, table, or string. |
| `router:match(path, method)` | Returns the registered `data` and a table containing the captures, the original route template in `_path`, and the request method in `_method`. Returns `nil` when no route matches. |
| `router:compile()` | Remains available for lua-r3 compatibility and always returns `true`. Routes are ready to match as soon as they are registered. |
| `router:dump()` | Prints the radix tree used by dynamic routes for debugging. |

`insert` accepts a single uppercase method name or an array of method names. Supported methods are `GET`, `POST`, `PUT`, `DELETE`, `PATCH`, `HEAD`, and `OPTIONS`. Pass an empty array `{}` to match any method.

Choose capture names other than `_path` and `_method`, which hold match metadata.

## Development

Run `make test` from the lua-rax repository root. Use `LUA` and `LUA_INCLUDE_DIR` to specify your interpreter and its header directory. The routing test cases draw on the lua-radix-router spec. [Reference test cases](https://github.com/vm-001/lua-radix-router/tree/1030027901c9f65e1270bf97fb1a3733b536dc06/spec)

```sh
make test LUA=lua5.4 LUA_INCLUDE_DIR=/usr/include/lua5.4
```

- CI runs the tests on Lua 5.3, 5.4, and 5.5 and verifies installation with LuaRocks. [Test workflow](.github/workflows/test.yml)
- The benchmarks compare route construction time, matching time, and memory usage. They include the commands to reproduce the results. [Benchmark results](benchmarks/README.md)
- Maintainers can run `Publish to LuaRocks` manually from `main` with a release tag such as `v0.0.2`. The workflow tests the tagged code and verifies the source rock before publishing with the repository secret `LUAROCKS_API_KEY`. [Publish workflow](.github/workflows/publish.yml)

## License

The lua-rax code is licensed under MIT. The bundled Rax code retains its BSD-3-Clause license. [Rax source](https://github.com/antirez/rax) · [Full license text](LICENSE)
