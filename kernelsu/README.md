# 面向 OPPO Reno7 5G（PFJM10）的 KernelSU 3.3.2 移植

本目录是 KernelSU v3.3.2 针对本机内核 `5.4.254-qgki-gaa96eae94d32` 的移植，以运行时内核模块（late-load）加载，不改动 boot.img / 任何分区。

## 文件放置（重要）

`kernelsu.ko` 放在 `/data/local/tmp/` **根目录**（或任意路径，用 `-m/--module` 指定）：

```
/data/local/tmp/ghostlock54
/data/local/tmp/kernelsu.ko
```

KernelSU 加载逻辑已集成进 `ghostlock54` 本体，**不再需要任何 sh 脚本**。
`ghostlock54` 提权成功后自动：解析 `kallsyms_lookup_name` → `insmod` 模块 →
完成后提示手动打开 KernelSU Manager。

## 配合 GhostLock54 使用

- **当前版本（v7.0+）**：运行 `ghostlock54`（可加 `-m/--module` 指定 ko 路径、`-h/--help` 查看帮助），
  exploit 自动完成提权 + 加载模块，结束后提示手动打开 KernelSU Manager。在 Manager 里给需要的 app 授权后，
  任意已授权 app 的终端里 `su` 即可得到 `u:r:ksu:s0` 的 root shell。
- **v6.x 及以下**：`ghostlock54` 自动执行 `/data/local/tmp/load_ksu_54.sh`（脚本已从本仓库移除，仅历史发行版保留）。

模块是**运行时加载**，重启后需要重新跑一次加载流程（当前版本重新跑 `ghostlock54`）。

## 文件

| 文件 | 说明 |
|---|---|
| `kernelsu.ko` | 预编译模块（KSU_VERSION 32767，uapi 7） |
| `SUMMARY_5.4_KSU.md` | 完整移植记录（所有坑与修复，中文） |
| `src/` | 模块源码（派生自 KernelSU，GPL-2.0） |
| `build.sh` | 交叉编译脚本（需要配套内核源码树） |

## 加载行为（ghostlock54 内置）

1. 默认模式提权成功后释放内嵌的 `kernelsu.ko` 到 `/data/local/tmp/kernelsu.ko`
   （已存在则跳过，`-f` 覆盖；`-m` 指定路径时默认不释放，加 `-f` 才释放/覆盖）
2. `/sys/module/kernelsu` 已存在 → 跳过加载（不卸载、不杀进程）
3. 否则 `finit_module(fd, "kln=0x<runtime_text+0x368354> level=3")`，
   `kln` 由 exploit 泄漏的 text base 直接算出，不读 `/proc/kallsyms`、不需要 root shell
4. 加载失败时回退到一个临时 root shell，退出后按失败状态返回；成功后提示手动打开 KernelSU Manager

## 稳定性说明（重要）

- **不要 rmmod 热换模块**：直钩的 syscall 表项在卸载窗口内被并发进程命中会触发内核恐慌
  （曾实测 panic：`in_group_p` 访问已释放的模块内存）。换版本请重启后在干净状态加载。
- 恢复系统正常状态（SELinux 回到 enforcing、清理内核残留）只能重启。
- 旧版加载脚本（`kernelsu.sh` + `am force-stop/start`）已移除；当时关于 `am` 重定向的节奏
  教训保留在此仅作历史参考，当前由 `ghostlock54` 内部 `finit_module` 加载，不重启 Manager 进程。

## SELinux 模式

- 默认 `enforce`（加载成功后 `setenforce 1`）
- 需要保持当前模式时（如 exploit 破坏过 SELinux 状态、或不想强制）：

  ```sh
  /system/bin/insmod /data/local/tmp/kernelsu.ko kln=0x... level=3 permissive=1
  ```

- 强制模式下，`u:r:kernel:s0` 的 shell 不能执行 `/system/bin` 下的命令（会被拒绝终止）。规避方式：
  - **默认模式**：不依赖 exploit 原地 shell，直接用 KernelSU 的 `su` 拿 `u:r:ksu:s0`；
  - **`-s/--shell`**：exploit 不 setcon，保持 `u:r:kernel:s0`（提权阶段已切 permissive），直接起 root shell（不加载模块）；也可手动 `runcon u:r:shell:s0 sh 脚本`，或 `permissive=1` 加载模块。

## 关键实现（详见 SUMMARY_5.4_KSU.md）

- vendor 内核未导出 `kallsyms_lookup_name` / `security_load_policy` / `policydb_*` / `avtab_*` / `hashtab_*` 等 → 全部用 kln 地址 + 内联 asm `blr` 蹦床调用（同时绕过 KernelCFI）
- 直钩 `sys_call_table`（execve/execveat/newfstatat/faccessat/setresuid），规避 5.4 上 tracepoint 方案对 usap64 的崩溃
- 修复 `strncpy_from_user_nofault` 参数顺序（否则终端里 `su` 永远 not found）
- 5.4 原生 sepolicy 注入（`security_read_policy` → `policydb_read` → 加规则 → `policydb_write` → `security_load_policy`），真正生成 `u:r:ksu:s0` 域
- 绕开 ColorOS 隐藏内核反提权（`oplus_root_check_succ` + `oplus_invoke_syscall` 的 `do_group_exit` 杀进程），补丁为 `ret` / NOP
- su 后端使用 Manager APK 目录下的 `lib/arm64/libksud.so`

## 许可

模块源码派生自 [KernelSU](https://github.com/tiann/KernelSU)（GPL-2.0），`src/` 下各文件保留上游 SPDX 头。按 GPL-2.0 分发。