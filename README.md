# lua-rax

[English](README_en.md)

lua-rax 是一个基于 Rax 基数树的 Lua HTTP 路由库，按请求方法和路径查找注册的处理器或其他数据。支持静态路径、命名参数和通配符，是 wlua 使用的路由库。[wlua 项目](https://github.com/hanxi/wlua)

## 安装

支持 Lua 5.3、5.4 和 5.5。安装需要 C 编译器和与 Lua 解释器版本一致的开发头文件。Lua 5.5 需要 LuaRocks 3.13.0 或更高版本。

```sh
luarocks install lua-rax
```

以下命令可在 lua-rax 仓库根目录从源码安装。

```sh
luarocks make rockspecs/lua-rax-0.0.2-1.rockspec
```

## 快速上手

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

## 路由规则

| 写法 | 匹配示例 | 提取的参数 |
| --- | --- | --- |
| `/users/me` | `/users/me` | 无 |
| `/users/:id` | `/users/42` | `id = "42"` |
| `/files/*path` | `/files/docs/intro.txt` | `path = "docs/intro.txt"` |
| `/files/*` | `/files/docs/intro.txt` | 无 |
| `/blog/bar*` | `/blog/bar`、`/blog/bar/a`、`/blog/barista` | 无 |
| `/teams/:team/*` | `/teams/core/docs/intro.txt` | `team = "core"`、`[1] = "docs/intro.txt"` |

- 静态路径区分大小写，结尾的斜杠也参与匹配。
- `:name` 从单个路径段捕获非空值。命名通配符 `*name` 可以捕获多段路径或空字符串。与参数或其他通配符组合使用时，单独成段的 `*` 按出现顺序用 `1`、`2` 等整数作为键。
- 路由由固定前缀和末尾的 `*` 组成时，按字符串前缀匹配。`/files/*` 的前缀是 `/files/`，能匹配 `/files/` 和它下面的路径。
- `match` 接收 URL 的路径部分，调用方自行进行 URL 解码。动态路由使用 Lua 模式提取参数，匹配范围可以只覆盖路径的一部分。例如，`/users/:id` 也能从 `/users/42/edit` 中提取 `id = "42"`。

### 匹配顺序

1. 优先返回路径完全相同且允许请求方法的静态路由。
2. 再按固定前缀从长到短查找动态路由。固定前缀是第一个参数段或 `*` 之前的字符串。遇到方法或参数不匹配的候选时，继续查找。
3. 同一个静态路径或同一个固定前缀下，按注册顺序尝试，第一个匹配的路由胜出。

例如，同时注册 `GET /files/*` 和 `GET /files/docs/*` 时，`GET /files/docs/intro.txt` 命中 `/files/docs/*`。若后者只注册了 `POST`，该请求会命中 `/files/*`。

路由规则参考 lua-resty-radixtree。[lua-resty-radixtree 项目](https://github.com/api7/lua-resty-radixtree)

## API

| 调用 | 说明 |
| --- | --- |
| `rax:new()` | 创建一个空路由器。 |
| `router:insert(method, path, data)` | 注册路由，成功时返回 `true`。路径为字符串，`data` 必须是 Lua 真值，例如函数、表或字符串。 |
| `router:match(path, method)` | 命中时返回原样保存的 `data` 和一张参数表。表中包含捕获值、注册时的路径模板 `_path` 和请求方法 `_method`。未命中时结果为 `nil`。 |
| `router:compile()` | 为兼容 lua-r3 保留，始终返回 `true`。路由注册后即可匹配。 |
| `router:dump()` | 打印动态路由使用的基数树，供调试。 |

`insert` 的 `method` 可以是单个大写方法名或方法名数组。支持 `GET`、`POST`、`PUT`、`DELETE`、`PATCH`、`HEAD` 和 `OPTIONS`。传入空数组 `{}` 可匹配任意方法。

`_path` 和 `_method` 用于记录匹配信息，定义捕获参数时请使用其他名称。

## 开发

在 lua-rax 仓库根目录运行 `make test`，可通过 `LUA` 和 `LUA_INCLUDE_DIR` 指定解释器及对应头文件目录。路由测试的用例分类参考了 lua-radix-router。[参考用例](https://github.com/vm-001/lua-radix-router/tree/1030027901c9f65e1270bf97fb1a3733b536dc06/spec)

```sh
make test LUA=lua5.4 LUA_INCLUDE_DIR=/usr/include/lua5.4
```

- CI 在 Lua 5.3、5.4 和 5.5 上运行测试，并验证 LuaRocks 安装。[测试工作流](.github/workflows/test.yml)
- 压测使用 Lua 5.5 对比路由构建耗时、匹配耗时和内存占用。[压测结果与复跑命令](benchmarks/README.md)
- 维护者可在 `main` 上手动运行 `Publish to LuaRocks`，指定发布标签（如 `v0.0.2`）。工作流测试标签对应的代码并验证源码包，再使用仓库 Secret `LUAROCKS_API_KEY` 发布。[发布工作流](.github/workflows/publish.yml)

## 许可证

lua-rax 自有代码使用 MIT 许可证，内置的 Rax 保留 BSD-3-Clause 许可证。[Rax 源码](https://github.com/antirez/rax) · [完整许可证](LICENSE)
