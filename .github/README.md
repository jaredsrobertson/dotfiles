# dotfiles

CachyOS + Hyprland (Lua config) + QuickShell, shared by two machines:

| Host | Hardware | Detected by |
|---|---|---|
| laptop | Lenovo Legion Pro 5, i7-13700HX, RTX 4070 Laptop (Hybrid/Discrete MUX) | DMI chassis / battery |
| desktop | 9800X3D, RTX 3080 Ti | everything else |

Host config: `.config/hypr/hosts/<host>.lua`, picked at runtime by `hyprland.lua`. Hardware probes (host, GPU card numbers) live in `.config/hypr/hw.lua`, shared with the SDDM greeter. Both hosts pin Hyprland to the GPU driving the display (`AQ_DRM_DEVICES`); the desktop's AMD iGPU is never used.

## Install / update

```sh
curl -fsSL https://raw.githubusercontent.com/jaredsrobertson/dotfiles/main/bootstrap.sh | bash
```

Bare repo in `~/.dotfiles`, work tree `~`. Fish: `dotfiles status`, `dotfiles add <file>` (untracked files are hidden; add explicitly).

Flags: `--no-packages`, `--with-packages`, `--update`, `--with-sddm`, `--no-sddm`. Re-running is safe; it refuses to pull over uncommitted changes. Update mode also lists packages added since the last run, warns if Hyprland is older than the config needs (0.57), re-prompts for SDDM when any greeter file changed, disables units of removed components and lists their packages for removal.

## What needs sudo (bootstrap asks)

- SDDM theme + greeter config, `/usr/local/bin/update-greeter` + sudoers rule (theme colors on the login screen)
- Laptop: `/usr/local/bin/power-helper` + sudoers rule, `/etc/modprobe.d/legion-on-demand.conf`
- AdGuard DNS (NetworkManager + resolved drop-ins)

Root helpers are copied root-owned from `.config/system/`; nothing in `$HOME` runs as root.

## Per machine, once

- `~/.config/scripts/spotify-connect.py login` and `... reader`, sign in to `spotify-launcher` (music panel)
- `~/.config/scripts/setup-autologin.sh enable` (optional: autologin + hyprlock as login screen)
- `~/.config/git/local` for private git settings (untracked)
- `gh auth login` (git credentials)
- Optional, either machine: `~/.config/scripts/setup-agent.sh` (local AI, see below)

## Layout

| Path | What |
|---|---|
| `.config/hypr/` | Hyprland Lua: env, appearance, transparency, power, keybinds, rules, autostart |
| `.config/systemd/user/` | Session daemons (QuickShell, clipboard, EasyEffects, …) started by autostart.lua |
| `.config/quickshell/` | Bar, control center, launcher, clipboard, keybinds, themes, music panel |
| `.config/scripts/` | Glue: power modes, idle, brightness, screenshots, music daemon |
| `.local/bin/theme-switch` | Theme engine: one JSON in `.config/themes/` → Hyprland, QuickShell, kitty, hyprlock, SDDM, GTK, VSCodium |
| `.config/system/` | Root helpers (installed by bootstrap) |
| `.claude/` | Claude Code: user CLAUDE.md, settings (permissions, hooks), hooks |
| `.config/agent/` | Local AI agent: `agent.py`, `config.toml`, venv requirements |

Keybind help in session: `SUPER + /`.

## Local AI (desktop + laptop)

Same script on both machines (NVIDIA): detects role (battery), GPU and VRAM, then installs `ollama-cuda` with a generated service drop-in (context 32K / 16K / 8K by VRAM, shorter keep-alive on the laptop so the dGPU sleeps), the agent venv, Claude Code (native installer, if missing), Open WebUI (user unit, `127.0.0.1:8080`) and Alpaca (Flatpak). **No models are downloaded**: `ollama pull <name>`, then set `[llm].model` in `~/.config/agent/local.toml`.

Tools: open web pages (`open_url`), start apps from `[apps]` (`launch_app`), play music by name through the QuickShell music panel (`music`: "hey jarvis, play feliz navidad"), open QuickShell panels (`ui`: wifi, volume, launcher, clipboard, overview, …), switch themes (`theme`), desktop control (`desktop`: workspaces, move window, volume, mute, brightness, power mode, lock, screen off), read the screen (`look_at_screen`: grim → `[llm].vision_model`, tesseract OCR if the model has no vision), reminders (`timer`: systemd user timers → notification), notes it keeps across sessions (`memory`, `~/.local/state/agent/memory.md`), DuckDuckGo search (`web_search`, `[web].search`), dotfile edits, whitelisted commands here and on the other machine (`[peer].host`, SSH over Tailscale), any other bash command after a keyboard y/N (`shell`, never in voice mode), and coding jobs for `claude -p`. Also: a no-network Python sandbox for math and data (`python`, bubblewrap), files you hand it (`read_document` or `agent -f file.pdf "question"`: PDF text, images via the vision model, text; readable dirs in `[files].read_roots`), and a plan + self-check round for requests with several parts (`[agent].self_check`). Research mode (`research`: the model writes a few searches, the top pages are read, and a fresh model call answers with [n] citations; `[research]`) and helper agents (`delegate`: a sub-task runs in a fresh, empty context on the same model, one at a time, and returns a report; `[subagents]`). Meaning search (opt-in: set `[embeddings].model` to an embedding model you pulled): saved notes are picked by relevance to each request and `memory search` finds them by meaning; `search_notes` searches the files in `[knowledge].folders` (md, txt, PDF, …) and cites `path:line`. Index in `~/.local/state/agent/index.sqlite`, updated incrementally on each search (small changes) or with `agent --index`. MCP servers (stdio) from `[mcp.servers.NAME]` in local.toml: only enabled ones start, `tools` limits what the model sees, each call is confirmed unless `confirm = false`; `agent --mcp` lists them. Gaming mode (`power-mode.sh gaming-on`, the battery panel, or "hey jarvis, gaming mode") unloads all Ollama models and pauses voice (Whisper unloaded) until it ends.

Voice (optional): openWakeWord wake word (`[voice].wake_word`: built-in `hey_jarvis` by default, `alexa`, `hey_mycroft`, `hey_rhasspy`, or a path to a custom `.onnx`) or push-to-talk (`SUPER + SHIFT + A`, or click the bar's mic icon) → Silero VAD → faster-whisper (hotwords from `[voice].hotwords`, `[apps]` and theme names) → agent → Piper or Kokoro (`[voice].tts_engine`). Replies are spoken sentence by sentence while the model is still writing; "hey jarvis" (or the keybind) while it talks or thinks stops it ("hey jarvis, stop"); for `follow_up_s` after a reply it listens without the wake word. The bar shows the state (listening / recording / thinking / speaking). Bigger Whisper models (`distil-large-v3`, `large-v3-turbo`) and Kokoro are opt-in: set them in `[voice]`, then `agent --fetch-voice`.

```sh
ssh desktop -t 'tmux new -A -s agent-setup ~/.config/scripts/setup-agent.sh'   # one sudo prompt, then unattended; re-run safe
agent                      # agent REPL (tools)   /model NAME, /models, /chat, /tools, /clear
agent --chat               # plain chat, streamed, no tools
agent "why did quickshell restart?"   agent --model NAME …   agent --models
agent --fetch-voice        # voice models, only when you ask
agent --voice              # wake word loop   (--enable-voice on setup: user unit agent-voice)
agent --voice-debug        # mic level + wake-word score live; --device N, --threshold X; agent --devices
agent --ptt                # push-to-talk: wake the running voice loop (SUPER+SHIFT+A)
agent --check [--voice]    # health: API, model, tool call, GPU offload, ssh, voice libs
```

Flags: `--no-voice`, `--no-webui`, `--no-alpaca`, `--upgrade-ui`, `--enable-voice`, `--no-sudo`, `--no-check`. Open WebUI runs with `OFFLINE_MODE=True` (no Hugging Face downloads; document upload/voice in the web UI need that removed).

Guardrails live in code, not the prompt: file tools only under `[files].roots` (symlinks resolved, deny list), commands only by whitelisted argv prefix with no shell, every write / risky command / Claude job asks y/N (spoken "confirm" in voice mode; no TTY → refused), every tool call logged to `~/.local/state/agent/actions.jsonl`, old file versions backed up next to it. Per-machine overrides (model, peer host): `~/.config/agent/local.toml` (untracked, seeded by setup).
