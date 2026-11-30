---
name: antigravity-proxy-deploy
description: Deploy a working proxy/region fix for Google Antigravity (shell 2.x) and Antigravity IDE on this Windows machine - locate both installs, detect the local proxy port, write env-injecting launchers and shortcuts, optionally move the shell to another drive, install the Chinese language pack, or patch the IDE 403 handling.
---

# Antigravity proxy deploy

Use this skill when the user reports Antigravity / Antigravity IDE showing
"Error Loading Models", "context deadline exceeded", "Agent terminated due to error",
or "your account is not eligible ... not available in your location".

## Core fact

Google decides the region by the **egress IP**. Inside Antigravity the actual HTTP client is
`resources\bin\language_server.exe` (a Go binary). It ignores the Windows system proxy and the
Chromium `--proxy-server` switch; it only honours `HTTPS_PROXY` / `HTTP_PROXY` environment variables.
Passing `--proxy-server` makes the app answer `bad option` and exit silently.

## Steps

1. Run the dry run and read the detected paths and port:

   ```powershell
   powershell -ExecutionPolicy Bypass -File install.ps1 -DryRun
   ```

2. Apply:

   ```powershell
   powershell -ExecutionPolicy Bypass -File install.ps1
   ```

   Optional flags: `-MoveShellTo "D:\software\Antigravity"`, `-LanguagePack`, `-PatchIDE`,
   `-Target ide`, `-ProxyPort <n>`, `-LauncherDir <dir>`, `-NoShortcuts`.

3. Verify the generated launcher contains `set "HTTPS_PROXY=..."` and does **not** contain
   `--proxy-server`. Then check the egress country is US/JP/SG, not HK/CN.

4. Tell the user to close every Antigravity process before launching from the new shortcut.

## Failure handling

- Nothing detected: ask for the exact exe paths, or extend the candidate lists in
  `Find-AntigravityShell` / `Find-AntigravityIde`.
- Still timing out: the old instance is still running; kill `Antigravity.exe` and
  `language_server.exe` first.
- `not available in your location`: egress is HK/CN; switch the proxy node.
