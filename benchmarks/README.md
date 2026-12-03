# 路由匹配压测

对比当前 `lua-rax` 源码与 `skynet_fly` 的 `radix-router`。外部依赖固定在 `657b02f081b41246c5179e341f11538d3709e8c3`。[radix-router 源码](https://github.com/huahua132/skynet_fly/tree/657b02f081b41246c5179e341f11538d3709e8c3/lualib/radix-router)

## 最新结果

2026-12-03，Linux x86-64，Intel Core i5-8260U，GCC 12.2.0，官方 Lua 5.5.1，lua-rax 提交 `8439db8`。固定在逻辑 CPU 2，共注册 50,000 条路由。构建和匹配耗时取 5 轮中位数，每个匹配样本至少运行 0.15 秒 CPU 时间。RSS 在独立进程中测量。

| 场景 | lua-rax | radix-router |
| --- | ---: | ---: |
| 构建 | 151.20 ms | 666.54 ms |
| 构建后 RSS | 44.02 MiB | 74.02 MiB |
| 轮换静态路径命中 | 0.48 µs | 0.66 µs |
| 固定静态 URL 命中 | 0.45 µs | 0.61 µs |
| 单参数命中 | 3.59 µs | 12.04 µs |
| 双参数命中 | 3.72 µs | 18.07 µs |
| 通配命中 | 3.45 µs | 10.86 µs |
| 共前缀命中 | 6.83 µs | 16.20 µs |
| 共前缀未命中 | 3.37 µs | 7.69 µs |
| 字典序靠前的路径未命中 | 0.21 µs | 1.02 µs |
| 字典序靠后的路径未命中 | 0.21 µs | 1.00 µs |
| HTTP 方法未命中 | 0.40 µs | 1.33 µs |

轮换静态路径的命中耗时在两次运行中波动较大，两者的先后顺序发生了变化。表格记录按下方命令完成的复跑结果。

## 测量口径

- 两个实现使用相同的路由和请求。计时前校验处理器、提取的参数及未命中结果，再预热。固定静态 URL 用例始终访问同一路径，其余用例最多轮换 128 个路径。
- 构建耗时包含初始化与注册。匹配测量覆盖单进程的 CPU 时间，包含参数绑定和正常 Lua GC。HTTP、Skynet 调度及业务处理在测量范围之外。
- RSS 在每个实现单独构建、释放输入并触发 GC 后读取。共前缀用例的路由只改变首个参数之后的固定段。

## 复跑

从 `lua-rax` 仓库根目录运行。需要 Lua 5.5、同版本的 C 头文件，以及 Linux 上的 C 编译器、Make、Git 和 `taskset`。`LUA` 和 `LUA_INCLUDE_DIR` 分别指定解释器和头文件目录。从 Lua 源码构建时，可分别指向 `lua-5.5.1/src/lua` 和 `lua-5.5.1/src` 的绝对路径。`ROUTER_CPU` 默认为逻辑 CPU 2，可改为当前进程允许使用的 CPU。

```sh
(
    set -eu
    lua_bin=${LUA:-lua5.5}
    lua_include_dir=${LUA_INCLUDE_DIR:-/usr/include/lua5.5}
    "$lua_bin" -E -e 'assert(_VERSION == "Lua 5.5", _VERSION)'

    mkdir -p tmp
    work=$(mktemp -d "$PWD/tmp/agent-XXXXXX")
    trap 'rm -rf -- "$work"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    export TMPDIR="$work" TMP="$work" TEMP="$work"

    mkdir -p "$work/lua-rax"
    cp Makefile *.c *.h rax.lua "$work/lua-rax/"
    make -C "$work/lua-rax" LUA_INCLUDE_DIR="$lua_include_dir"

    git init -q "$work/skynet_fly"
    git -C "$work/skynet_fly" remote add origin https://github.com/huahua132/skynet_fly.git
    git -C "$work/skynet_fly" fetch --depth=1 --filter=blob:none origin 657b02f081b41246c5179e341f11538d3709e8c3
    git -C "$work/skynet_fly" sparse-checkout set lualib/radix-router
    git -C "$work/skynet_fly" checkout --detach FETCH_HEAD

    unset ROUTER_RSS
    taskset -c "${ROUTER_CPU:-2}" "$lua_bin" -E benchmarks/router.lua "$work/lua-rax" "$work/skynet_fly" 10000 0.15 5
    for backend in lua-rax radix-router; do
        ROUTER_RSS="$backend" taskset -c "${ROUTER_CPU:-2}" "$lua_bin" -E benchmarks/router.lua \
            "$work/lua-rax" "$work/skynet_fly" 10000 0.15 5
    done
)
```
