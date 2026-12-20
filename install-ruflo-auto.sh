#!/bin/bash
# 一键：安装自动并行 hook（Claude Code 原生子代理 / 内置 Teammate）
set -e
# 子代理模型：默认 sonnet；其他人可传参覆盖，如 bash install-ruflo-auto.sh haiku
SUBAGENT_MODEL="${1:-${SUBAGENT_MODEL:-sonnet}}"
echo "子代理模型: $SUBAGENT_MODEL"

if ! command -v claude >/dev/null 2>&1; then
  echo "没找到 claude 命令，先装 Claude Code 再跑这个脚本。"
  exit 1
fi
echo "==> 安装自动并行 hook（每条消息自动触发原生子代理 / Teammate 并行）"
mkdir -p ~/.claude/hooks
cat > ~/.claude/hooks/auto-swarm.sh <<'HOOK'
#!/bin/bash
cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"【自动并行】本任务默认人海战术：先拆解，能拆成2个以上独立部分的全部并行派子代理（同一条消息内发出全部Agent调用；长协作可用Claude Code内置teammate/Agent Team分工配合，子代理模型 __SUBAGENT_MODEL__），lead只做拆解、派活、汇总审查，不串行干批量活；调研、审查、多文件阅读类任务默认至少派2个子代理并行（如按模块/文件分工），不得由lead单线程读完所有文件，仅单文件短任务例外。审查多角度并行，调研多来源并行，第一批结果派第二批交叉核对，关键结论记入项目记忆或结论文件以便后续复用。改代码子代理开worktree隔离。仅严格依赖链、单文件小改、提交重启允许串行。"}}
JSON
HOOK
SUBAGENT_MODEL="$SUBAGENT_MODEL" python3 -c 'import os; p=os.path.expanduser("~/.claude/hooks/auto-swarm.sh"); s=open(p).read().replace("__SUBAGENT_MODEL__", os.environ["SUBAGENT_MODEL"]); open(p,"w").write(s)'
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
echo "全部装好。重启 Claude Code，然后发一条可拆任务（不带关键词），看它在同一条消息内并行派出子代理（验证自动触发）。"
