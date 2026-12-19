#!/bin/bash
# 一键：安装 Ruflo 插件 + 自动蜂群 hook
set -e
# 子代理模型：默认 sonnet；其他人可传参覆盖，如 bash install-ruflo-auto.sh haiku
SUBAGENT_MODEL="${1:-${SUBAGENT_MODEL:-sonnet}}"
echo "子代理模型: $SUBAGENT_MODEL"

if ! command -v claude >/dev/null 2>&1; then
  echo "没找到 claude 命令，先装 Claude Code 再跑这个脚本。"
  exit 1
fi
VER=$(claude --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
echo "Claude Code 版本: ${VER:-未知}"
if [ -n "$VER" ]; then
  LOWEST=$(printf '%s\n2.1.292\n' "$VER" | sort -V | head -1)
  if [ "$LOWEST" != "2.1.292" ]; then
    echo "版本低于 2.1.292，命令行装插件可能不支持，请先升级 Claude Code。"
    exit 1
  fi
fi

echo "==> 安装 Ruflo（npm 全局，绕开 GitHub clone）"
# marketplace add 要 git clone 整个仓库，网络差必超时；走 npm + MCP 注册这条路
if command -v ruflo >/dev/null 2>&1; then
  echo "ruflo 命令已存在: $(ruflo --version 2>/dev/null | head -1)"
else
  npm install -g ruflo@latest
fi

echo "==> 注册 Ruflo MCP server 到 Claude Code"
if claude mcp list 2>/dev/null | grep -qi ruflo; then
  echo "MCP server 已注册，跳过"
else
  claude mcp add ruflo -e CLAUDE_FLOW_CWD="$HOME" -- ruflo mcp start
fi

echo "==> 安装自动蜂群 hook（每条消息自动触发 Ruflo 协调）"
mkdir -p ~/.claude/hooks
cat > ~/.claude/hooks/auto-swarm.sh <<'HOOK'
#!/bin/bash
cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"【自动蜂群·Ruflo】本任务默认用Ruflo协调人海战术：先拆解，能拆成2个以上独立部分的，先调用Ruflo MCP工具 swarm_init（topology=hierarchical）建蜂群、agent_spawn 按角色登记子代理、task_orchestrate 分配任务，然后在同一条消息内并行派全部子代理（model: __SUBAGENT_MODEL__）真正执行，lead只做拆解、协调、汇总审查。审查多角度并行，调研多来源并行，第一批结果派第二批交叉核对，结果用 memory_store 存回Ruflo。改代码子代理开worktree隔离。仅严格依赖链、单文件小改、提交重启允许串行且跳过蜂群。若Ruflo MCP工具不可用，退回原生并行子代理并说明。"}}
JSON
HOOK
sed -i "s/__SUBAGENT_MODEL__/$SUBAGENT_MODEL/g" ~/.claude/hooks/auto-swarm.sh
chmod +x ~/.claude/hooks/auto-swarm.sh

SUBAGENT_MODEL="$SUBAGENT_MODEL" python3 - <<'PY'
import json, os
p = os.path.expanduser("~/.claude/settings.json")
s = json.load(open(p)) if os.path.exists(p) else {}
s.setdefault("env", {}).update({
  "CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS": "1",
  "CLAUDE_CODE_SUBAGENT_MODEL": os.environ.get("SUBAGENT_MODEL", "sonnet"),
  "CLAUDE_CODE_SUBAGENT_MODEL_FORCE": "1",
  "CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS": "40"
})
hooks = s.setdefault("hooks", {}).setdefault("UserPromptSubmit", [])
cmd = "~/.claude/hooks/auto-swarm.sh"
if not any(cmd in json.dumps(h) for h in hooks):
    hooks.append({"hooks": [{"type": "command", "command": cmd}]})
json.dump(s, open(p, "w"), indent=2, ensure_ascii=False)
print("settings 已合并:", p)
PY

echo ""
echo "全部装好。重启 Claude Code，然后："
echo "  1. 敲 /ruflo 看控制台能不能打开（验证插件）"
echo "  2. 发一条可拆任务（不带关键词），看它先调 swarm_init 再并行开子代理（验证自动触发）"
