# Godot Editor: Login-Only Test Against the Deployed API

Normal Godot debug runs keep the development URL (`http://localhost:5000`) and
local-only sync protections. To test the existing New Game profile check
against the configured deployed HTTPS API, start Godot with this process-local
flag:

```powershell
$env:THERESIANS_PRODUCTION_LOGIN_TEST = "1"
& "C:\Users\vince\Documents\Capstone-Project\capstone-theresians-quest\tools\Godot_v4.6.1-stable_win64.exe" --editor --path "C:\Users\vince\.codex\visualizations\2026\09\07\01a07c01-31f2-7e71-aab0-4ba92e24885c\Theresians-Game-android-review-candidate"
```

The login-only mode selects the `production_url` already present in
`Data/api_config.json`. It permits only the existing numeric
`GET /api/game/profile/check/{student_id}` request. Other remote GET routes,
all POST requests, RemoteSync writes, and the production sync outbox remain
blocked or isolated. The mode does not submit credentials by itself.

Godot Output should show `API MODE: PRODUCTION LOGIN TEST (PROFILE GET ONLY)`
and the configured HTTPS API base. If the production URL is missing or invalid,
the API stays disabled rather than falling back to localhost.

To return a PowerShell session to the ordinary local-development selection:

```powershell
Remove-Item Env:THERESIANS_PRODUCTION_LOGIN_TEST -ErrorAction SilentlyContinue
```

Do not set `THERESIANS_PRODUCTION_SMOKE_TEST` for this login-only check; that
existing flag enables the broader production smoke-test mode.
