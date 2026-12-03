# 路由匹配压测

对比当前 `lua-rax` 源码与 `skynet_fly` 的 `radix-router`。外部依赖固定在 `657b02f081b41246c5179e341f11538d3709e8c3`。[radix-router 源码](https://github.com/huahua132/skynet_fly/tree/657b02f081b41246c5179e341f11538d3709e8c3/lualib/radix-router)

## 最新结果

2026-12-03，Linux x86-64，Intel Core i5-8260U，Lua 5.4.8。固定在一个逻辑 CPU 上，共注册 50,000 条路由。耗时取 5 轮中位数，RSS 在独立进程中测量。

| 场景 | lua-rax | radix-router |
| --- | ---: | ---: |
| 构建 | 162.39 ms | 798.38 ms |
| 构建后 RSS | 43.43 MiB | 71.85 MiB |
| 静态命中 | 0.47 µs | 0.64 µs |
| 固定静态 URL 命中 | 0.53 µs | 0.60 µs |
| 单参数命中 | 3.83 µs | 9.79 µs |
| 双参数命中 | 4.11 µs | 13.79 µs |
| 通配命中 | 3.51 µs | 7.87 µs |
| 共前缀命中 | 7.35 µs | 12.70 µs |
| 共前缀未命中 | 3.30 µs | 6.88 µs |
| 字典序靠前的路径未命中 | 0.20 µs | 0.79 µs |
| 字典序靠后的路径未命中 | 0.19 µs | 0.85 µs |
| HTTP 方法未命中 | 0.41 µs | 1.20 µs |

## 测量口径

- 两个实现使用相同的路由和请求。计时前校验处理器、提取的参数及未命中结果，再预热。固定静态 URL 用例始终访问同一路径，其余用例最多轮换 128 个路径。
- 构建耗时包含初始化与注册。匹配测量覆盖单进程的 CPU 时间，包含参数绑定和正常 Lua GC。HTTP、Skynet 调度及业务处理在测量范围之外。
- RSS 在每个实现单独构建、释放输入并触发 GC 后读取。共前缀用例的路由只改变首个参数之后的固定段。

## 复跑

从 `lua-rax` 仓库根目录运行。需要 Lua 5.4、匹配的 C 头文件和 Linux 工具链。`LUA_INCLUDE_DIR` 可指定头文件目录，`ROUTER_CPU` 可指定允许使用的逻辑 CPU。

```sh
(
    set -eu
    mkdir -p tmp
    work=$(mktemp -d "$PWD/tmp/agent-XXXXXX")
    trap 'rm -rf -- "$work"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    export TMPDIR="$work" TMP="$work" TEMP="$work"

    mkdir -p "$work/lua-rax"
    cp Makefile *.c *.h rax.lua "$work/lua-rax/"
    make -C "$work/lua-rax" LUA_INCLUDE_DIR="${LUA_INCLUDE_DIR:-/usr/local/include}"

    git init -q "$work/skynet_fly"
    git -C "$work/skynet_fly" remote add origin https://github.com/huahua132/skynet_fly.git
    git -C "$work/skynet_fly" fetch --depth=1 --filter=blob:none origin 657b02f081b41246c5179e341f11538d3709e8c3
    git -C "$work/skynet_fly" sparse-checkout set lualib/radix-router
    git -C "$work/skynet_fly" checkout --detach FETCH_HEAD

    taskset -c "${ROUTER_CPU:-2}" lua benchmarks/router.lua "$work/lua-rax" "$work/skynet_fly" 10000 0.15 5
    for backend in lua-rax radix-router; do
        ROUTER_RSS="$backend" taskset -c "${ROUTER_CPU:-2}" lua benchmarks/router.lua \
            "$work/lua-rax" "$work/skynet_fly" 10000 0.15 5
    done
)
```
