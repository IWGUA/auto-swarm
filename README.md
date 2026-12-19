# auto-swarm

把 Claude Code 变成"自动蜂群"工作台：两个 Bash 安装脚本 + Ruflo（[ruvnet/ruflo](https://github.com/ruvnet/ruflo)），让每条消息默认按"先拆解 → 建蜂群 → 并行派子代理 → 汇总审查"的流程执行，不需要输入任何触发关键词。

> 本仓库不包含 Ruflo 本体（蜂群运行时、MCP 工具、记忆系统均由 Ruflo 提供）。本仓库做的是：**装 Ruflo（可选自动跑），并往 Claude Code 的全局配置里注册两个 hook 与若干 env，把 Ruflo 蜂群策略注入每次会话。**

## 本次更新了什么（相对旧版）

旧版只有一个 `install-auto-swarm.sh`（28 行）：注册 `UserPromptSubmit` hook 注入"自动并行"提示词，子代理默认用 `haiku`。新版已删除该文件，改为 Ruflo 驱动：

| 文件 | 作用 | 关键点 |
|---|---|---|
| `install-ruflo-auto.sh` | 主安装：装 Ruflo + 注册 MCP + 注册每消息蜂群 hook | 版本门槛 Claude Code ≥ 2.1.292；子代理默认 `sonnet`（可传参）；并发上限 40 |
| `install-ruflo-sessionstart.sh` | 补充：每次在项目中启动时检查本项目是否做过 ruflo init，没做过就在项目根目录后台自动 `ruflo init` | 项目根 = 从启动目录向上找第一个带项目标志（`.git`/`CLAUDE.md`/`package.json` 等）目录（普通非 git 项目同样适用，`$HOME` 本身除外）；完成判定只有根下的 `.claude-flow/config.yaml`；全局有 `ruflo` 命令**不**构成跳过理由；失败自动解锁、下次启动重试 |
| `orca-automation-fresh-session.md`（本地，未入库） | Orca 自动化"一窗一换新会话"配套手册 | 讲 cron + precheck 门控 + fresh 会话机制与模型指定；全文含本机标识，**本次提交排除**，脱敏后另行决定是否发布 |
| `darksward-project-management-playbook-20261219.md`（本地，未入库） | DarKSward 项目管理经验手册（2026-12-19） | 另一内部项目的管理体系，与本仓库脚本主题无关且含内部细节，**本次提交排除**，不归本仓库发布 |

两脚本的分工：`install-ruflo-auto.sh` 管"全局装好 Ruflo 并让每条消息自动用蜂群"，`install-ruflo-sessionstart.sh` 管"每个项目落地 Ruflo"。注意：全局装没装 `ruflo` 命令与项目级 init 是独立的两个维度——第二个脚本只看当前项目做没做过 init（`.claude-flow/config.yaml` 在不在），全局装好了新项目照样自动 init。

## 前置要求

| 依赖 | 说明 |
|---|---|
| Claude Code | 命令行 `claude` 可用，版本 **≥ 2.1.292**（脚本会硬性检查，低版本直接退出） |
| Node.js / npm | `install-ruflo-auto.sh` 用 `npm install -g ruflo@latest` 全局安装 Ruflo；SessionStart 路线用 `npx` |
| Python 3 | 两个脚本都用内嵌 Python 合并 `~/.claude/settings.json` |
| 网络 | 首次安装需下载 Ruflo（npm / npx），需能访问 npm 源 |
| 可写目录 | `~/.claude/` 必须可写；已存在的 `settings.json` 必须是合法 JSON |

## 安装教程

### 第 0 步：先备份全局配置（必做）

两个脚本都会直接改写 `~/.claude/settings.json`（非原子写、无自动备份），且没有卸载逻辑。装之前先手动备份：

```bash
cp ~/.claude/settings.json ~/.claude/settings.json.bak
```

### 第 1 步：主安装（全局 Ruflo + 蜂群 hook）

```bash
bash install-ruflo-auto.sh            # 子代理默认模型 sonnet
bash install-ruflo-auto.sh haiku      # 便宜路线：子代理用 haiku
SUBAGENT_MODEL=opus bash install-ruflo-auto.sh   # 或用环境变量
```

模型优先级：命令行参数 `$1` > 环境变量 `SUBAGENT_MODEL` > 默认 `sonnet`。

这个脚本依次做四件事：

1. 检查 `claude` 命令存在且版本 ≥ 2.1.292，否则退出；
2. 若 PATH 里没有 `ruflo`，执行 `npm install -g ruflo@latest`（已装则跳过，不升级已装版本）；
3. 把 Ruflo 注册为 MCP server：`claude mcp add ruflo -e CLAUDE_FLOW_CWD="$HOME" -- ruflo mcp start`（已注册则跳过）；
4. 写入 `~/.claude/hooks/auto-swarm.sh`（`UserPromptSubmit` hook），并把以下 env 合并进 `~/.claude/settings.json`，hook 注册带去重判断（重复运行不会重复追加）：

| env 键 | 值 | 作用 |
|---|---|---|
| `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` | `1` | 开启 Agent Teams 实验特性 |
| `CLAUDE_CODE_SUBAGENT_MODEL` | 所选模型（默认 `sonnet`） | 子代理默认模型 |
| `CLAUDE_CODE_SUBAGENT_MODEL_FORCE` | `1` | 强制子代理使用上面设定的模型 |
| `CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS` | `40` | 最大并发子代理数 |

### 第 2 步（可选）：项目级自动落地 hook

```bash
bash install-ruflo-sessionstart.sh
```

它写 `~/.claude/hooks/check-ruflo.sh` 并注册为 SessionStart hook。之后每次在**项目**中启动 Claude Code（在子目录启动也会向上找到项目根；项目不一定是 git 仓库，有 `CLAUDE.md`/`package.json` 等标志即可）：

- 若项目根已有 `.claude-flow/config.yaml`（即做过 init），静默跳过；
- 否则用原子锁防并发，在后台执行 init（有全局 `ruflo` 命令就直接 `ruflo init`，没有才走 `npx -y ruflo@latest init`），日志**追加**写 `.ruflo-init.log` 并在结尾留一行 `[ruflo-init] rc=<退出码> ...`，同时提示"init 完成后重启会话，本次先用原生并行子代理"；
- 若从启动目录一路向上到 `$HOME` 都找不到项目标志（如裸目录、直接在 `$HOME` 里启动），直接跳过、不建任何文件；但只要所在目录（或任一祖先目录）带项目标志就会触发——普通非 git 项目（如只有 `CLAUDE.md` 的目录）照样自动 init。

> 锁的行为：锁是项目内的 `.ruflo-init.lock.d/` 目录，init **无论成败结束都会自动删除**——成功靠 `config.yaml` 标志防重跑，失败（`rc≠0`，含进程被杀的 `rc=143`）则下次启动自动重试；仅当 init 进程被 `kill -9` 强杀、锁目录残留时，下次启动会识别锁内保存的 pid 已死并自动回收重跑，无需手动删锁。
>
> init 的副作用请知悉：在该项目生成 `.claude-flow/` 全套、`.mcp.json`，并往项目 `.claude/settings.json` 写入 Ruflo 自己的 hooks（实测**不会覆盖**项目已有的 `CLAUDE.md`）；且同一台机器第一次 init 可能会下载嵌入模型（约 23MB），耗时较久，之后每个项目的 init 都是本地生成、秒级完成。当天多次装新项目若日志停在模型下载阶段，多半是网络到模型源慢，不是卡死。

### 第 3 步：重启 Claude Code

两个 hook 都只在**新会话**生效（SessionStart 路线触发 init 后，还要等 init 完成再重启一轮，Ruflo 的 agents/hooks/MCP 才会被加载）。

## 验证教程

| 检查什么 | 怎么查 | 期望结果 |
|---|---|---|
| Ruflo 已全局安装 | `ruflo --version` | 能打印版本号 |
| MCP 已注册 | `claude mcp list \| grep -i ruflo` | 有 Ruflo server 条目 |
| env 已写入 | 看 `~/.claude/settings.json` 的 `env` 区 | 上表 4 个键齐全 |
| hook 已注册 | 看 `settings.json` 的 `hooks.UserPromptSubmit` / `hooks.SessionStart` | 分别有 `auto-swarm.sh` / `check-ruflo.sh` 条目且无重复 |
| hook 文件可执行 | `ls -l ~/.claude/hooks/` | 两个 `.sh` 都有执行位 |
| 行为验证 | 重启后发一条可拆任务（不带任何关键词），如"并行审查这三个模块并汇总问题" | 模型应先调 Ruflo 的 `swarm_init`（topology=hierarchical）→ `agent_spawn` 登记 → `task_orchestrate` 分派，然后**同一条消息里**并行派子代理；审查多角度、调研多来源、结果交叉核对，并用 `memory_store` 把结果写回。若 Ruflo MCP 不可用，则应退回原生并行子代理并向你说明 |

> 关于脚本末尾的 `/ruflo` 提示：本仓库走的是 npm 全局包 + MCP 注册路线，**不是 marketplace 插件安装**，所以是否弹出插件控制台不作为通过标准；以上表（尤其 MCP 列表 + 行为验证）为准。

## 日常使用

装好后无需任何关键词。典型工作方式：

- **可拆分的任务**（多文件审查、多来源调研、多方案对比）：自动并行派子代理，lead 只拆解/协调/汇总；
- **改代码**：子代理开 git worktree 隔离，避免并行改同一工作区互踩；
- **结果沉淀**：关键结果通过 `memory_store` 存回 Ruflo，供后续任务复用；
- **允许串行的场合**：严格依赖链、单文件小改、提交/重启——此时跳过蜂群，直接做。

成本提示：每条消息都会注入蜂群指令，且默认子代理模型是 `sonnet`、并发上限 40，长任务的 token 消耗会明显高于旧版（旧版子代理是 `haiku`）。敏感于成本时用 `bash install-ruflo-auto.sh haiku` 重装改模型。

## 自定义

| 想改什么 | 改哪里 |
|---|---|
| 子代理模型 | 重跑 `bash install-ruflo-auto.sh <模型>`，或改后手动改 `settings.json` 的 `CLAUDE_CODE_SUBAGENT_MODEL`（注意 hook 提示词里的模型名也要同步，改安装脚本第 42 行的占位符替换逻辑才是根源——安装脚本每次会覆盖生成 hook 文件，不要直接改 `~/.claude/hooks/auto-swarm.sh`，重装就被冲掉） |
| 并发上限 | `settings.json` 的 `CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS`；改安装脚本则改第 56 行 |
| 蜂群提示词全文 | `install-ruflo-auto.sh` 第 42 行（注入到 hook 的 `additionalContext`）；`install-ruflo-sessionstart.sh` 第 23 行是 SessionStart 的提示词 |
| 关掉 Agent Teams | `settings.json` 删除/设 `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=0`（改安装脚本则改第 53 行） |

## 卸载教程

脚本没有自带卸载，按以下步骤手动清理（先备份 `settings.json`）：

1. 编辑 `~/.claude/settings.json`：
   - 删除 `hooks.UserPromptSubmit` 中指向 `~/.claude/hooks/auto-swarm.sh` 的条目；
   - 删除 `hooks.SessionStart` 中指向 `~/.claude/hooks/check-ruflo.sh` 的条目；
   - 删除 `env` 中 `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS`、`CLAUDE_CODE_SUBAGENT_MODEL`、`CLAUDE_CODE_SUBAGENT_MODEL_FORCE`、`CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS` 四键（如有旧版残留的近似键一并清理）；
2. 删除 hook 文件：`rm ~/.claude/hooks/auto-swarm.sh ~/.claude/hooks/check-ruflo.sh`；
3. 移除 MCP 注册：`claude mcp remove ruflo`；
4. （可选）卸载全局 Ruflo：`npm uninstall -g ruflo`；
5. （按项目）删掉各项目里 SessionStart init 留下的 `.ruflo-init.lock.d/`（正常 init 结束会自动删除，仅强杀残留时需手动清）、`.ruflo-init.log`、`.claude-flow/`；
6. 重启 Claude Code。

## 故障排查

| 现象 | 排查 |
|---|---|
| 脚本一跑就退出，提示版本低于 2.1.292 | 先升级 Claude Code；版本提取失败（显示"未知"）时脚本会放行门槛，但后续 MCP 注册可能失败，此时手动确认 `claude --version` |
| `settings.json` 报错 / JSON 解析崩溃 | 安装脚本对已有非法 JSON 会直接崩溃且可能已写入前半段改动；用第 0 步的 `.bak` 恢复后修好 JSON 再重跑 |
| 重复运行后 hook 变多 / 或不变 | 安装脚本有去重（序列化的 hooks 里含目标命令路径就不追加），正常重跑不会重复注册；发现重复时按卸载步骤手动去重 |
| MCP 列表没有 ruflo | 脚本靠 `claude mcp list \| grep -qi ruflo` 子串判断是否已注册，误判时手动执行 `claude mcp add ruflo -e CLAUDE_FLOW_CWD="$HOME" -- ruflo mcp start` |
| 子代理模型没用上我传的模型 | 模型含 `/`、`&` 等字符会被 sed 替换破坏；只用 `haiku`/`sonnet`/`opus` 等纯模型名；env 优先级：参数 > 环境变量 > 默认 |
| SessionStart 触发 init 后失败 / 看起来锁住了 | 先看 `.ruflo-init.log` 尾部的 `[ruflo-init] rc=...` 行：非 0 即失败原因在此行之前。失败会自动解锁，下次启动会话自动重试（不必手动删锁）；若进程被强杀导致 `.ruflo-init.lock.d/` 残留，下次启动也会按 pid 自动回收 |
| 根本没触发 init（项目根无日志无产物） | 依次查三件事：①装完是否**重启过会话**（hook 只在会话启动时跑）；②`~/.claude/hooks/check-ruflo.sh` 是不是新版（开头注释写"向上找第一个带项目标志的目录"，是旧版就重跑安装脚本）；③启动目录向上到 `$HOME` 之前有没有项目标志（`.git`/`CLAUDE.md`/`package.json` 等任一），且不是直接在 `$HOME` 里启动。判定只认项目根的 `.claude-flow/config.yaml`；触发后没生成通常是 init 失败，看上行日志 |
| 以为装了插件却打不开 `/ruflo` 控制台 | 本仓库是 npm + MCP 路线，未走 marketplace；按"验证教程"行为验证为准 |
| Stop hook 报 `[AutoMemory] @claude-flow/memory not resolvable` | init 生成的 AutoMemory hook 在项目里解析不到 `@claude-flow/memory`（该包只存在于全局 ruflo 的 `node_modules` 内）；新版 hook 会在会话启动时自动把内置包路径写进项目 `.claude-flow/memory-package.json`（sidecar，仅一个 `distPath` 字段）自愈（PATH 里找不到 `ruflo` 时按 mise/nvm 全局安装位置兜底查找内置包）。手动修复：同理手写该 sidecar 指向全局 ruflo 的 `node_modules/@claude-flow/memory/dist/index.js`，或在项目里 `npm i -D @claude-flow/memory`（Bun 项目用 `bun add -d`）。注意实测当前版本 `ruflo doctor --fix` **不会**生成这个 sidecar、其检查项也不覆盖此事，不要只跑它就以为修好了 |

## 安全与注意事项

- 两个脚本都会**改写全局** `~/.claude/settings.json`，写入非原子、无备份——装前务必先备份（见第 0 步），不要在多个终端里同时跑安装脚本。
- Ruflo 以 `ruflo@latest` / `npx -y ruflo@latest` 安装，**不锁版本**：存在版本漂移与供应链风险；对版本敏感的场景请改脚本为固定版本并核对哈希。
- SessionStart hook 用带 `~` 的字面量命令路径注册，依赖执行方按 shell 规则展开 `~`；若你的环境不展开，需把 settings 里改成绝对路径。
- 提示词是强约定而非代码强制：给子代理的拆解、交叉核对、worktree 隔离等都靠注入提示词让模型执行；模型不遵守时，改提示词措辞比改脚本逻辑更直接。
- 本地 Orca 手册（未入库）引用了本仓库之外的脚本（如 `scripts/automation/orca_auto_next_precheck.sh`）与本机配置，单独拿这份文档无法从零复刻整套 Orca 流程；它更适合作为机制说明与复刻参考（脱敏后如需发布请另行处理）。

## 提交 GitHub 前清单

- [x] 两份本地文档本次提交**未入库**（已由 `.gitignore` 排除）：`orca-automation-fresh-session.md` 含本机用户名/路径/UUID/短码/端口/模型映射等标识（无明文密钥），脱敏替换为占位符后可另行决定是否发布；`darksward-project-management-playbook-20261219.md` 是 DarKSward 内部项目手册，与本仓库主题无关，不在此仓库发布。
- [x] 脚本已加可执行位（`chmod +x` 后提交，git 记录 100755）；教程里仍用 `bash xxx.sh` 写法以兼容下载场景。
- [x] `.gitignore` 已覆盖 `.claude-flow/`、`.ruflo-init.lock.d/`、`.ruflo-init.log`、`.claude/`、`.mcp.json`、`.swarm/` 与两份本地文档；本项目根下已生成的 `.claude-flow/` 不入库。
- [x] `LICENSE` 已补（MIT）。
- [ ] 在干净环境实测一遍"第 0 步 → 第 1 步 → 重启 → 验证教程"，确认教程与脚本行为一致（尤其 MCP 注册、模型传参、SessionStart 两条分支）。
- [ ] 确认仓库描述与topics等元信息与 README 首段一致。

## Orca 手稿说明（未入库）

本地保留的 `orca-automation-fresh-session.md` 是配套的长篇手册：一窗一个全新会话（fresh session）+ 外层 cron 心跳 + precheck 门控 + 会话结束后由下一班收口关 tab，解决"长会话上下文腐烂"与"无人值守推进"。它与本仓库的 Ruflo 蜂群是并行关系（单会话串行接班 vs 蜂群并行执行）。因该手稿含本机标识且引用了仓库之外的门控脚本，本次提交未包含它；脱敏并补齐依赖后如需发布，可另行决定。
