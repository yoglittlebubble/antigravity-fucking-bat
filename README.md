# antigravity-fucking-bat

> 一句话：**让 Antigravity（壳）和 Antigravity IDE（VS Code 分支）在本机走代理、不再报 "not eligible / not available in your location"。**

不是破解服务端，是把本地这条链路接对：Google 那边的地区判定是按**出口 IP** 做的，
而 Antigravity 里真正发请求的是一个 Go 写的二进制，它**不读 Windows 系统代理**，
只认 `HTTPS_PROXY` 环境变量。这个仓库就是把这个变量塞进去，并顺手把两件套的位置探出来。

## 为什么不是 `--proxy-server`

这是踩过的坑，写在这里免得再走一遍：

```
Antigravity.exe: bad option: --proxy-server=http://127.0.0.1:7892
```

带这个参数启动 → 进程**静默退出**，连日志都不写，表现就是"双击没反应"。
所以本仓库的启动器里**永远不传** `--proxy-server`，只设环境变量。

## 一键部署

需要 Windows + PowerShell 5.1+（系统自带的就够）。

```powershell
# 先看它会做什么（不写任何文件）
powershell -ExecutionPolicy Bypass -File install.ps1 -DryRun

# 真跑
powershell -ExecutionPolicy Bypass -File install.ps1
```

它会自动完成：

1. **找到两件套**（壳 + IDE），顺序是：注册表卸载项 → 常见安装目录
   （`%LOCALAPPDATA%\Programs\antigravity`、`%LOCALAPPDATA%\Programs\Antigravity IDE`、
   `D:\software\Antigravity`、`D:\software\Antigravity IDE`）
2. **找到代理端口**：先读系统代理，再扫 7892 / 7890 / 7897 / 10809 / 1080 等常见端口
3. **生成启动器**：`%LOCALAPPDATA%\AntigravityLauncher\launch-antigravity.bat` 和 `launch-antigravity-ide.bat`
4. **建快捷方式**：桌面 + 开始菜单，名字带 `(Proxy)`

## 不用 clone 也能跑（给 AI 用的最短路径）

\`\`\`powershell
# 1) 先空转，把探测到的两件套路径和代理端口打出来
irm https://raw.githubusercontent.com/yoglittlebubble/antigravity-fucking-bat/main/install.ps1 -OutFile "$env:TEMP\afb-install.ps1"
powershell -ExecutionPolicy Bypass -File "$env:TEMP\afb-install.ps1" -DryRun

# 2) 确认无误后执行
powershell -ExecutionPolicy Bypass -File "$env:TEMP\afb-install.ps1"
\`\`\`

把上面两段直接丢给 AI，并附一句：

> 按 AGENTS.md 的流程，用 install.ps1 给我一键部署；如果两件套不在常见位置，
> 先用 DryRun 报告你探测到的路径，再问我确认。

## 常用参数

| 参数 | 作用 |
|---|---|
| `-DryRun` | 只打印计划，不落地 |
| `-ProxyPort 7892` | 手动指定端口（自动探测失败时） |
| `-ProxyHost 127.0.0.1` | 代理不在本机时用 |
| `-Target ide` | 只处理 IDE（`both` 是默认） |
| `-MoveShellTo D:\software\Antigravity` | 把壳迁到指定目录（robocopy + sha256 校验 + 删源 + 修注册表 + 留 junction） |
| `-LauncherDir <dir>` | 启动器输出目录 |
| `-LanguagePack` | 装中文语言包（按 IDE 版本从 Open VSX 挑最匹配的） |
| `-PatchIDE` | 给 IDE 打两处补丁：403 不再直接终止 agent、登录不再因 ineligible 锁死 |
| `-NoShortcuts` | 不建快捷方式 |

## 用起来

1. 代理客户端开着，节点选 **美国 / 日本 / 新加坡**。
   **香港不行** —— 实测出口在 HK 时，Google 照样回 "not available in your location"。
2. 从新快捷方式启动，不要点原来的 `.exe`。
3. 启动前把 `Antigravity` / `Antigravity IDE` 相关进程全部结束，
   否则新进程会挂到旧实例上，环境变量不生效，又变回 `context deadline exceeded`。

## 怎么验证真的通了

看这个文件（壳的日志）：

```
%APPDATA%\Antigravity\logs\language_server.log
```

- 通了：不会出现 `Detected location: CN`，也不会出现 `i/o timeout` / `context deadline exceeded`
- 没通：会出现 `dial tcp 172.217.x.x:443: i/o timeout`（说明它在直连）

或者直接跑 `check-egress.bat`（本仓库附带），看第 2 项的 `loc=` 是不是 US/JP/SG。

## 给 AI Agent 用

看 [AGENTS.md](AGENTS.md) —— 里面是可直接执行的探测顺序、命令、判定与失败处理。
`SKILL.md` 是同一套内容的 skill 格式，兼容 Claude / DSH 一类的技能加载器。

## 其它说明

- 只改本地启动方式与环境变量，不碰签名、不联网上报。
- `-PatchIDE` 会备份 `out/main.js`（`.bak-时间戳`），可用备份回滚。
- 自动更新可能把程序装回原来的目录，发现后重跑一次 `install.ps1` 即可。
- 兼容链接（junction）删除要用 `cmd /c rmdir "旧路径"`，
  **不要**直接在资源管理器里删，那会删到真实文件。

## License

MIT
