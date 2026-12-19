#!/bin/bash
# 一键：装 SessionStart hook，Claude Code 在项目中启动时若该项目未做 ruflo init 则自动后台 init
set -e
mkdir -p ~/.claude/hooks
cat > ~/.claude/hooks/check-ruflo.sh <<'HOOK'
#!/bin/bash
# SessionStart: 定位当前项目根并检查 ruflo init 是否完成，未完成则后台自动 init
# 项目根判定：从启动目录向上找第一个带项目标志的目录（.git/CLAUDE.md/package.json 等），
# 找到即该项目根（子目录启动自动归到根；非 git 的普通项目目录同样适用）；
# 一路到 $HOME 都没有标志（或直接在 $HOME 启动）则跳过，避免在任意目录乱建文件。
# 完成标志只有一项：<项目根>/.claude-flow/config.yaml（ruflo init 生成）。
# 全局装没装 ruflo 命令、插件目录里有没有名字，都不代表本项目 init 过，不作跳过依据。

H="${HOME:-/}"
d="$PWD"; ROOT=""
while [ "$d" != "$H" ] && [ "$d" != "/" ] && [ -n "$d" ]; do
  if [ -e "$d/.git" ] || [ -f "$d/CLAUDE.md" ] || [ -f "$d/AGENTS.md" ] || [ -f "$d/package.json" ] || [ -f "$d/pyproject.toml" ] || [ -f "$d/Cargo.toml" ] || [ -f "$d/go.mod" ] || [ -f "$d/requirements.txt" ] || [ -f "$d/README.md" ]; then ROOT="$d"; break; fi
  d=$(dirname "$d")
done
[ -n "$ROOT" ] || exit 0
cd "$ROOT" || exit 0

# sidecar 种子：项目缺 .claude-flow/memory-package.json 时，若全局 ruflo 内置了
# @claude-flow/memory，就把它的 dist 路径写成 sidecar。否则 init 生成的
# AutoMemory Stop hook 在项目里解析不到该包会失败（实测 doctor --fix 不生成此文件）
if [ -d "./.claude-flow" ] && [ ! -f "./.claude-flow/memory-package.json" ]; then
  DIST=""
  if command -v ruflo >/dev/null 2>&1; then
    RUFLO_BIN=$(readlink -f "$(command -v ruflo)" 2>/dev/null || command -v ruflo)
    RF=$(dirname "$(dirname "$RUFLO_BIN")")
    [ -f "$RF/node_modules/@claude-flow/memory/dist/index.js" ] && DIST="$RF/node_modules/@claude-flow/memory/dist/index.js"
  fi
  if [ -z "$DIST" ]; then
    for c in "$HOME"/.local/share/mise/installs/node/*/lib/node_modules/ruflo/node_modules/@claude-flow/memory/dist/index.js "$HOME"/.config/nvm/versions/node/*/lib/node_modules/ruflo/node_modules/@claude-flow/memory/dist/index.js; do
      [ -f "$c" ] && { DIST="$c"; break; }
    done
  fi
  if [ -n "$DIST" ]; then printf '{"distPath":"%s"}\n' "$DIST" > ./.claude-flow/memory-package.json; fi
fi

[ -f "./.claude-flow/config.yaml" ] && exit 0

# 防并发：mkdir 原子锁（锁目录只存在于 init 进行中，结束即删；
# 上次被强杀留下的死锁会在下次启动时按 pid 回收）
LOCK="./.ruflo-init.lock.d"
if ! mkdir "$LOCK" 2>/dev/null; then
  PID=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then exit 0; fi
  rm -rf "$LOCK"
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
printf '%s' "$$" > "$LOCK/pid"

# 后台跑 init，不阻塞会话启动：有全局 ruflo 就直接用，没有才走 npx
# 无论成功失败都删锁：成功靠 config.yaml 标志防重跑，失败下次启动再重试
if command -v ruflo >/dev/null 2>&1; then INIT_CMD="ruflo init"; else INIT_CMD="npx -y ruflo@latest init"; fi
LOCK="$LOCK" INIT_CMD="$INIT_CMD" nohup bash -c 'eval "$INIT_CMD" >> ./.ruflo-init.log 2>&1; rc=$?; printf "[ruflo-init] rc=%s %s cmd=%s\n" "$rc" "$(date +%F-%T)" "$INIT_CMD" >> ./.ruflo-init.log; rm -rf "$LOCK"' </dev/null >/dev/null 2>&1 &
BG=$!
printf '%s' "$BG" > "$LOCK/pid"
if ! kill -0 "$BG" 2>/dev/null; then rm -rf "$LOCK"; exit 0; fi
echo '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"【Ruflo】本项目未做 ruflo init，已在项目根目录后台自动运行 init（日志 .ruflo-init.log）；失败会自动解锁、下次启动重试。init 完成后重启会话，Ruflo 的 agents/hooks/MCP 才会加载；本次会话先用原生并行子代理。"}}'
HOOK
chmod +x ~/.claude/hooks/check-ruflo.sh

python3 - <<'PY'
import json, os
p = os.path.expanduser("~/.claude/settings.json")
s = json.load(open(p)) if os.path.exists(p) else {}
hooks = s.setdefault("hooks", {}).setdefault("SessionStart", [])
cmd = "~/.claude/hooks/check-ruflo.sh"
if not any(cmd in json.dumps(h) for h in hooks):
    hooks.append({"hooks": [{"type": "command", "command": cmd, "timeout": 10}]})
json.dump(s, open(p, "w"), indent=2, ensure_ascii=False)
print("settings 已合并:", p)
PY
echo "装好了。重启 Claude Code：未做 ruflo init 的项目会自动后台 init，已做过的直接跳过。"
