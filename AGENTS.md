# AGENTS.md — 给 AI 的一键部署手册

你的任务：在这台 Windows 机器上，让 Antigravity（壳）和 Antigravity IDE 的网络请求走本地代理，
并（可选）把壳迁到指定盘、装中文语言包、打 403 补丁。

**不要**自己手写启动器、**不要**给程序加 `--proxy-server`（那个 build 会 `bad option` 直接退出）。
一切通过 `install.ps1` 完成。

---

## 0. 前置检查

```powershell
# 两件套是否存在（任一存在即可继续）
Test-Path "$env:LOCALAPPDATA\Programs\antigravity\Antigravity.exe"
Test-Path "D:\software\Antigravity\Antigravity.exe"
Test-Path "D:\software\Antigravity IDE\Antigravity IDE.exe"

# 代理是否在监听（端口以实际为准，不要假设 7892）
Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' |
  Select-Object ProxyEnable, ProxyServer
```

如果代理没开，先让用户启动他的代理客户端（Clash / FlClash / 爆猫 / v2ray 均可），
并确认节点在 **US / JP / SG**。香港节点会被 Google 判为不支持地区。

## 1. 空转，确认探测结果

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1 -DryRun
```

断言（DryRun 输出里必须出现）：

- `== 1. locate Antigravity shell (2.x)` 后面是 `[ok] <真实路径>` 或 `[warn] not found`
- `== 2. locate Antigravity IDE` 同理
- `== 3. detect proxy port` 后面是 `proxy = http://127.0.0.1:<端口>`

若探测失败（两个都 `not found`），走第 4 节。

## 2. 执行

```powershell
# 基础：生成启动器 + 快捷方式
powershell -ExecutionPolicy Bypass -File install.ps1

# 只处理 IDE
powershell -ExecutionPolicy Bypass -File install.ps1 -Target ide

# 顺便迁到 D 盘
powershell -ExecutionPolicy Bypass -File install.ps1 -MoveShellTo "D:\software\Antigravity"

# 全都要
powershell -ExecutionPolicy Bypass -File install.ps1 -LanguagePack -PatchIDE
```

参数选择规则：

| 用户说了什么 | 加什么参数 |
|---|---|
| "把它移到 D 盘" / "C 盘快满了" | `-MoveShellTo "D:\software\Antigravity"`（目录按用户指定） |
| "汉化" / "中文" | `-LanguagePack` |
| "还是报 403 / agent 终止" | `-PatchIDE` |
| 没提 | 只跑基础命令 |

## 3. 验证（必做）

1. 启动器存在：
   ```powershell
   Test-Path "$env:LOCALAPPDATA\AntigravityLauncher\launch-antigravity.bat"
   Get-Content "$env:LOCALAPPDATA\AntigravityLauncher\launch-antigravity.bat"
   ```
   内容必须含 `set "HTTPS_PROXY=http://127.0.0.1:<端口>"`，且**不含** `--proxy-server`。

2. 代理出口地区：
   ```powershell
   curl.exe -s --socks5-hostname 127.0.0.1:<端口> https://www.cloudflare.com/cdn-cgi/trace | findstr loc=
   ```
   期望 `loc=US` / `JP` / `SG`。若是 `HK` 或 `CN`，让用户换节点，别继续往下排。

3. 程序侧（用户启动过一次之后）：
   ```powershell
   Select-String -Path "$env:APPDATA\Antigravity\logs\language_server.log" -Pattern "Detected location|i/o timeout|PERMISSION_DENIED" |
     Select-Object -Last 5
   ```
   有输出 = 还在直连或地区不对；无输出 = 通了。

## 4. 探测失败的手动指定

```powershell
# 显式端口
powershell -ExecutionPolicy Bypass -File install.ps1 -ProxyPort 7897

# 程序装在非常规位置：改脚本顶部的候选列表，或直接告诉我确切路径，
# 由我在 install.ps1 的 Find-AntigravityShell / Find-AntigravityIde 里补充候选
```

## 5. 已知坑（别重复踩）

| 现象 | 原因 | 处理 |
|---|---|---|
| 双击 exe 没反应、无日志 | 传了 `--proxy-server` | 去掉该参数，只留环境变量 |
| 启动器点了还是 `context deadline exceeded` | 旧进程还在跑，新进程没继承环境 | 全部结束进程后重启 |
| 报 `not available in your location` | 出口在 HK / CN | 换 US / JP / SG 节点 |
| 改了 `HKCU\Environment` 但没用 | 已在运行的 Explorer 不刷新环境块 | 用启动器（即时注入），或注销一次 |
| 移动后自动更新又装回 C 盘 | `resources\app-update.yml` 还在 | 重跑 `-MoveShellTo` |
| 语言包装上仍是英文 | `argv.json` 没 `locale` | IDE 里 `Ctrl+Shift+P` → `Configure Display Language` → `zh-cn` |

## 6. 边界

- 不改服务端、不改账号、不伪造 IP 归属；只调整本机启动方式与环境变量。
- `-PatchIDE` 只改 `resources/app/out/main.js` 两处字符串，并留 `.bak-` 备份。
- 所有写操作都可回滚：删掉启动器目录、恢复 `.bak-` 文件即可。
