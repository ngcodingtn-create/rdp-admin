# How the RDP desktop is built

One Windows VM on Google Cloud, a small website on Vercel that turns it on and off, and scripts that rebuild or move it.

```
 Your PC / phone ──RDP (port 47231)──────────────▶  Windows VM "rdp-desktop" (Compute Engine)
        │                                              ├─ boot script  (vm/startup.ps1, from VM metadata)
        │ https                                        ├─ auto-suspend (vm/autosuspend.ps1, every 5 min)
        ▼                                              ├─ unlock watcher (vm/unlock-watcher.ps1)
 rdp-admin.vercel.app (Next.js) ──Compute API────▶     └─ disk: 100 GB (no automatic backups)
   password login → status, start/stop/suspend/resume,
   .rdp download, Windows login, Unlock
```

## The website (`app/`, `lib/`, `proxy.ts`)

| Piece | What it does |
|---|---|
| `app/login/page.tsx`, `app/api/login` | One shared password (`APP_PASSWORD`). Wrong guesses wait 800 ms. A Vercel firewall rule allows 5 tries a minute. |
| `lib/session.ts` | A signed `rdp_session` cookie (jose, HS256, `SESSION_SECRET`), 30 days, HttpOnly, SameSite=Strict. Every POST also checks the `Origin` header. |
| `proxy.ts` | Sends visitors without a session cookie to `/login`. |
| `lib/gcp.ts` | All Google Cloud calls, made as the `rdp-website` service account (key in `GCP_SA_KEY_B64`, or Vercel OIDC → Workload Identity). It reads the VM, runs start/stop/suspend/resume, reads the RDP port the VM reports, and requests an unlock. It also works out the cost from the machine type. |
| `app/dashboard.tsx` | Status and buttons (polls every 3 s while the VM is changing state, every 20 s otherwise), connection details, the Windows login (`RDP_USERNAME`/`RDP_PASSWORD`), Unlock, and cost and timing details. |
| `app/api/rdp` | A ready-made `.rdp` file using the VM's current IP and port. |

The website can only do what its custom roles allow:
- `rdpControl`, on the VM only: get, start, stop, suspend, resume, setMetadata, getGuestAttributes.

## The VM (`vm/`)

| Script | Runs | Purpose |
|---|---|---|
| `startup.ps1` | At every boot, as SYSTEM, from the `windows-startup-script-ps1` metadata | Puts RDP on the `rdp-port` metadata port and reports it (guest attribute `rdp/port`). Grows `C:` after a disk resize. Turns account lockout off and unlocks accounts. Logs failed and successful sign-ins to the serial port. Starts the unlock watcher. |
| `unlock-watcher.ps1` | Always, as SYSTEM | Waits for the `rdp-unlock` metadata key to change (the website's Unlock button), then unlocks every locked account. |
| `autosuspend.ps1` | Every 5 min, as SYSTEM | Suspends the VM after 30 minutes with no RDP connection and no Claude Code activity. |
| `setup-windows.ps1` | At first boot of a `-Fresh` build, or once by hand | Turns on suspend support, sets sessions never to log off, makes RDP smooth, and installs auto-suspend. |
| `tune-for-claude.ps1` | Once, by hand | Adds Defender exclusions, the High performance power plan and long paths. |
| `overnight.ps1` | When you start it | Runs Claude Code unattended through a `PLAN.md` file and suspends the VM when it finishes. |

## Rebuilding and moving (`ops/`, `infra/`)

| Piece | What it does |
|---|---|
| `infra/rdp-desktop.json` | The blueprint, in GitHub: machine, disk, port, firewall and roles. No secrets. Written by `ops/export-blueprint.ps1`. |
| `ops/restore.ps1` | Rebuilds the desktop in any project from the blueprint: `-Fresh` for a clean Windows with the dev tools and desktop setup, or a copy of an existing disk/image. Then repoints Vercel (`ops/point-website.ps1`). |
| `.env.local` | On your PC only: site password, Windows password. Never on GitHub. |

There are no automatic backups: keep work in git or another cloud.
