# 路由 RadixTree

[lua-rax][lua-rax] 是在 Lua 中实现的自适应 [基数树][基数树] , 基于 [rax][rax] 实现。

用于替换 [wlua][wlua] 框架中的 [lua-r3][lua-r3] 路由库。

规则实现参考 [lua-resty-radixtree][lua-resty-radixtree] 。

## 路径匹配规则

### 1. 完全匹配

```
/blog/foo
```

此时只能匹配 `/blog/foo` 。

### 2. 前缀匹配

```
/blog/bar*
```

它将匹配带有前缀 `/blog/bar` 的路径， 例如： `/blog/bar/a` 、 `/blog/bar/b` 、 `/blog/bar/c/d/e` 、 `/blog/bar` 等。

### 3. 匹配优先级

完全匹配 -> 深度前缀匹配

以下是规则：

```
/blog/foo/*
/blog/foo/a/*
/blog/foo/c/*
/blog/foo/bar
```

| 路径            | 匹配结果       |
|:---------------:|:--------------:|
| /blog/foo/bar   | /blog/foo/bar  |
| /blog/foo/a/b/c | /blog/foo/a/*  |
| /blog/foo/c/d   | /blog/foo/c/*  |
| /blog/foo/gloo  | /blog/foo/*    |
| /blog/bar       |  not match     |

### 4. 参数匹配

示例：

```
/blog/:name
```

会匹配 `/blog/dog` 和 `blog/cat` 。

更多使用方法参考 `test.lua` 。

## 测试

在仓库根目录运行 `make test`，检查路由行为、C 前缀查询和树的删除与重插。可用 `LUA` 和 `LUA_INCLUDE_DIR` 指定 Lua 解释器和对应头文件。静态路径、参数、通配符和方法优先级的用例分类参考了 [lua-radix-router spec](https://github.com/vm-001/lua-radix-router/tree/1030027901c9f65e1270bf97fb1a3733b536dc06/spec)。

CI 在 Lua 5.3、5.4 和 5.5 上运行测试，并验证 LuaRocks 安装。 [测试工作流](.github/workflows/test.yml)

## LuaRocks

支持 Lua 5.3、5.4 和 5.5。安装需要对应的 Lua 开发头文件和 C 编译器。Lua 5.5 请使用 LuaRocks 3.13.0 或更高版本。

发布包可用 `luarocks install lua-rax` 安装。在仓库根目录运行 `luarocks make rockspecs/lua-rax-0.0.2-1.rockspec` 可从当前源码安装。安装后通过 `require("rax")` 加载。

维护者可从 `main` 手动运行 `Publish to LuaRocks` 并指定 `tag`，例如 `v0.0.2`。工作流会检出该标签，运行测试并验证源码包的安装，再用仓库 Secret `LUAROCKS_API_KEY` 上传到 LuaRocks。 [发布工作流](.github/workflows/publish.yml)

## 许可证

lua-rax 自有代码按 MIT 许可发布，内置 Rax 保留 BSD-3-Clause。 [完整许可证](LICENSE)

## 压测

路由构建、匹配和内存的对比结果及复跑命令见[压测说明](benchmarks/README.md)。

## 参考

- [lua-rax][lua-rax]
- [基数树][基数树]
- [wlua][wlua]
- [lua-r3][lua-r3]
- [rax][rax]
- [lua-resty-radixtree][lua-resty-radixtree]

[lua-rax]: https://github.com/hanxi/lua-rax
[基数树]: https://zh.wikipedia.org/wiki/%E5%9F%BA%E6%95%B0%E6%A0%91
[wlua]: https://github.com/hanxi/wlua
[lua-r3]: https://github.com/hanxi/lua-r3
[rax]: https://github.com/antirez/rax
[lua-resty-radixtree]: https://github.com/api7/lua-resty-radixtree

