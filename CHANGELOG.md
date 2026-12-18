# CHANGELOG

规则与门禁的版本历史。`CLAUDE.md` 与 `rules/*.md` 不留历史节（rules-discipline 第 5 条），
历史一律记在这里；逐条改动细节见 `git log`，提交信息即变更说明。

## 0.0.81 — 2026-12-18

**又一次审查之后的修正：规则里没有检查判的 9 节挪到项目本地；一大批漏判与误判改掉；heredoc 的认法收成一份共用的库；钩子在判定脚本不在、状态目录写不进、没有 gawk 时不再拦死或不判。没有新加规则。**

挪到项目本地的 9 节（本包只收有检查判的规则，`rules/sop-first.md`「边界」）：
- `rules/sop-first.md`：删掉「推论」「好门禁的三个性质」两节，「边界」里删掉「出路本身要过得了别的闸」「单独立的每一道写明它拦的是哪几次已经发生的事」「每道门禁、每个钩子写退役判据」三条。
- `rules/show-me-test.md`：删掉「判据是测试」「最终判据由项目定」两节。
- `rules/kb-discipline.md`：删掉第 2 条「每条带出处与状态」、第 3 条「显式记录「不知道」」、第 4 条「矛盾比空白更糟」、第 6 条「能用表就别用段落」、第 7 条「不用管阅读顺序」；剩第 1、5、8 条，条号不重编。
- 本包里指向这几节的 9 处跟着改掉。项目要照旧守这几节的，写进自己的 `.claude/rules/`。

规则文字跟着脚本改的：
- `rules/sop-first.md` 拒绝要带出路那张表：`bad` 与 `howto` 之间先走了 `exit`、`return`、`continue`、`break` 或到了行首的 `}` 不算；`die` 后面只接重定向或 `||` 的也算只带一句话；直接打印的 `✗` 的出路要是注释之外的 `→` 行。
- `rules/command-safety.md`：S7 认 source 的库设的 `pipefail`，新加逐行豁免 `# shell-lint:pipe-early-exit-intended <理由>`（理由至少 8 个字）；S8 认字面的 `/proc`、`/sys`；手敲命令的管道一条写明换行之后读 `$?` 的也拦，引号与注释里写的 `pipefail` 不算。
- `rules/rules-discipline.md`：劝阻句只管指向变更史的链接（路径里带 history 或「历史」）；项目这一组的射程加上 `.claude/rules-lint-files` 登记的文件，写法是一行 `<路径或通配>  # 理由`，理由至少 4 个字。
- `rules/code-discipline.md`：项目侧配置写成三份，补上 `.claude/naming-sweep-exclude`（只记欠账，不改扫描范围）。
- `rules/preflight-discipline.md`：`inputs-changed` 登记的路径下被 `.gitignore` 忽略的文件也算输入（字节码缓存与带 `CACHEDIR.TAG` 的目录除外）；文件头只有 `admission: always` 与 `run-condition: none` 的，没有 python3 也照跑。
- `rules/communication-discipline.md`：借用说法的原文引用可以是冒号之后紧跟的围栏；`session-check-sources` 认 `fork`。
- `rules/pushback-discipline.md`：警告记录目录下点开头的占位文件之外每一份都查，文件名的日期要在日历上有。
- 规则里拿使用者项目的真编号举的例子，换成 `D12 示例决策`、`e12_example_measurement`。

文档与模板：
- `README.md`：手动装法改成拷进去时去掉 `.git` 与本包的 `CLAUDE.md`；写明钩子要在项目的 `.claude/settings.json` 里自己注册，落点表补上 `.claude/warnings/.keep`。
- `templates/CLAUDE.project.md`：去掉一处位置指代（新装的中文项目第一次跑 doc-lint 就红在这里）；`records/` 一行写明要先登记 `.claude/root-entries`；shell-lint 的说明改指 S1 到 S10。
- `GLOSSARY.md`：删掉 8 个本包规范与脚本里都不用的术语（变异清单、对照组、快档、慢档、全量、剪枝跑、钉回快档、确定性模型），「准入条件」改叫「准入」。
- `skills/gate/SKILL.md`：本地阶段判别力、规则纪律（项目本地）两行照脚本现在判的写。

共用的库：
- 新文件 `scripts/shell-heredoc.py`：找 heredoc 的开头（不认 `<<<`，算术 `((…))` 里的 `<<` 不算）与收尾行。`duplicate-definitions.py`、`code-length.py`、`gate-overlap.py`、`handback-scratch.py`、`pattern-process.py` 改用它。
- `source-files.py`：新加 `report_not_run`，duplicate-definitions、relay-timing-lint、code-name-lint、code-length 跳过的文件逐个报给 `gate.sh` 的「本次未跑」；仓根不在时报错退 2，坏软链接照没跑报，不再抛调用栈。
- `break-switch-selftest.py`：新加 `refuse_misused_break_switch`，弄坏开关的值认不出、或在 `--check`、`--hook`、`proc.py` 正常子命令下设着，都退 2。
- `session-transcript.py`：新加 `agent_transcript_path`，子 agent 里也找得到自己的记录。

门禁核心：
- `gate.sh --staged` 改用 `flock` 占位，两趟同时起不再在同一棵树上互相干扰。
- `lib.sh` 的 `diff_base`：本地提交都已推上去时取 HEAD，不再退到 `HEAD~1`（新克隆的仓里上一版抬的版本不再替这一次的改动作保）；默认分支不叫 master、main 时认 `origin/HEAD` 指的那一支，都认不出时按当前分支算。
- `gate.sh` 不再写死使用者项目的两个文件名，改读 `.claude/rules-lint-files`。
- `bump.sh`：新号不比旧号大、各仓已是这个号、没声明语言的都拒绝。
- `i18n-sync.sh`：`--update` 遇到译本仓共享路径下有没提交、又不是上一次同步写进去的文件时，那个仓不动；校验时比译本仓的 `I18N`；`--stamp` 给的是本仓语言或没声明的语言时拒绝。
- `preflight.py`：`inputs-changed` 登记的路径下被忽略的文件算输入；`single-instance` 认得出合写选项起的另一个实例（`bash -eo pipefail`、`python3 -Wonce`）。
- `stage-selftest.sh`：期望非 0 而没写 `want=` 或 `# expect-want:` 的用例判错；有样本目录却登记不出用例的阶段进「没有用例」；只配了期望退 0 的用例的阶段记「本次未跑」；认不出的选项退 2；bash 5.1 以下不用带进程号的 `wait -n`。
- `check.sh`、`gate.sh`、`push-all.sh`：项目根给相对路径照常跑。`push-all.sh` 在本仓语言不在 `languages=` 里时一个都不推。`check.sh` 在 `tee` 没写成时判红。
- `install.sh`：经软链接调用时也认得出是装到自己身上。
- `manifest.sh`：文件名带空白时拒绝并给出路，清单先算进临时文件再写回。
- `env.sh`：缺 python3 时别的项照查，把 python3 报成缺失。
- `selftest.sh`：输入登记去掉 `../CLAUDE.md`，不带它的副本不再被准入拒掉。

各道检查的漏判与误判：
- `shell-lint.sh` 与 `gate-lint.sh`：扫到 0 个脚本退 77；不扫 `.git` 下的文件。
- `shell-lint.sh`：S2、S3 认变量赋值前缀、`timeout`、`nohup` 这类包装、`\pkill`、带引号的命令名、`-f` 在别的带值选项之后；S4 认 git 与子命令之间带值的全局选项、写成变量的 git；S5 只认 `:?` 是守卫，续行并成一行再判；S6 认 `wait` 后面接 `;`、`&&`、`||`、重定向这些；S7 认 `|&`、`--quiet`、`--silent`、`-q` 在别的选项后面、跨行的管道、`shopt -so pipefail`，并跟着 source 往下找 `pipefail`；S10 认 `--bytes`、`--characters`，往外打的命令加上 `warn`、`ok`、`die`。
- `gate-lint.sh`：`die` 后面只接重定向或 `||` 的判红；成功句认单引号与花括号里的 `ok`；只排本包自己那份 `lib.sh`，项目门禁目录里同名的照扫；`→` 窗口不认注释行；python f 串里的颜色占位认得出；`bad` 的窗口在 `howto` 之前遇到 `exit`、`return`、`continue`、`break` 或行首的 `}` 就到头。
- `doc-lint.sh`：一份都没检查到退 77；围栏里的 `## 历史版本` 不再让后面的正文躲开扫描；认 `~~~` 围栏，围栏行不再判成删除线；自称的豁免词只挖掉那个词，不再放过整行；kb 的时间指代只认 `YYYY-MM-DD` 当日期；按 `CACHEDIR.TAG` 认编译目录，不再跳过任何叫 `target` 的目录；警告记录查后缀与日历；「进行」后面接标点、中、的、着、业时不判；「上一条」「下一条」「本文件」照规则判，日常用法排掉。
- `lib.sh` 新加 `date_on_calendar`：changelog-lint、doc-lint 与警告记录的日期要在日历上有。
- `rules-lint.sh`：数字区间不再当日期；历史指向认反引号里与裸写的路径；记录小节按标题整个比，标题末尾的括注先去掉；第 8 条在围栏里照判；论证小节的标题词后面要紧跟标点或空白。
- `number-name-sync.sh`：比对前去掉内层括注与编号后面的空格（与 doc-lint 一致）；认 `.md` 里隔着空格的半角括注；没有 kb 时打出原因再退 77。
- `history-ordinal-keys.py`：点名词在去掉编号之前找；认顶格列表项形态的条目；围栏里的不取键。
- `link-targets.py`：认带标题、尖括号的链接与引用式链接；先解 `%20`；中文节号认到九十九；不是链接的「X.md 第 N 节」也判，找不到文件的逐条列出；文件名与节号之间夹着冒号或引号的不当指向；0 份文档退 77。
- `doc-lint-fix-names.py`：先把每份文件都读一遍再动手；不是 UTF-8 的文件不写，保住原来的换行；隔着空格、强调标记或半角括号的简称算已经带了。
- `code-name-lint.py`：后缀认大写；句末的 `.` 不算连着；围栏记住开头的符号与长度；HTML 注释跨行跟踪。diff 解析与 `gate-overlap.py` 一起修：前缀写死成 `a/`、`b/`，只在文件头里认 `+++`，解开路径的引号，`git` 出错时报判不了。
- `gate-overlap.py` 的写入目标：带值的选项按命令分开列，认 `-t 目录` 与 `dd of=`（改 `.claude/root-entries` 不再能绕过确认）。
- `duplicate-definitions.py`：singledispatch 的 `@f.register(int)` 不算同名定义；花括号另起一行、函数体是子 shell 的定义也认。
- `code-length.py`：CRLF 与只有 `\r` 的换行照行数算，钩子对 CRLF 文件也拦。
- `comment-only-change.py`：块文档注释里带 ` * ` 前缀的、`~~~` 围栏里的 doctest 照代码算；SAFETY 注释不分大小写、在注释的每一行上找；`///` 改成 `//!` 算改了代码；CRLF 文件照常比；基准认不出退 3。新加 `--test-markers`。
- `show-me-test.sh`：测试标记改由 `comment-only-change.py --test-markers` 判，注释与字面量里的不算，`#[tokio::test(…)]`、`#[rstest]`、`#[cfg(all(test, …))]` 认得出。
- `relay-timing-lint.py`：先整份读完再转打的（`.read()`、`.splitlines()`、`subprocess.run` 的结果、`wait_with_output`）不判；别名、`import time as 别名`、`time_ns`、不叫 `child` 的子进程句柄认得出。
- `naming-lint.sh`：分行写的元组成员里的类型路径不当枚举成员；`a_1` 这类名字判红。
- `root-entries.py`：只匹配目录的忽略模式、目录此刻不在时，登记项不判红；钩子记快照时清掉超过一天的旧快照。
- `soft-links.py`：文件名不是 UTF-8 的软链接照样列出；不在 git 仓里时不报通过。
- `proc.py`：给的是线程号时换成它所在的进程再判祖先。
- `script-modes.sh`：射程给相对路径按当前目录解；仓根下的 `fixtures/` 不看。
- `hooks-registered.sh` 与 `hook-registrations.py`：仓根进不去就报错；命令里只提到钩子的文件名、跑的是别处的同名文件，都不算注册；钩子目录里带 `-` 或写了 `# hook-events:` 的 `.py` 也当钩子判。

钩子：
- 判定脚本不在时，钩子退 1 放行并写明原因，不再拦下每一次调用（`claude-hook-lib.sh` 的 `require_hook_judge_script`）。
- 只转交给 python 的 8 个钩子不再要 gawk：`exec_hook_judge` 挪进 `claude-hook-lib.sh`，钩子外壳只 source `preflight.sh` 与它。
- `courtesy-phrase.py`：状态目录写不进时放行，不在这一轮余下的调用上次次拦；子 agent 里调用之前的语言检查照跑；「理论上限」「类型推断」「验证码」「路径不存在时」这类技术说法不再当推测或断言；列表、引用、粗体记号后面的应答也认；出处路径要是 ASCII 且带字母；时长估计多认几种说法。
- `package-family.py`：假名、西里尔字母这些也算外文；驼峰写的标识符先去掉再数。
- `borrowed-convention.py`：「它报错」「它说明」「对方确认之前」「用户要有」这类平常说法不当转述；借用句自己以 `>` 起头不算带了引用；冒号后面紧跟围栏算带了原文；一句折成两行时接起来判。
- `message-target.py`：只有编号形状的后缀才算默认会话名；带 `[ref]` 而本机对不上的放行。
- `unanswered-message.py`：被钩子拒掉的 SendMessage 不算回过；同一会话先后发来一字不差的两条算两条。
- `handback-scratch.py`：说明词要和路径在同一小句里，英文说明词按整词认；引号里带空格的路径认得出。
- 终止的会话：子 agent 的消息、跨会话通知、本地命令的输出不再把它当成用户回来了；压缩摘要不算醒；halt 技能那次调用没执行成不算终止；子 agent 里调 halt 不动主会话的登记。
- `session-number-title.py`：别的会话的消息与通知不拿来起会话标题。
- `session-checks.py`：认 `fork`。
- `root-entry-guard.sh`：文件头补 `PreToolUse:MultiEdit`。

装了本包的项目要知道的：
- 弄坏开关的环境变量在 `--check`、`--hook` 与 `proc.py` 正常子命令下设着就退 2；`code-length.py --hook` 因此会拦下每一次写，这个变量只在自证里设。
- 项目里除 `.claude/rules/`、`CLAUDE.md`、agent 定义与 skill 正文之外还要规则纪律扫的文件，登记进 `.claude/rules-lint-files`。
- 修了漏判之后，项目的门禁目录与文档可能新红：以前漏掉的不带参数的 `wait`、同一行有豁免词的自称、半角括注里写错的简称、超出节数的「第 N 节」。

## 0.0.80 — 2026-12-16

**一次审核技能与脚本之后的修正：改掉一批漏判与误判；gate、decide、halt 三个技能去掉重复、补上缺的阶段；终止了的会话不再被收工钩子拦；登记表、Rust 词法、读 I18N、版本比较、找本地阶段各收成一份共用的库。没有新加规则。**

规则：
- `communication-discipline.md`「转述别处的做法，带出处或原文」：写明「」与反引号里举的说法不判。

技能：
- `skills/gate/SKILL.md`：阶段表补上「代码文件长度」；「脚本执行位」「本地阶段判别力」「工具层的闸」三行按脚本现在判的写全；「门禁自己也要能失败」一节换成「改了检查之后」，造样本的步骤指到 `rules/sop-first.md`。
- `skills/decide/SKILL.md`：第 2 条改成决策牵连到 `kb/invariants.md` 里的不变量的，不变量和实现它的检查同一次改；去掉三处重复。
- `skills/halt/SKILL.md`：删掉与第 4 步重复的一条。
- `install.sh`：技能桩与 agent 桩的末行改成一句「不把正文抄到这里」。已经铺好的桩不用重铺。

漏判与误判：
- `doc-lint.sh`：围栏前有制表符时也认得出；前一份文件的围栏没闭合不再带偏后一份；不变量编号那一段跳过历史节，只认行首的表格行；排除表里 `./` 开头的路径生效；项目根可以传相对路径；登记简称里带别的编号时，内层括注前有空格也去得掉。
- `doc-lint-fix-names.py`：引用的边界与 doc-lint 对齐；前面是 `/`、后面紧跟 `-` 或 `.` 的不补，逐处列成要手改，退 1。
- `borrowed-convention.py`：引号与反引号里的句末标点不切句，里面举的说法不判。
- `courtesy-phrase.py`：只判这一轮的回复，这一轮没写字的不去判上一轮的；终止了的会话收工时不判。`unanswered-message.py` 同样不判终止了的会话。
- `message-target.py`：工作目录名带 `-` 的，停了的会话的默认名也认得出。
- `show-me-test.sh`：字符串里写的测试标记不算测试。
- `shell-lint.sh`：`# shell-lint:bytes-ok` 后面没写理由的判红。
- `script-modes.sh`：`githooks/` 下的钩子也要求 `100755`；射程可以直接传文件，`gate.sh` 在本包自己的仓里把 `install.sh` 也交给它。
- `code-length.py`、`source-files.py`：仓根那一层的脚本也管；C 字符串的原始字符串（`cr#"…"#`）照字符串认。
- `env.sh`：缺 python3 或 GNU awk 时先报出来，不再在载入 `lib.sh` 时就断掉。
- `i18n-sync.sh`：对照时不看 `__pycache__`，本机留下的字节码缓存不再让 `gate.sh --staged` 假红。

合并重复的脚本：
- `registry-table.py`（新）：「一行一条、`#` 后写理由」的登记表与 `.claude/kb-directories` 的读法；`root-entries.py`、`soft-links.py`、`evidence-exclude.py`、`code-name-lint.py`、`doc-lint-fix-names.py`、`number-name-sync.sh` 改用它。
- `rust-lexer.py`（新）：Rust 与 WGSL 的注释、字符串、字符字面量怎么认；`code-length.py`、`comment-only-change.py`、`relay-timing-lint.py` 改用它。
- `lib.sh`：新加 `exec_hook_judge`（七个只转交 JSON 的钩子外壳共用）、`package_i18n_value`（shell 一侧读 I18N 只在这一处）、`newer_than`（版本比较）、`local_stage_files`（找本地阶段）。
- `preflight.py`：新加 `nested_gate_stages_in`，`gate-overlap.py` 与 `preflight-lint.py` 改用它。
- `session-transcript.py`：新加 `halted`、`is_direct_user_input`、`prompt_text`、`already_shown`，几个收工钩子与 `halt-registration.py` 共用。
- `comment-only-change.py`、`doc-lint-fix-names.py`：自证里核弄坏开关改走 `break-switch-selftest.py`；开关的值不认就退 2。
- `selftest-gate-decisions.sh`（新）：`gate.sh` 判决逻辑的用例从 `selftest.sh` 拆出来；`selftest.sh` 里拷最小包的几处收成函数，删掉与各脚本自证重复的单开关用例。
- 以上各项补了样本：`fixtures/doc-lint/` 下的 `fencetab`、`fenceacross`、`invhistok`、`excldot`、`innernamespace`，`fixtures/shell-lint/bytecutnoreason`，其余在各脚本的自证里。

## 0.0.79 — 2026-12-14

**新加两节沟通规则「回复与消息用本包的语言」与「转述别人的结论，带出处」，「推测先去核实」扩到断言现状与时长估计；手敲命令拿管道末段 `tail`、`head`、`sed` 的退出码下判断的，执行前拒绝；doc-lint 在 kb 与规范文本之外的 `.md` 不判「」里照抄的原话；钩子可以经项目的合并入口分派。**

规则：
- `communication-discipline.md`「推测先去核实，再回答」：断言现状的句子同一行写出处，估计还要多久的句子同一行写按什么算的，写不出的写「未验证：」；由 `courtesy-phrase-check.sh` 用 `ASSERTION_PHRASES`、`ASSERTION_EVIDENCE`、`DURATION_ESTIMATE`、`DURATION_BASIS` 判。
- `communication-discipline.md`：新加一节「回复与消息用本包的语言」：回复、工具调用之间的插话、派给子 agent 的提示、发给别的会话的消息用本包的语言写；`courtesy-phrase-check.sh` 在收工时与每次工具调用之前判，`borrowed-convention-guard.sh` 在派子 agent 与 SendMessage 之前判，判据是 `package-family.py` 的 `other_language_lines`。
- `communication-discipline.md`：新加一节「转述别人的结论，带出处」：转述子 agent、别的会话的结论同一句写出处，转述用户的话用「」逐字引；`borrowed-convention-guard.sh` 用 `RELAY_PHRASES`、`USER_RELAY_PHRASES` 判。
- `command-safety.md`「管道里的退出码不是你想要的那个」：手敲的命令由 `pattern-process-guard.sh` 在执行前拒绝，判据是 `pattern-process.py` 的 `PIPE_INTO_RELAY_FILTER`；写了 `pipefail` 或 `PIPESTATUS` 的不判。
- `writing-discipline.md`、`design-doc-discipline.md`：kb 与规范文本之外的 `.md`，「」里照抄的原话 doc-lint 不判。
- `preflight-discipline.md`：登记目录下拆成 `<名>/main.rs` 的 Rust 装置，`main.rs` 算那一层的脚本，同目录下别的模块文件不算。

脚本与门禁：
- `pattern-process.py`（新）：`pattern-process-guard.sh` 的判法挪进来，钩子只转钩子 JSON、带自证，项目把几个钩子并成一个入口时可以直接 import；新加管道末段退出码的判，弄坏开关 `no-pipe-exit`，新样本 12 份（`fixtures/pattern-process-guard/pipe*`）；钩子判的那一支只 source `preflight.sh`。
- `courtesy-phrase.py`、`claude-hooks/courtesy-phrase-check.sh`：加断言现状、时长估计与语言三样；钩子新挂 PreToolUse（matcher `*`），文件头 `# hook-events: Stop SubagentStop PreToolUse`。**装了本包的项目要在 `.claude/settings.json` 补这条 PreToolUse 注册**，写法在钩子文件头。
- `borrowed-convention.py`：加转述结论与语言两样判。
- `package-family.py`：新加 `other_language_lines`、`language_name`。
- `session-transcript.py`：新加 `lines_from_end`（从文件尾往前读）、`current_turn_assistant_texts`（最近一条用户提示之后的回复与插话）。
- `hooks-registered.sh`：认合并入口分派的子判据（子判据写 `# hook-dispatched-by:`，入口写 `# hook-dispatches:`），入口注册着、点名了它、挂全它声明的事件才算注册着；项目入口点名副本里的钩子时，入口的注册并进它的注册；新加弄坏开关 `dispatch-unchecked`、`package-dispatch-ignored`、`own-registrations-ignored`。
- `stage-selftest.sh`：`--item <阶段名>:<样本名>` 只喂点名的样本，`--list-items` 列出可点名的样本；新加弄坏开关 `item-sample-feeds-whole-stage`、`item-sample-name-unchecked`。
- `lib.sh`：新加 `worktree_unchanged_since`，不经 `gate.sh` 单独起的长阶段也能比开跑与收尾的工作区指纹；`gate.sh` 的阶段「工作区跑的过程中没变」改用它，判红时逐个列出变了的文件。
- `doc-lint.sh`：kb 与规范文本之外的 `.md`，「」里的原话不比历史陈述与文风两张词表；弄坏开关 `quote-blind`，样本 `quotedok`、`quotedred`。
- `preflight-lint.py`：登记目录下的 `<名>/main.rs` 照脚本判；弄坏开关 `split-rust-entries`，样本 `split-rust-main`、`split-rust-main-green`。
- `preflight.py`：条件都满足时不算显示用的路径，每次少问两次 git。
- `root-entries.py`：新加 `judge_hook_input` 给合并入口在同一进程里调；Bash 命令里没出现登记表文件名时不载入 `gate-overlap.py`。`root-entry-guard.sh` 判的那一支只 source `preflight.sh`。
- `break-switch-selftest.py`：各开关的自证一起起、按开关表的顺序逐个收，收回的个数对不上整道红。
- `proc.py`：自证里 wait 超时那一项的外层硬超时从 10 秒降到 3 秒。
- `selftest.sh`、`selftest-repository-gates.sh`：补上以上各项的用例与弄坏开关的必红用例；样本 settings 补上 courtesy-phrase-check 的 PreToolUse 注册。

## 0.0.78 — 2026-11-30

**终止的会话从别的会话的会话列表里撤下，用户直接输入时回到列表，由新钩子 `halt-registration.sh` 做；终止后收到别的会话的消息只回一句「已经终止，残留任务你接受」；doc-lint、hooks-registered 与 selftest 提速。**

技能：
- `skills/halt/SKILL.md`：第 2 步改成别的会话发来的消息只调一次 SendMessage 回「已经终止，残留任务你接受」，回复也只写这一句；子 agent、任务服务的消息与后台任务的完成通知回复只写这一句、不调工具；新加一节「会话列表」，指到 `halt-registration.sh`。

脚本与门禁：
- `halt-registration.py`（新）与 `claude-hooks/halt-registration.sh`（新）：挂 UserPromptSubmit 与 PreToolUse 的 Skill。调 halt 技能或敲 `/halt` 时，把这个会话在 `$CLAUDE_CONFIG_DIR/sessions` 里的登记挪进 `halted-sessions/` 留底；用户直接输入时挪回，别的会话的消息与任务通知不算；进程已退出、procStart 对不上、登记已被写回的只删留底。从不退 2。
- `doc-lint.sh`：逐文件的判按字节数切块派活，并行数取 `nproc` 与 cgroup 的 CPU 配额里小的那个；一份文件只读一遍算出历史节、围栏、正文与日期行；日期检查的今天与下界只算一次；新加弄坏开关 `worker-exit`。
- `lib.sh`：新加 `date_range_reason`，判日期范围不起进程。
- `hooks-registered.sh`：`HOOKS_REGISTERED_SELFTEST_CACHE` 设了时钩子的自证按内容哈希缓存，`--prime-selftest-cache` 预热，只给 `selftest.sh` 用。
- `selftest.sh`：并行样本只等自己起的 pid；gate 判决逻辑一节的用例先派后判，共用目录的按 `scripted_shared_directories` 串行；新加 halt-registration 的两条用例。`selftest-repository-gates.sh` 的样本 settings 补上 halt-registration 的注册。
- `preflight-lint.py`：`break-switch-selftest.py` 的载入方名单补上 `halt-registration.py`。

## 0.0.77 — 2026-11-26

**`doc-lint.sh` 在大 kb 上的全仓耗时从 616 秒降到 42 秒；行内反引号里的编号与简称里带别的编号两处误判修掉；压缩前后的会话检测补上压缩之前那一半。**

规则：
- `kb-discipline.md` 第 5 条：新加两条：行内反引号里的编号只有它是那一段最后一个词时才算引用，简称写在闭合反引号后面，夹在中间的（路径、照抄的原文）不判；登记简称里带着别的编号时，引用处里面的编号带不带简称都行。
- `communication-discipline.md`「会话启动与压缩之后的检测」：钩子挂 PreCompact 与 SessionStart；压缩之前往摘要说明里写一句摘要用本包语言写；压缩之后的对齐提示开头单独一段要求从这一条回复起一律用本包的语言。

脚本与门禁：
- `doc-lint.sh`：「引用了不存在的不变量编号」一段从逐行起 grep 改成两遍 awk，单线程耗时降到原来的四分之一；逐文件的判按文件切成连续几块并行（默认取 `nproc`，上限 32，`DOC_LINT_JOBS=1` 退回单线程），输出与单线程逐字相同；编号引用的比对把简称里内层的「编号（简称）」括注去掉再比，反引号里夹在中间的编号不判。
- `doc-lint-fix-names.py`：夹在反引号中间的编号不再列成补不了，与 `doc-lint.sh` 一致。
- `fixtures/doc-lint/`：新加样本 `nestedname`（简称里带编号、反引号夹中间，放行）与 `backtickend`（反引号收尾的裸编号，判红）。
- `claude-hooks/session-checks.sh`、`session-checks.py`：新加 PreCompact 一路与压缩前后的提示；`selftest-repository-gates.sh` 的样本 settings 补上 PreCompact 注册。

## 0.0.76 — 2026-11-22

**新加规则「一个代码文件不超过 2000 行」，由钩子 `code-length-guard.sh` 在写之前拦、门禁阶段「代码文件长度」在提交前兜底；`naming-lint` 修字节串前缀的误判。**

规则：
- `code-discipline.md`：新加小节「一个代码文件不超过 2000 行」：`.rs`、`.py`、`.sh`、`.wgsl` 不算注释不超过 2000 行；空行算，只有注释的行不算，字符串与 heredoc 里的 `//`、`#` 照代码算；超了按职责拆，没有豁免，已经超了的只许改短。

脚本与门禁：
- `code-length.py`（新）：门禁阶段「代码文件长度」扫全仓（扫哪些目录以 `source-files.py` 为准），超了的逐个报出来判红；`--hook` 给钩子用。
- `claude-hooks/code-length-guard.sh`（新）：挂 `PreToolUse` 的 Write、Edit、MultiEdit，写完之后超过 2000 行、而且比写之前长的拒绝；已经超了的文件改短放行。
- `source-files.py`：新加 `is_walked_relative_path`，一次只看一个文件的钩子拿它判这个文件在不在整仓扫的范围里。
- `selftest.sh`：仓级门禁与钩子的用例拆进 `selftest-repository-gates.sh`，由 `selftest.sh` 原位 source，跑的次序不变。
- `naming-lint.sh`：字节串 `b"x"` 的前缀 `b` 此前被当成名字，现在与字节字符 `b'x'` 一样去掉。

## 0.0.75 — 2026-11-18

**新加规则「推测先去核实，再回答」，由收工钩子 `courtesy-phrase-check.sh` 判；新加钩子 `session-checks.sh`（会话启动、恢复、清空与压缩之后的检测）；会话编号撞了别的在跑会话时，起得晚的一方换号。**

规则：
- `communication-discipline.md`：新加小节「推测先去核实，再回答」：回复里有推测的说法（「可能是」「应该是」「大概」「我记得」这类）或自己标明没核实的说法（「推测」「推论」「这是推的」「没核实」这类），先去核实再改写成带依据的结论；验不了的在那一行写「未验证：<为什么验不了>」，理由至少 4 个字。
- `communication-discipline.md`：新加小节「会话启动与压缩之后的检测」：压缩之后补一段对齐提示，项目要检的项登记在 `.claude/session-checks/`，没查成照常放行并留一行记录。
- `communication-discipline.md`「会话标题开头写编号」：补一句「编号已被别的正在跑的会话占着时，起得晚的一方换号，起得早的一方不动」。

脚本与门禁：
- `courtesy-phrase.py`、`claude-hooks/courtesy-phrase-check.sh`：新加词表 `SPECULATION_PHRASES`，最后一条回复里命中、同一行又没写「未验证：」的拦下收工；与客套话判同一条回复，并在同一个钩子里，注册不用改。新加弄坏开关 `speculation-ignored`、`unverified-mark-ignored`。词表拿使用者项目最近 40 份会话记录里的收工回复对照过，去掉「八成」「原估计是」「按理解」「说不准确」与说风险的「可能在」几种误判。
- `claude-hooks/session-checks.sh` 与 `session-checks.py`（新）：挂 `SessionStart`，只报不改；`hooks-registered.sh` 在项目有 `.claude/session-checks/` 时调它的 `--check-items` 判检查项的文件头、执行位与 `--selftest`。
- `session-number-title.py`：默认名、标题、状态目录里的号此前不与别的会话占着的号比，两个在跑的会话会用同一个号；现在别的会话也用着同一个号、而且它起得更早（比登记的 `startedAt`，一样早或有一边没记时比会话 ID）时，这个会话改用会话 ID 算的号。新加弄坏开关 `taken-number-kept`。

## 0.0.74 — 2026-11-16

**压缩规则与规范文本：八篇规则、门禁技能、决策技能、`CLAUDE.md`、README 去重精炼；新加钩子 `message-target-guard.sh`（找别的会话只找正在跑的）；kb 的编号与简称按语言各判；几道门禁提速。**

规则：
- 压缩 `command-safety.md`、`communication-discipline.md`、`kb-discipline.md`、`sop-first.md`、`show-me-test.md`、`rules-discipline.md`、`writing-discipline.md`、`design-doc-discipline.md`：删去与脚本文件头重复的「怎么判、认不出什么、怎么注册」，正文只留判据、步骤、阈值、豁免标记与一行「由谁判」；`rules-discipline.md` 第 7 条的位置指代判据改为指向 `kb-discipline.md` 第 1 条。八篇合计约 54 KB 降到 35 KB。
- `communication-discipline.md`：新加小节「找别的会话，只找正在跑的」；删去小节「射程与例外」，那一句并进篇首；「会话标题开头写编号」补上用提示起标题的做法。
- `kb-discipline.md`：位置指代的词表补全，第 5 条补「kb 里带译文时编号与简称按语言各判」，第 8 条取号的范围写成同一个 `##` 节、`### 日期`、点名词。
- `rules-discipline.md`：门禁管哪一半补上 `rules-lint.sh` 实际扫的项目 `CLAUDE.md`、agent 定义与 skill 正文。
- `skills/gate/SKILL.md`：阶段表加「规则」一列，细节改成指向规则；只在 SOP 仓跑的四个阶段拆成单独一张表。README 去重，加三语仓互链。

脚本与门禁：
- `claude-hooks/message-target-guard.sh` 与 `message-target.py`（新）：SendMessage 之前判，对象长得像会话名而本机没有正在跑的会话对得上就拒绝；挂 `PreToolUse`。
- `doc-lint.sh`、`number-name-sync.sh`、`doc-lint-fix-names.py`、`package-family.py`：kb 文件按语言后缀（`.zh.md`、`.en.md`、`.ja.md`）分组，编号的登记位与引用在每种语言里各判各的；新加三组样本。
- `session-number-title.py`：标题还没有正文时用提示的开头起一段。
- `gate-lint.sh`、`history-ordinal.sh`、`script-modes.sh`、`relay-timing-lint.py`：先按字面筛掉不可能命中的文件与行再跑正则与逐行扫描。`hooks-registered.sh`：各钩子的自证并行起、按起的次序收退出码，收不全判红。
- `shell-lint.sh` 文件头改成「查十条」。

## 0.0.73 — 2026-11-13

**新加两个钩子：会话启动、恢复时标题开头写会话编号（`session-number-title.sh`），收工前核一遍别的会话发来的消息回了没有（`unanswered-message-check.sh`）；stage-selftest 并行喂用例；naming-lint 修两处误判。**

规则：
- `communication-discipline.md`：新加小节「收工前核一遍别的会话发来的消息」：每一条要么回给它，要么在回复里写一行「不回 <会话名>：<理由>」；没带会话名、来源是 unknown 的通知不算。
- `communication-discipline.md`：新加小节「会话标题开头写编号」：标题写成 `(编号) 标题`，编号取默认名 `<目录名>-<编号>` 里的那一段，取不到时用会话 ID 算一个、避开别的会话占着的号。

脚本与门禁：
- `claude-hooks/unanswered-message-check.sh` 与 `unanswered-message.py`（新）：收工时列出没回、也没写「不回」那一行的消息，同一份清单只拦一次；挂 `Stop`。
- `claude-hooks/session-number-title.sh` 与 `session-number-title.py`（新）：`SessionStart`（启动、恢复、分叉）时写编号，`UserPromptSubmit` 时补回被去掉的编号、换上自动起的标题；用户起的标题只加编号。从不退 2。
- `session-transcript.py`：抽出读钩子输入、记「上一次拦下的是什么」的指纹这几段，`courtesy-phrase.py` 与 `unanswered-message.py` 共用。
- `stage-selftest.sh`：用例默认并行喂（`--jobs`，或环境变量 `STAGE_SELFTEST_JOBS`，不给按 nproc），结果按登记次序回读，派收对不上整道判红；不能同时跑的阶段写 `# stage-selftest: serial <理由>`；新加弄坏开关 `lose-one-result`。
- `naming-lint.sh`：字节字符 `b'x'` 的前缀 b 不判；打头的 a 后面还有别的段时当英语冠词，不判。
- `selftest.sh`：接上上面几项的样本与弄坏开关。

## 0.0.72 — 2026-11-11

**本包只收有检查判的规则：六篇没有检查的规则与各篇里靠 review 的小节挪出本包，放回项目本地；沟通纪律的「不写客套」改由收工钩子 `courtesy-phrase-check.sh` 判；shell-lint 的 S5 判拼接行里没带守卫的那一段；代号检查新加 `⇒` 与带日期的现状句；rules-lint 新加「正文不写某一个使用者的东西」。**

规则：
- 删掉 `evidence-discipline.md`、`engineering-philosophy.md`、`machine-first.md`、`test-discipline.md`、`verify-before-claiming.md`、`session-wrapup.md`。其中有检查判的小节搬进留下的规则：「分段计时在被测进程里计」「每一个弄坏开关都必须会红」进 `show-me-test.md`，「拿来下结论的命令不丢输出」「子 agent 交回之前，删掉自己建的编译目录与仓副本」进 `command-safety.md`，「转述别处的做法，带出处或原文」进 `communication-discipline.md`。
- `sop-first.md`「边界」：变不成检查的规则不进本包，放项目本地的 `.claude/rules/`；本包的规则每一节写明由哪个脚本或钩子判。
- `communication-discipline.md`：只留「不写客套」（收工钩子判）与「转述别处的做法」（派活前的钩子判）。
- `pushback-discipline.md`：改题「警告记录」，只留警告文件的格式。
- `command-safety.md`：`rm -rf` 的路径由几段变量拼成时，拼的那一行每一段都带 `${名:?}` 守卫。
- `rules-discipline.md` 第 8 条、`kb-discipline.md` 第 8 条、`writing-discipline.md`：写明各由哪个脚本判哪一半。
- `code-discipline.md`、`design-doc-discipline.md`、`show-me-test.md`、`writing-discipline.md`：靠 review 的小节挪出本包。
- 三语 `CLAUDE.md` 与项目模板：`@` 常驻九篇，`code-discipline.md` 与 `preflight-discipline.md` 改成写代码或脚本之前读一次；规则与脚本的改动不等发版就同步到使用者项目的副本。

脚本与门禁：
- `claude-hooks/courtesy-phrase-check.sh` 与 `courtesy-phrase.py`（新）：收工时判这一轮最后一条回复里有没有词表里的客套话，有就拦下重写，同一条回复只拦一次；挂 `Stop` 与 `SubagentStop`。
- `shell-lint.sh`：S5 对拼出来的变量改判拼的那一行，有一段展开没带 `${名:?}` 就红。
- `code-name-lint.py`：新加 `⇒` 当连词（表格行与反引号里不判）、kb 里日期后接「现状」「目前状态」「当前状态」加冒号的句子；新加弄坏开关 `arrow-ignored`、`dated-status-ignored`。
- `rules-lint.sh`：新加判法「使用者的东西」：使用它的项目的名字、门禁目录里带序号的具体文件名；只判本包自己的规则。
- `selftest.sh`：接上上面几项的样本与弄坏开关。
- 各脚本与钩子的出路、文件头里指向已挪走规则的地方改指到留下的规则。

## 0.0.71 — 2026-11-11

**新加规则「沟通纪律」（对话简洁、不写客套、不为照顾情绪软化判断）与 skill `halt`；shell-lint 新加 S9（`$*`、`$@` 去前缀的模式里带空格）、S10（往人看的输出里按字节截）并判拼接变量上的 `rm -rf`；gate-lint 新加「跳过数带逐条」；新加可选钩子 `discarded-output-count-check.sh`；测试纪律与现查规则各补几条。**

规则：
- `communication-discipline.md`（新）：agent 对用户、agent 之间的对话先说结论、不写客套、不软化判断、不复述；问用户拍板之前，问句里说范围的词先现查。三语 `CLAUDE.md` 与项目模板接上。
- `command-safety.md`：新加小节「`$*` 与 `$@` 的去前缀、去后缀逐个参数各做一次」「往人看的输出里按字符截，不按字节截」；`rm -rf` 的路径由几段变量拼成时写字面的绝对路径；检出工具的提醒里每一种处置都给能照跑的命令。
- `show-me-test.md`：没记、跳过、作废的条目逐条进日志；写明 `gate-lint.sh` 判其中一半。
- `test-discipline.md`：比较前后两个值时任一侧为空判失败；新加小节「自证的每一格单跑与整份跑判定相同，失败句不冒充别的格」「判资源够不够，先扣回本进程已经占着的」；探针的每个计数同时报分母。
- `verify-before-claiming.md`：新加小节「拿来下结论的命令不丢输出」；被取消、被打断的那一次运行，日志里的 ✓ 不算结局。

脚本与门禁：
- `shell-lint.sh`：新加 S9、S10；S5 另判由几段变量拼成的变量；S4 不再把 here-doc 里当数据写的 git 撤销命令判红（喂给 shell 的照判）。
- `gate-lint.sh`：新加「跳过数带逐条」与豁免标记 `# gate-lint:skip-listed <理由>`；新加弄坏开关 `item-blind`。
- `claude-hooks/discarded-output-count-check.sh`（新，可选注册）：Bash 命令丢了输出又判计数或空，记进检出记录并提醒，不拒绝。
- `lib.sh`：新加 `clip_text`；`doc-lint.sh`、`shell-lint.sh` 的失败行改用它截。
- `doc-lint.sh`：自称那一条的出路里，示例编号换成不指名的 `D1（数据可移动性）`。
- `selftest.sh`：接上上面几项的样本与弄坏开关。
- `skills/halt/SKILL.md`（新）：用户要求终止时停下一切，等用户直接输入再醒。

## 0.0.70 — 2026-11-07

**新加一道门禁：仓里不放软链接（阶段「软链接」，豁免登记在 `.claude/soft-link-exempt`）；新加规则：遇到问题先找有没有别的 agent 在管、检查还没出结局不写成过了、门禁给的出路本身要过得了别的闸；doc-lint 混合语言项目按文件后缀选判据；代号检查认本页声明过的标号。**

规则：
- `command-safety.md`：新加小节「仓里不放软链接」与「遇到问题，先找有没有别的 agent 在管这一块」；开头清单补上软链接由 `gate.sh` 的「软链接」判。
- `verify-before-claiming.md`：新加小节「检查还没出结局，不写成过了」。
- `sop-first.md`：「每一条拒绝都必须给出下一步」新加一段「出路本身要过得了别的闸」。
- `session-wrapup.md` 第 4 条：门禁红在不是这一轮改的文件上，照 `command-safety.md` 那一小节找管它的 agent。
- `writing-discipline.md`：写明一份 `.md` 自己用 `<!-- doc-lint:not-numbers … -->` 声明过的标号，只在这一份里不判。

脚本与门禁：
- `soft-links.py`（新）：门禁阶段「软链接」。扫项目根往下的软链接（跟踪的、没跟踪的、被忽略的）与暂存区里模式 `120000` 的条目，没登记的逐个列出；`gate.sh --staged` 时连源仓工作区一起扫；豁免表写坏、重复、登记的路径不是软链接都判红。
- `doc-lint.sh`：文件名带 `.en.md`、`.ja.md`、`.zh.md` 的按那种语言选历史节标题与词表，其余仍按规范包语言；日文位置指代的「上記」不再误判「以上記」；翻译腔词表里「进行」「予以」「加以」后面要有动词字才判，古风腔「是故」不再误判「是故障」。
- `code-name-lint.py`：一份 `.md` 自己声明过的标号在这一份里放行，别的文件照判；新加弄坏开关 `file-declarations-ignored`。
- `gate.sh`、`skills/gate/SKILL.md`：接上「软链接」阶段。
- `selftest.sh`：接上软链接的 9 个用例、混合语言历史节的样本、本页声明标号的用例。
- 三处 gate-lint 与 shell-lint 的样本只改了注释措辞，判定不变。

## 0.0.69 — 2026-11-03

**新加三道检查：同一作用域里同名定义两次、新加的文字里拿代号指东西、派发提示里借用别处做法却不带出处；项目根下不新建文件与目录（钩子加门禁）；singlefs 专用的几处内容挪出共享规则：工作区锁、cargo 前缀登记、systemd 服务的停法、产物行指针、并发交错穷举的前提。**

规则：
- `command-safety.md`：新加小节「项目根下不新建文件与目录」：确实要建的，先向用户申请，同意了在项目根 `.claude/root-entries` 登记一行 `<名字>  # 理由` 再建。
- `code-discipline.md`：「名字」表新加一行「同一作用域里一个名字只定义一次」；「门禁管哪一半」新加对应的一行。
- `writing-discipline.md`「不写缩写，不用代号指东西」：写明门禁阶段「代号」判什么、不判什么，项目自己的编号体系登记在 `.claude/code-names`。
- `verify-before-claiming.md`：新加小节「转述别处的做法，带出处或原文」；「门禁管哪一半」写明由钩子 `borrowed-convention-guard.sh` 判。
- 删掉：`session-wrapup.md` 第 4 条里「先认工作区锁」那一条；`command-safety.md` 里 cargo 前缀登记那一段、`systemctl` 与 `cgroup.procs` 怎么回读的那几行（留「改状态的命令回读实际状态」那一句）、「重活另外按内存和设备定上限」半句、举例里的「判定库」；`evidence-discipline.md`「引产物就整行抄」里产物归档后写成一行指针与 `.claude/product-line-prefixes` 那一段；`machine-first.md` 的前提二「并发交错已经可以被穷举判定」与它在收回表里的那一行。这几样只有 singlefs 用，挪进了 singlefs 的本地规则。

脚本与门禁：
- `duplicate-definitions.py`（新）：门禁阶段「同名定义」。`.py` 用 ast 判模块、类体、函数体里同名的 def / async def / class（setter、getter、deleter、register、overload 放行），`.sh` 判同一文件里顶格写的同名函数；豁免写 `# duplicate-definitions:allow <理由>`；弄坏开关 4 个。
- `code-name-lint.py`（新）：门禁阶段「代号」。只判相对 diff 基准新加的 `.md` 行，判数字接一个小写字母、两个大写字母接两位数字两种形态；反引号、围栏、HTML 注释、链接、网址、指编号步骤的不判；项目登记 `.claude/code-names`；弄坏开关 7 个。
- `borrowed-convention.py` 与钩子 `claude-hooks/borrowed-convention-guard.sh`（新）：挂在 PreToolUse 的 Agent、Task、SendMessage 上，借用句同一句里没有 `路径:行号`、原文引用或「路径加函数名」就拒绝派发；弄坏开关 4 个。
- `root-entries.py` 与钩子 `claude-hooks/root-entry-guard.sh`（新）：门禁阶段「项目根的新条目」判相对基准新加的根下条目都登记了；钩子在 Write、Edit、NotebookEdit 写到没登记的根下新条目前拒绝，改登记表要用户确认，Bash 跑完多出没登记的条目报给 agent。
- `source-files.py`（新）：扫全仓源码的走法与不给仓库根时判哪个仓，`relay-timing-lint.py` 与 `duplicate-definitions.py` 共用；`relay-timing-lint.py` 改调它，输出不变。
- `break-switch-selftest.py`（新）：python 门禁与钩子共用的自证收尾，逐个打开弄坏开关、核它红在点名的样本上。
- `check.sh`：删掉 cargo 前缀登记（`.claude/cargo-command-prefix`），直接起 cargo；`gate.sh --staged` 不再查这份登记，`lib.sh` 删掉对应常量。
- `show-me-test.sh`：拒绝时的出路不再按「磁盘格式」「崩溃恢复」举例，改成「涉及项目的不变量」「要起环境才验得到」。
- `stage-selftest.sh`、`i18n-sync.sh`、`selftest.sh`：拷样本改用 `cp -dR --preserve=timestamps,links`，不保留权限（NFS 共享树上保留权限会失败）。
- `skills/gate/SKILL.md`：表里补上「项目根的新条目」「同名定义」「代号」三个阶段，「转发计时」的射程改成全仓。
- `selftest.sh`：接上以上几处的样本，删掉 cargo 前缀的 8 个用例。

## 0.0.68 — 2026-10-31

**新加五条：测试照真实条件造、每一个弄坏开关都必须会红、一处改动改全相关代码与配置、停掉子 agent 之后定它的改动与接手、后台与脚本任务的名字写清；`shell-lint.sh` 新加 S8（拿文件大小判 `/proc`、`/sys`、cgroupfs 的文件空不空）；`check.sh` 的 clippy 按特性组合各跑一趟。**

规则：
- `test-discipline.md`：新加小节「测试照真实的条件造，不虚构达不到的条件」「每一个弄坏开关都必须会红」。
- `code-discipline.md`：新加小节「一处改动，改全相关的代码与配置」（本地配置与程序运行时写进系统的设置同样算在内）。
- `command-safety.md`「起了后台任务和子 agent……」：新加两条，停掉子 agent 之后当场定它的改动与没做完的活交给谁；后台任务与脚本任务的名字照与使用者对话的语言写、写明是什么与在等哪一件，同时在跑的不许同名。
- `command-safety.md`：新加小节「装置起的样本进程，放进它自己的进程组」「`/proc`、`/sys`、cgroupfs 下的文件，读内容判空不空」；`systemctl stop` 之后回读 `is-active` 的输出与 `cgroup.procs` 的内容；`coproc` 后面也算命令位置。
- `session-wrapup.md`：新加一条，清索引之前先看暂存区里有没有别人暂存的，只清自己的路径。

脚本与门禁：
- `shell-lint.sh`：新加 S8，`[ -s ]`、`stat` 的 `%s`、`find` 的 `-size` 与 `-empty` 作用在 `/proc/`、`/sys/` 开头或 `cgroup.<名字>` 的路径上判红；S3 认 `coproc` 后面的 `pgrep -f`。
- `check.sh`：clippy 照项目登记的特性组合（`.claude/clippy-feature-combinations`，没登记跑不带特性与 `--all-features` 两趟）各跑一趟；弄坏开关 `CHECK_BREAK=single-clippy-pass`。`gate.sh --staged` 核临时树里有没有这份登记。
- `gate-lint.sh`：`✗`、`✓` 只认打印出来那一行的开头；弄坏开关 `GATE_LINT_BREAK=anywhere-mark`。
- `doc-lint.sh`：K 那一路认项目登记的开会话读一次的本地规则；弄坏开关 `DOC_LINT_BREAK=read-once-copy-only`。
- `claude-hooks/pattern-process-guard.sh`：判不了（输入不是 JSON、抽命令行出错、判据出错）退 1，运行条件不满足退 78，两种都照常放行、留一行「这条命令没判」。
- `selftest.sh`：接上以上几处的新样本与弄坏开关。

## 0.0.67 — 2026-10-18

**撤回 0.0.63 加的 `test-script-discipline.md`，以及 0.0.64、0.0.66 加的三条规则；`evidence-discipline.md` 新加「产物归档出工作区之后，正文写成一行指针」；读冻结证据清单抽成共用库 `evidence-exclude.py`；`history-ordinal.sh` 在非中文仓报未实现；`stage-selftest.sh` 的阶段名统一不带 `.sh`；`push-all.sh` 推往 master 跟踪的远端；自证样本缺 `expect` 或 `exit=` 判红**

规则：
- 删掉 `rules/test-script-discipline.md`，`CLAUDE.md` 与 `templates/CLAUDE.project.md` 不再引用它。
- `code-discipline.md`：删掉小节「修了 bug，要严查全库里逻辑和代码相似的地方」和「门禁管哪一半」里对应的那一行。
- `sop-first.md`：删掉小节「立验证装置或测试入口之前，同样先找已有的」。
- `test-discipline.md`：删掉「对照按单元钉」「登记时逐格写出对照由哪一跑担」「登记、单元测试、复跑三处的正式跑逐条对得上」三条，和「门禁管哪一半」里对应的两项。
- `evidence-discipline.md`「引产物就整行抄」：新加一条，产物归档出工作区之后，正文里那一行写成一行指针 `产物行见 git show <提交>:<路径> 第 N 行（name=<名>）`，指到的那一行要以项目根 `.claude/product-line-prefixes` 登记的前缀起头；这道检查由项目在登记的门禁目录里接，没接之前记进欠账表。

脚本与门禁：
- `evidence-exclude.py`（新）：项目根 `.claude/doc-lint-exclude` 登记的冻结证据目录只在这一处读；`link-targets.py`、`number-name-sync.sh`、`relay-timing-lint.py` 原来各抄一份、结尾斜杠的处理已经分叉，现在都调它。`preflight-lint.py` 把它登记为库。
- `history-ordinal.sh`：本包的语言不是中文时报未实现、退 77，不再报「没有撞号」；`HISTORY_ORDINAL_LANG` 只给自证钉样本的语言。`gate.sh` 里这一阶段的跳过句随之改写。
- `gate.sh`：设了 `GATE_STAGED_TREE` 却没带 `--staged` 时拒绝；判另一个 `--staged` 还在不在跑时，核那个进程号的命令行里真有 `gate.sh`，进程号被复用的当残留。
- `stage-selftest.sh`：阶段名两种形态都不带 `.sh`（`--item` 写了 `.sh` 照认，一个值里用空白隔开的几个名字各算一道）；扁平与嵌套两种形态撞名判红；`expect` 里没有 `exit=<数>` 判错，不再当成期望退出 0。
- `selftest.sh`、`claude-hooks/pattern-process-guard.sh`：样本缺 `expect`、或 `exit=` 写的不是数，判红；`selftest.sh` 的准入输入加上 `rules/`、`CLAUDE.md`、`GLOSSARY.md`、`.gitignore`。
- `push-all.sh`：推往 master 跟踪的远端（没设跟踪时取 origin）；远端不存在在验的那一步就判红，不等到推的时候。
- `i18n-sync.sh`：共享部分加上 `.claude/abbreviations`、`.claude/settings.json`、`.claude/rules-lint-exclude`。
- `number-name-sync.sh`：比对简称之前照 `doc-lint.sh` 的规整法去掉 `*`、`` ` `` 与多余空白；`NUMBER_NAME_SYNC_VERBOSE=1` 逐处全列。
- `naming-lint.sh`：`.claude/naming-sweep-exclude` 登记了还没回扫的路径时逐个列出。
- `doc-lint.sh`：GLOSSARY 说明列按 `<br>`、`<br/>`、`<br />` 都切得开。
- `rules-lint.sh`：「否则」「不然」后面隔一个逗号再跟后果的句子也认。

## 0.0.66 — 2026-10-15

**修复 `diff_base` 在过闸后基准跌落漏洞，消解 `inputs-unchanged` 视觉假报警；将 `.gitignore` 纳入多语言共享与保护；完善无 `.rs` 时 `naming-lint` 退出码与排除名单校验；`bump.sh` 严谨解析参数；`pattern-process-guard` 内建自测；清理 Python 字节码与死变量**

规则：
- `code-discipline.md`：新加一节「修了 bug，要严查全库里逻辑和代码相似的地方」——修完拆出代码形态与逻辑形态两种模式，全库搜、逐个判、相似处同次改掉并各配红测试，提交信息写搜了什么、命中与改动的条数；「门禁管哪一半」记为靠 review。

脚本与门禁：
- `lib.sh`：修复 `diff_base` 漏洞。此前在默认分支上当 `refs/sop/gate-ok` 恰好等于 `HEAD` 时，因不满足不等于条件而跌落至 `HEAD~1`，导致上一轮抬过的版本掩盖工作区当前未抬版本的修改；现判定只要 `gate-ok` 存在且是 `HEAD` 的祖先即直接返回 `gate-ok`。
- `gate.sh`：捕获 `stage_admitted` 中 `preflight.py check` 的 stderr。当判定结果为 `inputs-unchanged`（输入自上次成功以来未变）时，消除红色 `✗` 视觉假报警并改用黄色 `warn` 警示跳过；其余未满足条件与异常正常打印详细原因与出路。
- `i18n-sync.sh`：将 `.gitignore` 纳入 `SHARED` 共享列表，多语言同步覆盖写入；增加存在性守卫，避免样本工程缺失共享文件时被 `diff -rq` 误判为不一致。
- `naming-lint.sh`：被检工程没有 `.rs` 文件时改用 `warn`，解决原本打印打勾却退出 3 的自相矛盾；增加对 `.claude/naming-sweep-exclude` 的路径有效性与排除理由守卫，防止排除空路径或失效条目。
- `bump.sh`：改用 `while / case` 循环解析 `--root` 选项并拦截非法参数；在 `selftest.sh` 补充覆盖用例。
- `claude-hooks/pattern-process-guard.sh`：内建 `--selftest` 驱动模式，覆盖 19 组红绿样本。
- `package-family.py`、`session-transcript.py`：设置 `sys.dont_write_bytecode = True`，`.gitignore` 拦截字节码缓存文件。
- `relay-timing-lint.py`：清理未引用的死变量 `FROZEN_EVIDENCE_DIRECTORIES`。
- `templates/CLAUDE.project.md`：补齐 `doc-lint.sh` 说明。
- `selftest.sh`：新增 `version-discipline/门禁过闸后新改动不提版本要拦住` 测试用例，锁定 `diff_base` 在 `gate-ok == HEAD` 时的基准守卫；自测用例数提升至 668 例。

## 0.0.65 — 2026-10-13

**名字与注释纪律的射程扩到全部代码与文本（不分语言、不分目录，文档也算）；新加「不拿序号、位置当名字」「注释里不写缩写，不用代号指东西」两条，并照它们把本仓的脚本与三语文档统一改了一遍；调度的一方不响应时，报告的一方可以终止卡住的进程或子 agent；只改 `.rs` 注释的改动不算改了代码；规则里继续删论证与经过**

规则：
- `code-discipline.md`：射程句改成「全部代码与文本，不分语言、不分目录」，文档列明在内；例子用 Rust 写，别的语言照同一条判据换成那门语言的写法；文档照「名字」一节起名字、照「注释里不写缩写，不用代号指东西」那一条写文字。
- `code-discipline.md`「名字」：新加一行「不拿序号、位置当名字」——`layer0`、`stream_0`、`step2`、`phase_1`、`first_item` 这类只说第几个的名字不许用，写成它做什么、管什么；几个实例确实只差位置的，放进一个集合、用带类型的下标区分。
- `code-discipline.md`「注释、断言、常量、重复」：新加「注释里不写缩写，不用代号指东西」——缩写写全（登记过的领域缩写除外），不用 `a`、`b`、`c`、`layer0`、「层 0」「第一项」这类代称，也不把几样东西略写成一列。「门禁管哪一半」把这两条记为靠 review，`.rs` 以外的代码与文档里的名字、缩写、代称记为还没做成检查。
- `writing-discipline.md`：新加小节「不写缩写，不用代号指东西」，指向 `code-discipline.md` 那两处。
- `command-safety.md`：小节「起了后台任务和子 agent，就要定时复检，不强制结束」改名「……调度的一方不响应才终止」。检出卡住与空转的工具照旧只记录、只报告，不杀进程、不停子 agent，只有调度的一方不响应时例外：同一件事连报几次都没处置、也没确认，报告的一方（人、agent 或检出的工具）可以终止它（进程用 `scripts/proc.py stop 进程号`，子 agent 用停止它的工具），终止了要报出来。
- `show-me-test.md`：只改了 `.rs` 里的注释的改动不算改了代码，不要求带测试；判法是去掉注释与空白之后代码与改前逐个相同，会编成 doctest 的代码块、文档注释与 `// SAFETY:` 注释的增删照代码算（`scripts/comment-only-change.py`）。
- 三语文档照新两条统一改：「曾经 X / 现在 Y」这类单字母占位改成「<旧做法> / <新做法>」这类说明它是什么的写法；「第 N 条」后面补上那一条的标题；示例里的 `rc`、`d`、`cmd`、`A`、`B` 改成写全的名字；「单测」写全为「单元测试」；英文的 `i.e.`、`repo`、`spec`、`docs`、`config`、`VM` 写全。
- `CLAUDE.md`、`agents/INDEX.md`、`machine-first.md`、`sop-first.md`、`show-me-test.md`、`evidence-discipline.md`、`verify-before-claiming.md`、`writing-discipline.md`、`skills/decide`、`skills/gate`、`templates/CLAUDE.project.md`：继续删论证与经过，只留判据；`evidence-discipline.md` 小节「一个假设要能被观测否掉，否则它不是假设」改名「假设要写得出能否掉它的观测」。

脚本：
- 全部脚本的名字照新规矩改：单字母、缩写与带序号的名字改成说清作用的名字，注释里的缩写与代号写全。对外接口不改名：脚本文件名、命令行选项、退出码、环境变量、`lib.sh` / `preflight.sh` / `claude-hook-lib.sh` / `preflight.py` 的顶层名字、被规则点名的名字。没改的逐条登记在 `.claude/naming-sweep-exclude`。
- `comment-only-change.py` 的 `rust_code_tokens_and_doc_code` 改名 `rust_code_tokens_and_documentation_code`。它与 `SAFETY_TAG` 被使用者项目的门禁库直接 import，从这一版起按对外接口对待，再改名先通知下游。
- `gate.sh` 里调阶段的变量 `SCRIPTS` 改名 `SCRIPTS_DIRECTORY`，`gate-overlap.py` 认本包阶段的正则跟着改；`selftest.sh` 新加用例「gate-overlap/--list 认得出本包 gate.sh 调的阶段」，两边对不上就红。
- `doc-lint.sh` 历史陈述的说明文字与出路里的占位改成「（原为 <旧值>）」「曾经 <旧做法> / 现在 <新做法> / 改动依据：<为什么改>」这类写法，样本的断言跟着改。
- 新加 `comment-only-change.py`：判一批 `.rs` 改动里哪些只改了注释，`show-me-test.sh` 调它把只改注释的文件摘出去并逐个报出；弄坏开关 `SHOW_ME_TEST_BREAK=comments-count-as-code`。
- `rules-lint.sh` 的词法说明新加两种：「否则」「不然」后面跟后果（跟动作的是条件分支，照留），以及「病根」「早晚」「第一次记」「用户原话」这类论证与来历的固定说法。
- `doc-lint.sh`：agent 定义只认项目的 `.claude/agents/<名>.md` 与本包的 `agents/<名>.md`，别的目录叫 `agents/` 的不按定义判。
- `shell-lint.sh`：S5 只在 `rm` 自己那一段里找没守卫的变量路径，同一行别的命令里的不算；S7 不判 `… || grep -q` 这种「或」链。
- `doc-lint-fix-names.py`：`--registry-root` 可以给几次；不给时读 `.claude/kb-directories`；不补 `not-numbers` 声明过的术语，也不补页内自己定义的编号。
- `manifest.sh`：装进项目的副本不带 `CLAUDE.md`，校验时两边都不比这一行。

本仓配置：新建 `.claude/abbreviations`（本仓用到的 18 个领域缩写）与 `.claude/naming-sweep-exclude`（这一轮没改的部分与理由）。

## 0.0.64 — 2026-10-11

**入口脚本不带参数改成剪枝跑全部项、`--full` 才是不复用的全量，日常不拿抽样代替剪枝、每次提交在剪枝跑与全量里选一种、三种跑法都能逐项点名；阳性对照按单元钉、登记逐格写对照由哪一跑担；每个测试目标都归进一档；判定复用不设时限；副本不共用编译目录、拷贝不留修改时刻；注释不引别的文件的行号；转述的数标量的还是推的；归档删证据前查登记表点名；共用工作树认工作区锁；「先找已有的」的射程从门禁与钩子扩到验证装置与测试入口；副本目录名只在 `package-family.py` 一处算；门禁查重不再拿注释与文档串算像不像；约三十个脚本的注释删去论证与经过；门禁目录与钩子目录改成项目可登记，默认值不变；项目本地门禁阶段新增嵌套形态（一道阶段一个目录、用例是同目录下的 `.case.sh`），旧的扁平形态与 `fixtures/` 样本目录过渡期并存；kb 目录也改成项目可登记（`.claude/kb-directories`），doc-lint、历史条目编号、编号简称一致这三道都认它**

规则：
- `test-script-discipline.md`：小节「入口脚本：不带参数就是全量」改名「入口脚本：不带参数就是剪枝跑全部项」。不带参数是剪枝跑（全部项，照「判定可复用：按输入存，按前缀剪」只剪键相同、已判过的与等价的）；新加 `--full` 是全量（全部项，不读判定库、全部现判，现判的照样按键写回判定库）；`--item` 与 `--full` 合用时那几项不读判定库。剪枝跑与全量判同一个域，剪枝跑里出的红按全量的红办；抽样两样都不算。什么时候跑哪一种：每次改完跑快档，日常要跑慢档或整套时跑剪枝跑、不拿抽样代替，每次提交在剪枝跑与全量里选一种并写进产物，三种跑法都能 `--item` 逐项点名；对拍同样照这一条。慢档「什么时候跑」、完成标记、钉回快档、门禁管哪一半跟着改：剪枝跑与全量的完成标记都不认缩过规模的那一趟，两种跑法出的红都钉回快档；门禁能判的加「认 `--full`」「产物写没写这一趟是剪枝跑还是全量」，靠 review 的加「抽样有没有冒充剪枝跑」「提交那一趟跑的是不是剪枝跑或全量」。
- `sop-first.md`：新加小节「立验证装置或测试入口之前，同样先找已有的」。射程是验证装置、测试入口与跑它们的门禁阶段和快慢两档：先列已有的各判什么；判同一件事、同一批对象的，新的并进已有的那一套（换算法、上加速硬件、加流、加域都写成它的加速路径或新项，不另起名字、不另立阶段、不另分一套快档与全量）；部分重叠的重叠那部分并进去；仓里已经并存两套的先合成一套再跑，合之前不跑两套各自的全量；非单独立不可的在新入口文件头写 `# gate-similar:`。这一小节门禁还不判。
- `test-script-discipline.md` 另补三条：被测代码的每个测试目标（含可执行文件里的内联测试）都归进一档、跟着那一档的时机跑到，哪档都不归的列项时点名报；判定复用只看键、不设时限；几份仓副本不共用编译目录、拷源文件不保留修改时刻，拿副本编的脚本在编译输出里核改过的包都重编了，没有就判红。
- `test-discipline.md`「阳性对照必须对**每一条**被测的臂都跑」：对照按单元（档、族、域这类切分的每一格）钉期望集、不取并集判；跑前登记按格写出每条判据的对照由哪一跑担，担不起就补一跑或那一格不判；登记、单测单元表、复跑登记三处的正式跑逐条对得上。
- `code-discipline.md`：注释里指别的文件的位置写函数名、标题或唯一的锚串，不写行号。
- `evidence-discipline.md`「进结论的每个数，先问它是量的还是拍的」：转述给别的会话或 agent 的数逐个标「量的」或「推的」并写明是哪个量；收到的一方现查过才记，没标的按推的办。
- `evidence-discipline.md`「原样保存的证据不许事后改」：归档删上一次留下的证据之前，查被检查读的登记表（门禁登记表、钉表、变异清单这类）点名的路径，点到的不删或同一次提交改登记。
- `session-wrapup.md` 第 4 条：往同一棵工作树打补丁、合入或起编译与重活之前先认工作区锁，被占着就排队并报谁占着，自己合入时持锁。
- `GLOSSARY.md`：「全量」改成带 `--full` 跑的、不读判定库；新加「剪枝跑」；「慢档」「钉回快档」跟着改。
- `preflight-discipline.md`：项目要把门禁阶段或钩子挪出 `.claude/` 时，各登记一个文件——门禁目录登记在项目根 `.claude/gate-directory`、钩子目录登记在 `.claude/hooks-directory`，一行一条、相对项目根、不存在就是默认值 `.claude/gate.d/`、`.claude/hooks/`。正文里管这几处的射程跟着改成「项目登记的门禁目录 / 钩子目录」。
- `show-me-test.md`、`test-discipline.md`：「门禁管哪一半」与最终判据这两处的 `.claude/gate.d/` 改写成「项目登记的门禁目录（默认 `.claude/gate.d/`）」。
- `test-script-discipline.md`：「门禁管哪一半」同上改写；「自证用……红绿样本目录」改写成「红绿用例」，补上单文件形态的写法。
- `kb-discipline.md`：开篇补一句——项目把 kb 文本挪出 `.claude/kb/` 时登记项目根的 `.claude/kb-directories`（一行一条，相对项目根，`#` 后写理由，可以登记多条），没登记就还是 `.claude/kb/`；`doc-lint.sh`、`history-ordinal.sh`、`number-name-sync.sh` 认的是同一份登记。

脚本：
- `lib.sh` 新加 `project_gate_dir` / `project_hooks_dir`，`preflight.py` 新加 `project_gate_directory` / `project_hooks_directory`：读项目根的 `.claude/gate-directory` / `.claude/hooks-directory`，没有就是默认值；登记了但一行有效路径都没有判红。
- `gate.sh`：算一次 `GATE_D`（调 `project_gate_dir`），本地阶段、脚本执行位、门禁自检、本地阶段判别力这几处都改用它，不再写死 `.claude/gate.d`。
- `hooks-registered.sh`：钩子目录改读 `project_hooks_dir`，拒绝信息里的示例路径跟着改。
- `preflight-lint.py`：`PROJECT_DIRECTORIES` 常量换成现判 `PREFLIGHT.project_gate_directory`；`category_of` 改成收门禁目录与钩子目录两个参数，不再写死判别字符串。
- `gate-overlap.py`：`Inventory` 里的门禁目录与钩子目录改读 `project_gate_directory` / `project_hooks_directory`，`judged_pathspecs` 跟着算。
- `link-targets.py`：跳过的 `fixtures/` 路径改成项目登记的门禁目录下的那一个，不再写死 `.claude/gate.d/fixtures/`。
- `stage-selftest.sh`：没给阶段目录时的默认值改读 `project_gate_dir`；新增嵌套形态 `<门禁目录>/<名>/<名>.sh` 与它同目录下的用例 `*.case.sh`（头部 `# expect-exit:`、`# expect-want:`，正文是建场景的脚本），与旧的扁平形态 `<门禁目录>/<名>.sh` 加 `fixtures/<名>.sh/{red,green,…}/{setup.sh,expect}` 过渡期并存，二者各判各的；`--list-items`、`--item` 两种形态统一按阶段名点名。
- `gate.sh`：「项目本地阶段」除了扁平的 `*.sh`，也认嵌套的 `<名>/<名>.sh`，两种按阶段名合并排序后逐个跑。
- `preflight-lint.py`、`gate-overlap.py`：门禁目录下新加 `nested_gate_stages_in`，认嵌套形态的阶段脚本；`*.case.sh` 当成用例的数据，不算要判条件的脚本、不参与门禁查重的比对。
- `gate-lint.sh`、`shell-lint.sh`：用法注释里的示例路径改成「项目登记的门禁目录，默认 `.claude/gate.d/`」；扫描排除表新增 `*.case.sh`（用例的建场景正文可能故意带不安全写法）。
- `selftest.sh`：补「登记了自定义门禁目录 / 钩子目录就扫那里」「登记写坏了判红」这几组样本，覆盖 `preflight-lint.py`、`hooks-registered.sh`、`gate-overlap.py`、`link-targets.py`、`gate.sh` 五处；另补嵌套阶段配用例判得对、新旧形态过渡期并存、用例没写 `# expect-exit:` 判错这几组。
- `lib.sh` 新加 `kb_directories`：读项目根的 `.claude/kb-directories`（一行一条，相对项目根，`#` 后写理由），没有这份文件什么都不打印，调用方按各自的默认值处理；一行有理由但没写路径的，或登记的目录不存在的，判红。新加 `die_to_stderr`：同 `die`，但写 stderr——`project_gate_dir`、`project_hooks_dir`、`kb_directories` 这三个函数设计成 `X="$(fn ...)"` 取值，拒绝时若走写 stdout 的 `bad`/`howto`，消息会被命令替换吃掉、终端上只剩一个退出码，所以拒绝都改走它。
- `doc-lint.sh`：新加 `is_kb_path`、`is_kb_markdown`、`kb_markdown_files` 三个判据，读 `kb_directories` 的登记；原来写死 `*/kb/*` 的几处（rule-definition 与 history-registry 两张牌的归类、D 段的 kb/规范正文判别、C 段的历史节判据、E 段的编号定义扫描）都改用它们。
- `history-ordinal.sh`：没给文件名时的默认扫描目录、与 `git ls-tree` 比对存量键池的路径前缀，都改读登记的 kb 目录，没登记就是 `.claude/kb`。
- `number-name-sync.sh`：kb 目录登记的读取没有调 `lib.sh` 的 `kb_directories`（这份脚本只声明 `run-condition: command python3`，source `lib.sh` 会带上它对 GNU awk 的硬要求），单写了一份判法，文件头 `# gate-overlap:copy-kept` 写明原因；登记位扫描（E/D 编号）、`SKIP_PREFIX`、准入判据都跟着改用登记的目录。
- 新加 `package-family.py`：本包的 family 名读本包自己的 `I18N`，读不到取本包目录名；副本在项目里的目录 `.claude/<family>/` 只在这里算。`link-targets.py`、`number-name-sync.sh`、`preflight-lint.py` 改用它，不再各写一份、也不再写死 `.claude/singlefs-ai-sop/`；`preflight-lint.py` 把它登记为被载入的库。
- `gate-overlap.py`：算标识符重合时去掉注释（python 还去掉文档串），只在注释或文档串里像的不再算「字面上很像」；shell 只剔整行注释。
- 约三十个脚本的注释与文档串照 `rules-discipline.md` 删去论证、日期与经过，只留判据与指向；行为不变。
- `selftest.sh`：补「没有 I18N 时按副本的目录名认包装」「副本按 I18N 的 family 认、不扫」「只在注释里像的不算字面上很像」「只在文档串里像的不算字面上很像」这几格。

**升级要做的**：
- 项目自己的测试入口照新约定对一遍：不带参数是剪枝跑、`--full` 是全量；不认 `--full` 的、不带参数时不复用判定的，记进欠账表或改掉。
- 引了旧小节名「入口脚本：不带参数就是全量」的，改成「入口脚本：不带参数就是剪枝跑全部项」。
- 仓里并存两套判同一件事的验证装置的，照 `sop-first.md` 新小节记进欠账表，排在下一次跑全量之前合并。

## 0.0.63 — 2026-10-01

**新规则 test-script-discipline：测试用例与测试脚本怎么写（原子用例、不带参数跑全量、快慢两档、判定复用、硬件加速、全量的红钉回快档、测试脚本自己要有自证）；全仓统一叫「自证」；一轮知识腐烂清理；kb 的历史节按登记判；删掉死掉的「使用者名字」检查与 `dmsetup` 硬依赖**

规则：
- 新规则 `test-script-discipline.md`：用例原子化（点名单跑与在全量里跑判定相同、一条用例一个场景、随机带种子、红了只重跑红的）；入口脚本不带参数跑全量，`--quick`、`--list-items`、`--item`，项名写错退 2，门禁阶段不算入口脚本、调入口脚本时显式写档位；退出码 0/1/2/77/78 含义固定；测试脚本与判法要有自证，弄坏开关在文件头列明、自证逐个打开复跑、自证不起重活；快档、慢档两档，全量是两档相加且规模变量没设过，对拍、剪枝自证、钉回来的红例一律进快档，用编译开关分档的快档里编进来 0 条不算跑过；判定按全部输入算键复用、按共享前缀剪枝、剪枝要自证、按登记整批不判的不算剪枝；优化构建照开溢出检查与断言，`debug_assert!` 关不关由项目量过代价再定；配置开了的硬件或机器用不上就退 78，不悄悄退回 CPU 或单机；全量的每个红钉进快档并登记进钉表。三语 `CLAUDE.md` 与模板 `CLAUDE.project.md` 引用它。
- `command-safety.md`：跨轮缓存加上判定库，放 `GATE_CROSS_RUN_TMPDIR` 下或项目定的位置；并行度含进程内的线程数，从参数或环境变量取，没给按 `nproc`；`shell-lint` 判的是七条，补上 S7（pipefail 下以 `grep -q` 收尾的管道）。
- `rules-discipline.md` 第 8 条：`I18N` 早没有 `consumers=`，「使用者名字」那一格检查随之删掉，第 8 条全靠 review；三语 `CLAUDE.md`、README 不再指 `consumers=`。
- `kb-discipline.md`：第 8 条改成按项目根 `.claude/history-carriers` 判，登记的 kb 文件以「## 历史版本」收尾，没登记的不许有这一节、经过靠 git，没有这张表时每份都收尾；「上下文指代」改名「位置指代」；时间指代的判据写成「这一行或它上面任一层标题里有没有日期」。
- 知识腐烂清理：`machine-first.md`「留下的」改成「不变量」「对外格式与协议兼容」；`test-discipline.md` 做成检查的是两条（补上「转发计时」）；`preflight-discipline.md` 里 Rust 的退出码写法与 shell、python 一侧对齐（78 原样退，别的非 0 退 1）；`session-wrapup.md` 撞号指向阶段「历史条目编号」；`show-me-test.md` 补上 `crates/*/build.rs`；`verify-before-claiming.md` 与 kb 模板里的「镜像」改成与系统无关的说法；`evidence-discipline.md` 的回扫清单改成欠账表；`skills/decide` 与决策模板按 `history-carriers` 写历史；`skills/gate` 的阶段表补全，shell 纪律补上 S6、S7；`agents/INDEX.md`、`templates/kb/INDEX.md` 里指不到的引用改正。
- 术语：全仓统一叫「自证」（阶段名「门禁自检」、「环境自检」、「包含自检」、收工钩子里的「先自检」意思不同，不改）；`GLOSSARY.md` 加快档、慢档、全量、钉回快档、自证、弄坏开关、欠账表，「准入判据」改名「准入标准」，「上下文指代」「自指称呼」改名「位置指代」「自称」，「盲区」的说明改成断言或变异没盯住的代码，删掉九个只属于文件系统设计的词条。

脚本：
- `rules-lint.sh`：删掉「使用者名字」检查与它的两个样本。
- `stage-selftest.sh`：加 `--item <阶段文件名>`（可给几次，只喂点名的几道）与 `--list-items`，写错、缺值退 2 并列出可点名的阶段；没有阶段目录、目录里没有阶段时各报一句再退 77。
- `gate-overlap.py`：`--list` 的说明列不再印 `admission:` 那一行。
- `gate.sh`：两条出路改成照抄能跑通的写法（包装自己会带项目根）。
- `env.sh`：删掉本包没用到的 `dmsetup` 硬依赖。
- `script-modes.sh`（阶段「脚本执行位」）：射程里有空目录判红，出路是放一个 `.keep` 再 `git add`。git 存不下空目录，样本 `rules-lint/empty` 要的空目录从来没进过提交，只在工作区里过，`gate.sh --staged` 一跑就判错；这个目录补上了 `.keep`。
- `doc-lint.sh`：历史节按 `.claude/history-carriers` 判（路径不存在、没写理由也判红）；编号是标识符或环境变量名的一段时不算引用；出错信息里「上下文指代」改成「位置指代」。`doc-lint-fix-names.py` 不往反引号里补简称，编号是那一段最后一个词时补在闭合反引号后面。
- 约三十处注释、出路与用法说明照现状改正：指向已删规则句子的引用、写错的条数（`shell-lint` 七条、`doc-lint` A–M、`changelog-lint` 五条、只在本包跑的阶段四个）、`relay-timing-lint.py` 与 `number-name-sync.sh` 的扫描范围、`history-ordinal.sh` 在英日仓判不到而没报未实现。

**升级要做的**：
- 项目 `CLAUDE.md` 的规则清单加一行 `@.claude/singlefs-ai-sop/rules/test-script-discipline.md`，doc-lint 判没 `@` 的规则。
- kb 要分带不带历史的，在项目根建 `.claude/history-carriers`（一行一个目录或文件，`#` 后写理由）；不建照旧每份都以「## 历史版本」收尾。
- 项目自己的测试入口脚本与验证代码照新规则对一遍，对不上的记进欠账表。
- 用到被删九个术语的，收进项目自己的术语表；还要 `dmsetup` 的，放进项目自己的环境检查。
- 项目 `.claude/gate.d/`、`.claude/scripts/` 下要留的空目录（多半在样本里）放一个 `.keep` 并 `git add`，否则「脚本执行位」判红。同步副本时为那个空样本目录写的排除可以去掉。

## 0.0.62 — 2026-09-29

**新踩的坑照样做成会红的检查，立的时机改成按批；报进度不为门禁重跑整轮；回扫按批做；收工钩子 gate-reuse-check 可以不注册；项目的轻脚本不再写准入与运行条件；四篇理念类规则在项目里不 @ 常驻；新增补简称的 `doc-lint-fix-names.py`；`history-ordinal` 认嵌套的历史节；发版按周合批。**

规则：
- `sop-first.md`「边界」：能变成检查的，形态照旧（会红的检查，不做成提醒），立的时机按批：坑先记进项目的欠账表，一周合一批评估，判同一件事、同一批对象的并成一格；正在反复发生、会毁数据的当场立。每道门禁、每个钩子写退役判据。同文件的「先补门禁」「踩到新坑」、`show-me-test.md` 那一节、`session-wrapup.md` 第 1 条都指向这一节。
- `session-wrapup.md` 第 0 条与 `verify-before-claiming.md`「门禁现在过不过」：引最近一次 `gate.sh --staged` 的汇总（日期与那棵树的哈希）；那之后有改动就说「上次绿、之后改了哪些没跑」，不为报进度重跑整轮。
- `evidence-discipline.md`：新立的判据与撤回的数，回扫按批做：各记一行进项目的回扫清单，随下一次阶段同步一批扫；两个标题随之改名。
- `preflight-discipline.md`：项目侧只管 `.claude/gate.d/` 与 `.claude/preflight-dirs` 登记的目录；`.claude/scripts/`、`.claude/hooks/` 这类轻脚本不写准入与运行条件。
- `sop-first.md`「谁来查」：收工钩子 `gate-reuse-check.sh` 改为可选，查重以提交前的「门禁查重」为准。
- `kb-discipline.md` 第 5 条：缺简称的引用先跑 `doc-lint-fix-names.py` 补上，再跑 `doc-lint.sh`。
- `writing-discipline.md`：「说人话」一节改名「文风要简单自然」。
- 三语 `CLAUDE.md`：发版按周合批。`README`：副本不带本仓的 `CLAUDE.md`。
- 模板 `CLAUDE.project.md`：engineering-philosophy、machine-first、design-doc-discipline、pushback-discipline 四篇不 `@` 常驻，开会话整份读一次，登记在 `<!-- doc-lint:read-once … -->`。

脚本：
- `hooks-registered.sh`（「工具层的闸」）：本包的钩子文件头写了 `# hook-registration: optional <理由>` 的，项目可以不注册，成功那句逐个列出没注册的；理由不到 8 个字判红；项目自己的钩子写这一行不算数。`gate-reuse-check.sh` 带上这一行；`gate-overlap.py` 把它当机器声明，不拿它当描述。
- `doc-lint.sh`：规则清单检查（K）认 `<!-- doc-lint:read-once … -->` 登记的规则；时间指代（D-3）看每一层祖先标题里的日期，`### 日期` 下再分 `#### ` 的写法认得出；kb 里全篇是历史登记的文件加 `<!-- doc-lint:history-registry -->`，从第一个 `## ` 起不比对指代、历史陈述与文风词表（只许用在 kb 里，别处判红）；一份文件里没带简称的编号引用多到输出超过管道缓冲时，只列前 3 条的那一段让整个脚本退 141、后面的检查全没跑，改成读完全部输入。
- 新脚本 `doc-lint-fix-names.py`：按 doc-lint 认的两种登记位，给孤零零的编号补「（简称）」，别的编号的简称括注里的不补，只补不判；带 `--selftest`，弄坏开关 `DOC_LINT_FIX_NAMES_BREAK=touch-registry` 时自检判红。
- `history-ordinal.sh`：扫 `.claude/kb` 下全部 `.md`；位置钥匙改成「`## ` 节 + `### 日期` + 点名词」，同一把钥匙下「其 N」撞了才算撞号；旧写法 `### 日期（其 N）` 照认。取键抽到新脚本 `history-ordinal-keys.py`（在 `cd` 到仓根之前取它的绝对路径，相对路径起也找得到），基准侧按整个 kb 树汇总。
- `preflight-lint.py`：项目目录只剩 `.claude/gate.d/`；登记目录里 install.sh 铺的包装同样不另判。

**升级要做的**：
- 项目 `CLAUDE.md` 跟着模板不 `@` 那四篇的，在同一份文件里写 `<!-- doc-lint:read-once engineering-philosophy.md machine-first.md design-doc-discipline.md pushback-discipline.md -->`，否则 doc-lint 判漏引。
- 不用收工钩子的，从 `.claude/settings.json` 删掉 `gate-reuse-check.sh` 在 `Stop`、`SubagentStop` 上的注册；留着的照旧两处都挂。
- `.claude/preflight-exclude` 里指向 `.claude/scripts/`、`.claude/hooks/` 的行删掉：那两处不再判，留着会判「一个要判的脚本都没排到」。
- 欠账表、回扫清单按项目自己的形态建。

自检从 600 涨到 608 个用例；可选注册的三处判断各打一条变异（不认可选声明、放开项目自己的钩子、去掉理由长度），全部被抓到。

## 0.0.61 — 2026-09-27

**上游不再绑使用者项目的验证手段：未实现清单里项目自己的手段改由项目登记，共享规则、模板、skill 里不再点名它们；规则一律只写判据、步骤、射程、默认做法与指向，解释和论证全部删掉。**

上游不绑下游：
- `gate.sh` 的未实现清单只带两个共享键：「最终判据」「命名纪律（shell）」。项目自己的验证手段登记在项目根 `.claude/gate-not-implemented.tsv`：一行一条，制表符分隔「键、缺的是什么、覆盖之后仍要提醒的话（可空）」。少一列、键或说明为空、与共享键或前面的行重名，都判红（阶段「项目登记的未实现手段」）。收尾那句覆盖提醒按登记表第三列逐键打。
- `rules/test-discipline.md` 删掉「崩溃一致性只能靠崩溃点重放验证」「功能正确性靠模型对拍」「checker 即规范」三节，`rules/evidence-discipline.md` 删掉「文件系统特有的反推缺口」；这几节由使用者项目收进自己的规则。
- 删掉 `skills/crash-test`；`GLOSSARY.md` 删掉「崩溃点重放」「模型对拍」两条；`env.sh` 里 dmsetup 的说明改成通用说法（仍是必需依赖）。
- 规则、模板、skill、脚本出路里剩下的「模型对拍」「崩溃点重放」「checker」改成「项目的检查」「项目自己的装置」这类说法；模板 `kb/invariants.md` 那一列改名「检查状态」。
- 不再点名使用者项目：`README` 的「使用者」一节与许可证那句、`templates/CLAUDE.project.md` 的「文件系统设计特有的规则」、`verify-before-claiming` 的「别家文件系统」、`relay-timing-lint.py` 注释与样本里的实验号；`I18N` 删掉 `consumers=`，rules-lint 的使用者名字那一条随之记「无对象可判」。

规则精简：
- 三语 `CLAUDE.md` 加一句：解释和论证在 `rules/` 里是多余的。
- 16 篇规则逐篇删掉论证、来历、实测经过与重复的话，只留判据、步骤、阈值、射程与例外、默认做法、指向；标题与编号不动，被别处引用的都还在。中文从 2438 行减到 1861 行。
  精简后另派独立核对逐篇对照新旧稿，丢了的判据补回、意思变了的改回（如「可以」被写成「必须」、禁令丢了限定条件），`code-discipline.md` 各表的处置「留下，理由改写」改成「留下」。英日照中文的改动逐篇改过、重新盖章。

**升级要做的**：
- 本地阶段 `# gate-covers:` 里用了共享键之外的键（例如项目自己的重放、对拍手段），先在项目根建 `.claude/gate-not-implemented.tsv` 登记这些键；没登记的键会被判「清单里没有的项」。
- 项目的 `.claude/skills/crash-test/SKILL.md` 若是指向共享正文的桩，改成项目自己的正文；`.claude/install-owned` 里登记了它的，删掉那一行（install.sh 不再铺它，登记了会判不合规、不刷版本戳）。

自检从 598 涨到 600 个用例；登记表解析的变异 5 条，全部红在预期的那一例（其中一条是把逐列切换回 `IFS=$'\t' read`：连着的两个制表符会并成一个，第二列空时第三列被读成说明、不判红）。

## 0.0.60 — 2026-09-27

**门禁阶段的准入或运行条件不满足时判红（只有「输入没变」还记本次未跑）；共享阶段无对象可判一律退 77、只跑了一部分的逐项报进汇总；check.sh 的 cargo 可以经项目登记的前缀跑（内存上限这类包装）；规则纪律与文档铁律在英文、日文上补了能判的那几条，英日译文按原文逐篇对齐。**

门禁的判法：
- `gate.sh` 起阶段之前判它的条件：只因为「输入没变」不满足的，不起、记「本次未跑」；别的条件不满足的，不起、记失败，门禁判红，列出没满足的条件与出路。`--force` 照旧：照起、记「强制跑过」、不前移 gate-ok。
- `rules/preflight-discipline.md`：`run-condition: none` 只写给确实没有环境要求的脚本；要工具、设备、权限的写成 `command` 或 `check`，不留到脚本里自己判。本仓的 `install.sh` 照这条改成 `command gawk`。
- `inputs-changed` 新增 `tool:<可执行文件名>`：把它在 `PATH` 上解析到的真实路径与 `--version` 的输出算进输入，不在 `PATH` 上也是一种取值；每一行至少写一个路径。
- 共享阶段这一轮无对象可判时退 77，`gate.sh` 记「本次未跑」，不记通过：规范版本（SOP 仓自身）、构建与单测（项目里没有 .rs）、版本纪律（没碰规范本体）、规则清单与各语言同步（译本仓）、工具层的闸（一个钩子都没有）、Show me test（差异里没有 crates 代码）等。
- 阶段只跑了一部分时，跳过的那一部分用 `lib.sh` 的 `report_not_run` 报（不 source `lib.sh` 的阶段往 `$GATE_NOT_RUN_FILE` 追加一行，变量不在时不写），`gate.sh` 收进汇总的「本次未跑」；报过的那一次不记成「上次成功」，报过的本地阶段也不算覆盖了 `# gate-covers:` 那一项。
- `gate-lint.sh` 的「扫到 0 项也不是通过」改判脚本里最后一句成功句：它要带一个在脚本里数出来的量；确实不扫对象的，单独写一行 `# gate-lint:nocount <理由>`，理由至少 8 个字。

`scripts/check.sh`：
- 起的每一条 cargo（fmt、clippy、build、test）经项目根 `.claude/cargo-command-prefix` 登记的前缀跑：一行 `<命令与参数>  # 理由`，按空白切词、不认引号，相对路径从项目根算。
  文件在而读不出一条能用的前缀就判红，不退回无包装：要正好一行、要写理由、第一个词要找得到、像路径的词要存在（选项与赋值不算）、先空跑一次 `<前缀> true` 要成功。失败信息带退出码，并说明前缀自己的退出码按前缀自己的说明读。
- 报出跑了几个测试二进制、几条测试；cargo test 退 0 却一条都没跑，判红。
- `gate.sh --staged` 时源仓有这份登记、HEAD 加暂存区里没有，判红：临时树里没有它，里层的 cargo 会不经前缀跑。

别的脚本：
- `stage-selftest.sh` 除了 `red`、`green`，也跑样本目录下别的带 `expect` 的子目录（先 red、green，其余按名字）；子目录没有 `expect` 判错；没配样本的阶段逐个报「本次未跑」。
- `lib.sh`：`changed_files` 任一条 git 失败就返回 1、一行不出（调用方判「判不了」，不当成没有改动）；还没有提交的仓里暂存了的文件也算改动。`rust_source_files` 抽成共用，命名纪律与构建与单测用同一份口径。
- `gate.sh`：跑符号链接形式的本地阶段；`--staged` 中途退出（包括被 INT、TERM 打断）要说出来；gate-ok 写不进去要说出来；项目根没有 Cargo.toml 时，只有往上到项目根都没有 Cargo.toml 的 .rs 才判「没被构建过」，都在自带 Cargo.toml 的子目录里的记本次未跑。
- `script-modes.sh`：符号链接判它在暂存区里指向的那一份；射程里判不了的目录逐个报「本次未跑」。`preflight-lint.py` 也判符号链接形式的阶段。
- `history-ordinal.sh`、`hooks-registered.sh`、`version-discipline.sh`、`link-targets.py`、`env.sh`、`number-name-sync.sh`、`relay-timing-lint.py`、`i18n-sync.sh` 与三个钩子：判不了的情形（基准解析不到、注册读不出、文档不是 UTF-8、找不到仓根或会话记录）说出来并给出路，不当成通过；`env.sh` 的 git 版本分主次号比。`i18n-sync.sh --update` 在译本仓里说清什么也没做、退 0，`--stamp` 指到参照仓。

规则纪律与文档铁律在英文、日文上：
- `rules-lint.sh` 在英文、日文上判记录小节、论证小节、带日期的行、没带劝阻句的链接与使用者名字，解释性段落与半句只认「标签词加冒号」（`Observed:`、`実測：` 这类）；以连词起头的与词法说明在这两种语言上报未实现。中文另补两处：段首的标签词加了粗体（`**为什么**：`）也认；段首反引号里的（在举字段名，如「`**依据**：` 只写指针」）不算这一段的标签。
- `doc-lint.sh` 在日文上判位置指代与自称（「上記」「前述」「本節」「本文書」这类专用词）；时间指代、历史陈述、文风在英日上仍报未实现，位置指代与自称在英文上也未实现。
- 样本的语言钉在样本上：`rules-lint/`（中文）、`rules-lint-en/`、`rules-lint-ja/`、`doc-lint-ja/` 各按自己的语言判（`RULES_LINT_LANG`、`DOC_LINT_LANG`，设了就自报），三个语言仓都跑全部样本，英日仓不再缺那 17 个。

文本：
- 英日译文逐篇与中文原文对齐：删掉中文早已删去的实测案例、论证与历史，补上漏译的判据，改正说反、说宽的几处（逐篇比对查出英文规则 29 处、日文规则 21 处，其余文件英文 9 处、日文 4 处；改完再逐篇比一遍，又改了英文 3 处、日文 8 处）。这些译文此前的溯源标记照样盖着——盖章只记「有人盖过」，内容对不对仍靠比对。
- 中文原文修了六处：`design-doc-discipline.md` 删掉「为什么」那段论证；`machine-first.md` 删掉指向不存在小节的一句；`evidence-discipline.md` 的「同篇」改成 `kb-discipline.md` 第 2 条；`command-safety.md` 补上截断的半句、删掉指向已删实测的说法；`rules-discipline.md` 改正「项目要自己接本地阶段」的过时说法（`gate.sh` 自己起「规则纪律（项目本地）」）。
- `skills/gate/SKILL.md` 里「造一个会红的样本」换成缺收尾历史节的 kb 文档：哪种语言的仓都会红。

自检里两条「中途打断门禁」的用例给被打断的那道门禁单开一个 TMPDIR：整组收到 INT 的那一刻，里层正在建的临时目录（算工作区指纹用的）来不及删，此前偶发地漏进外层门禁的 TMPDIR，让「跑完没留下临时文件」判红（单独连跑 10 次漏 2 次，改后 0 次）。

**升级要做的**：
- 门禁阶段的前提（工具、设备、权限）写进文件头的 `run-condition`（`command` 或 `check`），不再写 `none` 然后在阶段里自己判；条件不满足时门禁判红。
- 要给 cargo 挂内存上限这类包装的，在项目根建 `.claude/cargo-command-prefix`，并把它提交：`gate.sh --staged` 要在 HEAD 加暂存区里看到它。
- 项目本地阶段这一轮无对象可判退 77；只跑了一部分的，把跳过的那一部分报进 `$GATE_NOT_RUN_FILE`（写成 `${GATE_NOT_RUN_FILE:+…}` 这种带守卫的形式）或调 `report_not_run`。
- 扫一批对象的本地阶段，最后一句成功句要带数出来的量；不扫对象的写单独一行 `# gate-lint:nocount <理由>`。
- 本地阶段的样本目录里，`red`、`green` 之外的子目录也会跑，每个都要有 `expect`。

自检从 496 涨到 598 个用例；变异 59 条（cargo 前缀 5、门禁判法与英日词表 18、另一批改动 20、审查与下游预跑修的 16），全部红在预期的那一例。
对抗审查一轮，打中 13 处（只跑了一部分的本地阶段照样算覆盖、符号链接形式的阶段执行位判错也不判条件、前缀里的赋值被当成路径、空仓里暂存的代码漏掉、`--staged` 被打断时退出码与提示被吞、gate-lint 认计数的几处误判等），逐条修掉并各有用例盯着。

## 0.0.59 — 2026-09-26

**每个脚本在开头写明什么时候该调、什么时候不能调，开跑之前先判：条件不满足就拒绝执行（退出码 78），带 `--force` 才照跑，照跑的记成「强制跑」；门禁阶段在起之前由 gate.sh 判，不满足就不起。**

新规矩：
- `rules/preflight-discipline.md`「准入与运行条件」：文件头写 `admission:`（什么时候该调：这一次调有没有意义）与 `run-condition:`（什么时候不能调：环境撑不撑得住），两类各至少一行，写了几行要全部满足。
  写法 `always <理由>`、`inputs-changed <路径…> [env:<变量名>…] [arguments]`、`check <命令> :: <出路>`、`none <理由>`、`command <可执行文件名…>`、`single-instance`。
  实验的准入写 `inputs-changed`，登记代码、决策、跑前登记：它们自上次成功跑完以来没变，重跑就被拒；几行 `inputs-changed` 合成一份输入。
- 射程是全部脚本：本包的 `install.sh`、`scripts/`（含钩子），项目的 `.claude/gate.d/`、`.claude/scripts/`、`.claude/hooks/`，以及项目在 `.claude/preflight-dirs` 登记的实验目录（.sh、.py、.rs 都判）。
  库、样本逐个登记进排除表（本包 `PACKAGE_EXCLUDED`，项目 `.claude/preflight-exclude`），只 exec 共享脚本的包装不另判。
- 三语 `CLAUDE.md` 与项目模板 `templates/CLAUDE.project.md` 引这条规则；术语表加「准入条件」「运行条件」「强制跑」。

新脚本：
- `scripts/preflight.py`：解析声明、现判、记「上次成功」的输入指纹（记在仓的公共 git 目录 `sop-preflight/` 下），只此一处。
  记的是开跑时判的那份指纹；收尾时重算对不上（跑的过程中输入被改了）、强制跑的、跑失败的，都不记。
  判条件的子进程不读调用方的标准输入（钩子的 JSON、git 喂给 pre-push 的 ref 都在那里），也不带 git 钩子留下的 `GIT_*` 变量；没有 git 时按「不在 git 仓里」往下判，不崩。
- `scripts/preflight.sh`：shell 一侧的 `preflight` 与 `preflight_record_success`，只定义函数、不改 shell 选项。lib.sh source 它；
  钩子与 pre-push 直接 source 它，不必为了判条件多出 set -e 与 gawk 两样依赖。开头照抄一行：`preflight "${BASH_SOURCE[0]}" "$@"; set -- ${PREFLIGHT_ARGUMENTS[@]+"${PREFLIGHT_ARGUMENTS[@]}"}`；
  脚本路径与 preflight.py 的路径都先转成绝对路径，脚本之后 cd 到别处照样记得下指纹。没有 python3 判不了，按不满足拒绝（78），`--force` 照跑。
- `scripts/preflight-lint.py`，新门禁阶段「准入与运行条件」：两类声明齐不齐、写法认不认得、写没写在代码之前、`inputs-changed` 的路径在不在、
  开头先调了 `preflight` 没有（shell 看它之前 source 过 lib.sh 或 preflight.sh、只有 set 选项 / source / 整行赋值；python 看 `__main__` 段第一句，
  它之前的顶层语句不许读参数、读标准输入、起子进程、开文件；Rust 看 `fn main` 第一句）、写了 `inputs-changed` 的调没调 `preflight_record_success`、排除表与登记表指不指得到；包装只认 install.sh 铺的那几行。

`gate.sh`：
- 收 `--force`；起每个阶段之前先判它的条件，不满足就不起，汇总里记「本次未跑」并列出没满足的条件。
- `gate.sh --force` 把 `--force` 转给条件没满足的阶段，这样跑过的记「强制跑过」，不记通过、不算覆盖未实现清单里的项。
- 起不起只信门禁的预判：阶段起了之后退 78（它调的脚本拒绝了传出来的也一样）按失败记。
- 有阶段强制跑过、或者因为「输入没变」之外的原因没起，这一轮不前移 gate-ok，末句不说「全部通过」；退出码只看有没有阶段判红。
- 项目没有 `.claude/preflight-dirs` 时，汇总里把实验脚本这一类记成「本次未查」。

本仓自己也生效：`scripts/` 下 28 份脚本、4 个钩子与 `install.sh` 全部写了条件并在开头先判；`env.sh` 多查一项 python3。
`selftest.sh` 的准入是 `inputs-changed ./ ../I18N ../install.sh ../VERSION ../templates ../agents ../skills`：这些自上次通过以来没变，门禁里「门禁判别力」就记「本次未跑」、不再重跑。
`stage-selftest.sh` 给写了条件的本地阶段喂样本时带 `--force`：样本只验判得对不对，不被「输入没变」挡住，也不记成上次成功。

**升级要做的**：
- 按 `rules/preflight-discipline.md` 自检每个门禁阶段、项目脚本、钩子与实验：文件头写两类条件，开头先调 `preflight`；实验写 `inputs-changed` 并在成功跑完时记指纹。
- 建 `.claude/preflight-dirs` 登记实验目录（没有实验也建，写一行注释）；库、样本与还没改完的脚本逐个登记进 `.claude/preflight-exclude`，写明理由，改完一个删一行。
- 项目 `CLAUDE.md` 加一行 `@.claude/singlefs-ai-sop/rules/preflight-discipline.md`（缺了文档铁律判红）。
- 写产物的实验，把 `PREFLIGHT_FORCED` 写进产物；引用强制跑的产物时写明。Rust 实验的 `preflight` 函数由项目自己写，契约在规则的「开头先判」一节。

自检从 438 涨到 496 个用例；变异 38 条（gate.sh 9、preflight.py 10、preflight.sh 5、preflight-lint.py 13、stage-selftest.sh 1），全部判红；37 条红在预期的那一例，另 1 条（强制跑时不记的那道守卫）红在「--force 照跑」那一例：行为另有指纹交接兜着，只剩提示句看得出来。
对抗复核一轮，打中 11 处（跑的过程中改了的输入被记成测过了、多行 inputs-changed 只认最后一行、阶段起了之后传出来的 78 被当成没起、cd 之后记不下指纹、缺 git 时崩溃等），逐条修掉并各有用例盯着。


## 0.0.58 — 2026-09-26

**子 agent 交回之前删掉自己建的编译目录与仓副本，由钩子拦；测试装置删掉自己建的镜像，由门禁阶段「跑完没留下临时文件」判；推 master 改成先验完、再连远端。**

新规矩：
- `rules/session-wrapup.md` 第 5 条「子 agent 交回之前，删掉自己建的编译目录与仓副本」：删这一次自己建的编译目录（`target`、`CARGO_TARGET_DIR`、带 `CACHEDIR.TAG` 的缓存）与仓副本（clone、拷出来的仓、git worktree）；
  报告、要入库的产物、主 agent 要核的复跑材料、别人建的、项目根里的不删。删前 `du -sh`，报告里写一行删了哪些、各多大；没删的逐个写「没删 <全路径>：<为什么>」。
- `rules/command-safety.md`「测试镜像一律放临时目录」：建镜像的装置在测试结束时自己删（Drop 守卫、`trap … EXIT`），要留现场由显式开关打开；
  有意跨轮复用的缓存放 `${GATE_CROSS_RUN_TMPDIR:-${TMPDIR:-/tmp}}`，不放 `$TMPDIR`。
- `rules/sop-first.md` 第 6 项：只该在某个工具上触发的钩子，`hook-events` 写成 `<事件>:<工具名>`，注册在认得这个工具的 matcher 上。

新脚本：
- `scripts/claude-hooks/handback-scratch-check.sh`（挂交回工具 `SubagentHandback` 的 PreToolUse 与 `SubagentStop`），判定在 `scripts/handback-scratch.py`：
  按时间窗认归属——临时目录里、在这个子 agent 自己的某次工具调用还没结束时建的（看 statx 的创建时刻；后台命令延到它的完成通知）、它的调用里提到过的编译目录、工作树与仓副本，
  交回时还在、报告里又没写那一行，就拦下交回，列出清单与删法（工作树用 `git worktree remove --force`）。
  共用目录（临时目录的根、`claude-<uid>`、会话与 scratchpad 那几层）和项目根里的不判；会话记录读不了时说「判不了」，不当作干净放行。
- `scripts/session-transcript.py`：读 Claude Code 会话记录只在这一处，`gate-overlap.py` 与新判定共用。
- `scripts/claude-hook-lib.sh`：钩子从输入里取字段只在这一处，`gate-reuse-check.sh` 改成调它。

`gate.sh`：
- 每一轮给各阶段一个这一轮自己的 `TMPDIR`（`gate-run.XXXXXX`）；跨轮缓存用 `GATE_CROSS_RUN_TMPDIR`，嵌套跑时沿用外层的。
- 新收尾阶段「跑完没留下临时文件」：别的阶段都绿而里面还剩东西，判红、列出名字与大小，退出时删掉；
  有阶段判红时这一项记本次未判，整个目录留着看现场（写 `.kept-by-gate` 标记），同一个项目根只留最近 3 个，更早的删不掉只警告、不断门禁。

`hooks-registered.sh`（「工具层的闸」）：认 `hook-events` 里的 `<事件>:<工具名>`，核注册挂在认得这个工具的 matcher 上；`gate-overlap.py` 比较触发点时同样带上 matcher。

推送（并入另一个会话留在工作区里的改动）：
- `scripts/push-all.sh` 是推 master 的唯一入口：先把全部语言仓验完（在 master、工作区干净、VERSION 相同、门禁全绿），验完才连远端，逐个推验过的那个提交；验完之后哪个仓的 HEAD 变了，一个都不推。
- `scripts/githooks/pre-push` 只拦不验：直接 `git push` master 当场拒绝，指回 push-all.sh；推别的 ref 照常放行。
  此前在钩子里验：`git push` 先连上远端再跑钩子，三仓门禁要十几分钟，那条 SSH 连接闲置被掐，0.0.57 推送时 zh 就没推上去。
- 三语 `CLAUDE.md` 的推送段落跟着改。

本仓自己也生效：三个语言仓的 `.claude/settings.json` 注册新钩子的两处。

**升级要做的**：
- `.claude/settings.json` 注册 `handback-scratch-check.sh` 两处：`PreToolUse`（matcher `SubagentHandback`）与 `SubagentStop`，写法在它的文件头；缺一处「工具层的闸」判红。
- 有意跨轮复用的缓存（变异测试的编译目录、下载或转换的缓存这类）改放 `${GATE_CROSS_RUN_TMPDIR:-${TMPDIR:-/tmp}}`；留在 `$TMPDIR` 里的会被「跑完没留下临时文件」判红并删掉。
- 阶段、自检与测试装置建的临时目录和镜像，跑完自己删。

自检从 427 涨到 438 个用例；交回钩子自带 55 种情形的自检，gate-reuse-check 的 13 种照过。
变异：`gate.sh` 与 `hooks-registered.sh` 打了 14 条，交回钩子的判定与会话记录库打了 47 条，全部被抓到。
对抗复核跑了三轮，打中的都改了；拿 60 份真实的子 agent 会话记录空跑，拦下 4 份，逐个核过都该拦。

## 0.0.57 — 2026-09-25

**新加门禁或钩子之前，先找已有的：agent 收工时由收工钩子拦下来自检，提交前由门禁阶段「门禁查重」再判一遍。**

新规矩（`rules/sop-first.md`「加门禁或钩子之前，先找已有的」）：
- 已有的管同一件事就追加进去，判同一批对象就合并，共用的逻辑抽成库；非单独加不可，在新文件里逐个写 `# gate-similar: <已有的> <为什么不并进它>`。
- 新钩子在文件头写 `# hook-events:`，列出要挂的每个事件。

新脚本：
- `scripts/claude-hooks/gate-reuse-check.sh`（收工钩子，挂 `Stop` 与 `SubagentStop`）：主 agent 与子 agent 收工时，只看这个会话开始以来它自己写过的门禁与钩子。
  没写声明、同一触发点上或字面上很像的已有一份没点名、整段抄了已有的，就拦下收工。同一份判定在续跑里只拦一次，结果变了再拦。
- `scripts/gate-overlap.py`（门禁阶段「门禁查重」）：判定都在这里，收工钩子也调它。存量不翻，只判新加与改动的部分；
  整段相同的门槛是连续 8 行（去掉空行、注释与短行，压过空白之后）。`--list` 列出已有的门禁、钩子与各自的触发点。
- `scripts/hook-registrations.py`：读 settings.json 里的钩子、认「一条注册命令指向哪个钩子」只在这一处，`hooks-registered.sh` 与 `gate-overlap.py` 共用。
  `hooks-registered.sh` 此前按子串认，`guard.sh` 会被认成 `old-guard.sh` 的注册。

`hooks-registered.sh`（「工具层的闸」）：
- 钩子文件头写了 `# hook-events:`，每个事件都要有一条注册指向它。只挂 Stop、不挂 SubagentStop，子 agent 那里这道闸就不在。
- 没注册时逐个报出该挂的事件；装进来的副本里的钩子只给「注册」这条出路，不给「删掉」。settings.json 读不了时，说清是文件本身坏了。

回扫：0.0.56 收上来的七个阶段落在这一版的 diff 窗口里，逐个补上 `gate-similar`，
并如实写明两处还没抽成共用的重复：读 `.claude/doc-lint-exclude` 的函数有三份且已分叉；登记标题的解析与 doc-lint 各写一份。

本仓自己也生效：三个语言仓各加一份 `.claude/settings.json`，注册包里的两个钩子。

**升级要做的**：使用者项目在 `.claude/settings.json` 的 `Stop` 与 `SubagentStop` 上各注册一次 `gate-reuse-check.sh`（写法在它的文件头），不注册「工具层的闸」判红。

同一版并入另一个会话的修补：
- `gate.sh --staged` 跑绿时，说明这一轮没给 gate-ok 前移，以及怎样让它前移。
- `script-modes.sh` 每个目录用它自己的仓根解：`--staged` 时项目在临时 worktree、副本在真仓，拿一个仓根去 `ls-files` 另一个仓，会报「一个都没查到」。
- `stage-selftest.sh` 把阶段目录换成绝对路径，并在样本里清掉 `GATE_DIFF_BASE`。

自检从 395 涨到 427 个用例；收工钩子自带 13 种情形的自检；打了 21 条变异，全部被抓到。

## 0.0.56 — 2026-09-21

**规范正文不写某一个使用者的东西，这回连脚本注释一起清干净；使用者项目的十二条通用检查收归上游；修 0.0.55 里一处让下游门禁拦腰断掉的先用后定。**

修回归（`scripts/gate.sh`）：
- 0.0.55 加的「agent 定义纪律」阶段调用了几十行之后才定义的 `run_rules_lint`，
  而 SOP 仓自己没有 `.claude/agents/`，那个 `if` 从来没进去过——三仓门禁全绿，
  装了 agent 定义的项目一跑就断在那一行，只跑了 121 项、没有汇总行、后面的阶段一个都没跑。
  那一段本来就是重复的（「规则纪律（项目本地）」已经把 agent 定义当额外文件扫了），删掉；
  顺带把它的条件放宽成「有 `.claude/rules` 或 `.claude/agents` 就跑」，补上只有 agents 的项目那个缺口。
- **新增收尾断言**：跑完必须打印汇总行，中途退出就在 stderr 明说「门禁没跑完就退出了」并返回原退出码。
  中途退出时「没跑」和「跑过了」在输出里长得一模一样，这一条以前谁也没守。

去名（`rules/rules-discipline.md` 第 8 条的彻底执行）：
- 脚本注释里的实测出处 28 处、门禁样本 4 处、`README.md`、`install.sh`、`templates/` 全部改成不指名。
- 唯一一处**代码里**的下游名字：git ref `refs/singlefs/gate-ok` 改成 `refs/sop/gate-ok`。

使用者项目的本地阶段收归上游，这一版十二条：
- `doc-lint.sh`：历史语气「此前写的是 X」这一族 12 条模式（每条 why 各不相同，样本逐条盯着）。
- `shell-lint.sh` 新增 **S7**：pipefail 下以提前退出的 `grep -q` 收尾的管道——命中会被读成没命中。
  上游 `lib.sh` 自己有两处这种写法，一并改成先落变量再判。
- 新脚本 `script-modes.sh`（脚本执行位在暂存区里没丢）：**上游自己的 changelog-lint、show-me-test、
  version-discipline 三个 `.sh` 的执行位正丢在暂存区里**，这一版一并修好。
- 新脚本 `stage-selftest.sh`（项目本地阶段自己会不会红）：上游的「门禁判别力」只覆盖共享脚本，
  项目在 `.claude/gate.d/` 里接的那一批此前没人验。
- 新脚本 `link-targets.py`（相对链接与「第 N 节」指向）：两类失效都是静默的。
- 新脚本 `history-ordinal.sh`（本次新增的历史条目撞没撞号）：公共编号先到先得。
- 新脚本 `hooks-registered.sh`（工具层的闸注册着、自检过得了）：钩子被删掉或改坏时那道闸静默消失。
- 新脚本 `relay-timing-lint.py`（读子进程输出的循环不许一边打时间戳一边转打）：射程与冻结证据清单都改成现算。
- 新脚本 `number-name-sync.sh`（编号与简称在 doc-lint 够不到的源码注释与记录里也要一致）。
- `rules-lint.sh` 的词法说明加「计划第 N 节」；`gate.sh` 新增 `run_stage_may_skip`：退出码 77 记「本次未跑」。
- 下游对应的 10 个本地阶段与 2 个库脚本随之删除，判据一条没丢——每条都在使用者项目上实测过。

自检从 373 涨到 395 个用例。

## 0.0.55 — 2026-09-21

**0.0.54 把指代检查扩到规范文本时，连工作对象一起判了；顺带收编 singlefs 的时间指代检查。**

规则（`rules/`）：
- `kb-discipline.md` 第 1 条新增**时间指代**：「本轮」「这一轮」「上一轮」「前一轮」「上轮」一律不许，
  写成锚（日期加「那一轮」，或点名那次实验的编号）。门禁的判据是这一行或它所属的最近一个标题里有没有日期。
  三类不查：「下一轮」是泛指；「本次」「上次」「这次」多挂在技术对象上；历史节的每条都挂在日期标题下。
- `kb-discipline.md` 第 1 条的「上方」「下方」从「门禁不查」改成**只查带「见」的两个形态**
  （「见上方」「见下方」）：带了「见」就只能是文档位置，光秃的那两个多指物理位置。
  同时补上光秃的「下一节」，与「上一节」对称收窄（排掉「下一节点」「下一节拍」）。
- `rules-discipline.md` 第 7 条写明规范文本与 kb 的判据差别：自称只判指文档结构的那几个词
  （「本节」「本章节」「本表」「本文档」「本条」）；「这个实验」「这条决策」这类领域对象词不判，
  规范文本讲的就是怎么处理这些对象；时间指代也不判，规则对每一轮都生效。
- `rules-discipline.md` 新增第 8 条「正文不写某一个使用者的东西」：规范是给任何使用者读的，
  正文里不许出现使用它的项目的名字、路径、文件名，也不许拿它的决策号、实验号当示例。
  使用者名单登记在 `I18N` 的 `consumers=`。按这一条回扫了三语：规则里指名的 3 处改写成不指名的说法，
  拿下游决策号当示例的 5 处换成「编号（简称）」这样的形态，skill 正文的 description 里的项目名换成「本项目」。

脚本（`scripts/`）：
- `doc-lint.sh` 的自指词表按文件类型分成两套。0.0.54 把 kb 那套原样用在规范文本上，
  在 singlefs 的 `.claude/agents/` 与 `.claude/rules/` 上误判 5 处（「这个实验的每个量」
  「这条决策管什么、不管什么」——那是工作对象，不是文档位置）。
- `doc-lint.sh` 的上下文指代补两格：「见上方」「见下方」与光秃的「下一节」。
  这两格原先只有 singlefs 的本地阶段 `20-kb-shape.sh` 判，上游漏着。
- **时间指代检查收归上游**：原是 singlefs 的本地阶段 `.claude/gate.d/25-kb-deictic.sh`，
  判据通用（管的是文档怎么写，不依赖文件系统），挪进 `doc-lint.sh` 的 D 段，只对 `kb/*.md`。
  左边界排掉「样本轮」这类构词——在 singlefs 的门禁样本上实测撞到一处。
- `rules-lint.sh` 新增第八条判据：规则正文出现使用者项目的名字就判红。名单从**被扫那个仓**的 `I18N`
  读 `consumers=`，本包名（`family=`）先整串挖掉——上游脚本不写死下游的名字；项目根没有 `I18N`，
  所以项目扫自己的规则时这一条无对象可判，成功行里如实报出来。
  新样本 `fixtures/rules-lint/consumer`（红）与 `consumerok`（绿：包名里含着使用者的名字，不算）。
- 新样本 `fixtures/doc-lint/kbround`（红：三处「本轮」锚不到日期）与 `kbroundok`
  （绿：标题带日期、同行带日期、「下一轮」「本次」都放行）。
  `selfok` 样本那行补了日期锚——它测的是「本工程 / 本轮 / 本机」不算自指，新检查会判它。

怎么确认这三条会红：新检查在 singlefs 的 443 份文件上跑过，指代类的红全部消失、零假红；
时间指代那条与它的前身 `25-kb-deictic.sh` 在同一批 kb 上对拍，差异只剩那个脚本自己的红样本。
自检 371 个用例全过。

## 0.0.54 — 2026-09-21

**证据的冻结只管本轮；没铺满全仓的改动要逐份登记；规范文本的正文不许指位置。**

规则（`rules/`）：
- `evidence-discipline.md`「原样保存的证据不许事后改」之下新增三段：冻结只在本轮内有效，
  这一轮提交之后由下一次提交删掉上一次留下的那批，本次的留存、本次的验证照旧做得了，
  要查删掉的去版本库历史里找；旧证据是参考不是依据，对早先的结论有疑问就重新验证、不翻旧证据，
  要推翻按推论纪律重走一轮；正文引产物的检查按「这次改动」判、不按全仓判。
- `show-me-test.md` 新增一节「一条改动不同步铺满全仓时，排除的每一份都要登记」：
  规范、操作、改动只铺一部分文件时，没铺到的逐条登记进排除表、`#` 后写为什么，
  **没有排除表就意味着全仓都要改**；判据是「改了这句话就成假的，或者改了某道闸就失效」；
  排除表指向不存在的路径判红，且要能被一条命令读。

- `rules-discipline.md` 新增第 7 条「正文不许用位置指代，也不许自称」：射程是 `rules/*.md`、`CLAUDE.md`、
  `agents/*.md`、`skills/*/SKILL.md`，判据与 `kb/*.md` 同一套，逐词射程以 `kb-discipline.md` 第 1 条为准；
  位置写成名字——小节写成它的标题，表写成它判的那件事，别处的事实链到它所在的文件；
  带 `<!-- doc-lint:rule-definition -->` 牌的规则文件，只有反引号与「」里的举例不判，正文照判。
- `show-me-test.md` 末句由「门禁的质量就是这个项目的上限」改为
  「门禁有多强，这个项目的下限就有多高」：同一篇里推论第 3 条写的是「门禁是下限，不是上限」，
  末句又拿同一个词指另一个量（门禁质量决定项目保证得了什么）。英文那份最直白：
  `a floor, not a ceiling` 对上 `this project's ceiling`。
- 三语规则按第 7 条回扫：`CLAUDE.md`、`command-safety.md`、`engineering-philosophy.md`、
  `evidence-discipline.md`、`kb-discipline.md`、`machine-first.md`、`show-me-test.md`、`sop-first.md`、
  `writing-discipline.md`、`skills/gate/SKILL.md` 里的「上一节」「下面那张表」「上面第一句」「同上」
  全部换成名字。门禁词表够不着的形态（「第二句」「上一段」「这张表」「这份规则」）一并人工改掉。

脚本（`scripts/`）：
- `naming-lint.sh` 的缩写词表删掉 `sb superblock`：缩写是为它对应的那个概念设的，概念没了就删行，
  不改指到别的全称——那等于声称这个缩写是别的词的缩写。
- `doc-lint.sh` 的指代检查（上下文指代、自指称呼）射程从 `kb/*.md` 扩到规范文本：
  `rules/*.md`、`CLAUDE.md`、`agents/*.md`、`skills/*/SKILL.md`。扫的正文换成挖掉举例的那一份，
  列举指代词的那几张表不会自己判自己；失败信息按文件类型分成「kb 正文」与「规范正文」。
  新增样本 `fixtures/doc-lint/rulesref`（红：`rules/` 与 `CLAUDE.md` 共 6 处位置指代都要报出来）
  与 `rulesrefok`（绿：带牌的规则文件里，反引号与「」中的举例不判）。

三语一致（`I18N`）：
- 日文 `show-me-test.md` 补回中英都有而它缺掉的那一段（证据对所有人是同一把尺子，提交的人自己就能先量一遍）。
- 英文与日文 `CLAUDE.md` 的接法表补上 agents 那一行——中文有，那两份一直缺。

## 0.0.53 — 2026-09-20

**规则文件只写怎么做：立第四类文档的纪律、立会红的检查、把三语规则里的历史与原因清出去。**

规则（`rules/`）：
- 新增 `rules-discipline.md`：管 `rules/*.md` 与项目的 `.claude/rules/*.md`。正文只写四样（怎么做、做什么不做什么、推荐怎么做、什么规则在哪里）；判据留下、论证搬走；搬出正文的实测、论证与定案记述直接删掉，不另立落点——共享规则的历史照旧进 `CHANGELOG.md`，一版一节；指向历史的链接要带劝阻句「除非要查来历，别读它」，一字不许省；规则文件不留历史节。
- `writing-discipline.md` 的三类文档表第三行改指向它；`design-doc-discipline.md` 里「`CLAUDE.md` 与 `rules/*.md` 不留历史节」那句的权威记录搬进新规则。
- 全部 14 份规则、`CLAUDE.md`、`agents/INDEX.md`、`skills/crash-test` 与 `skills/decide` 按新规则回扫：实测、论证小节、定案日期、门禁判别力的经过从正文删掉，正文只留怎么做。三语章节结构逐份对齐。

门禁（`scripts/`，三仓同一份）：
- 新增 `rules-lint.sh`：判七条——记录小节、论证小节、带日期的行、解释性段落、解释性半句、词法说明、没带劝阻句的历史链接。豁免四种：「」里的日期、反引号里的阈值日期、表格行（不判后三条）、排除清单登记的文件。判据的词表是中文的，别的语言仓显式报未实现（退出码 77），不假装通过。
- `gate.sh` 两个阶段：「规则纪律」扫本包的 `rules/`，「规则纪律（项目本地）」扫项目的 `.claude/rules/`。两个阶段都把 `CLAUDE.md`、`agents/*.md`、`skills/*/SKILL.md` 一起扫——它们和规则一样是照着执行的。项目不需要自己在 `.claude/gate.d/` 里接。
- `selftest.sh`：新增 15 个 rules-lint 判别力样本（每个红样本只犯一处，绿样本踩在四种豁免的边界上）；`gate.sh` 的桩与 want 补上新阶段。

## 0.0.52 — 2026-09-19

**按模式找进程的禁令扩到会话里手敲的命令；新增按进程号办事的 `scripts/proc.py`；一个脚本里的检测项能并行就并行，而「光秃的 `wait` 吞掉失败」做成会红的检查；shell-lint 的 S1 修两处假红。**

门禁（`scripts/`，三仓同一份）：
- `pkill -f` / `killall` / `pgrep -f` 的判据从 shell-lint 挪进 `lib.sh`（`PATTERN_KILL_RE`、`PATTERN_PGREP_RE`），只留一处定义；展开后与原来的 S2、S3 逐字节相同。
- 新增 Claude Code 的 PreToolUse 钩子 `scripts/claude-hooks/pattern-process-guard.sh`：拿同一份判据判会话里手敲的命令，只认命令位置；喂给非 shell 命令的 heredoc 正文不判，喂给 shell 的 heredoc、`-c` 与 `<<<` 的字符串照判；命中退出 2，并给出按进程号办事的写法。样本 19 个（`fixtures/pattern-process-guard/`），每个都用一种针对它的改坏方式证明过会判错。管不到的形态写在它的文件头：前缀不在命令位置表里的（`timeout 5 …`、`nohup …`、`ssh host '…'`）漏判，引号里恰好跟在 `( | ; !` 后面的误拒。
- 新增 `scripts/proc.py`：`find`（按可执行文件名逐字找，不列发出命令的那一支进程）、`wait`（按进程号等，超时必给）、`stop`（先 TERM 后 KILL，拒绝停自己与祖先），带 `--selftest` 与三个破坏开关；selftest 加四例。自检里 sleep 的参数带上进程号：写死成一个数时，三个语言仓并行跑 selftest 会互相看到对方起的进程。
- shell-lint 的 S1（子 shell 里的赋值传不回父进程）修两处假红：定义与收尾写在同一行的函数，往下找收尾会拿下一个函数行首的 `}` 当收尾、把中间的顶层赋值算进它的函数体（singlefs 研究脚本 14 处假红全是这个形态），现在按那一行判；写在别的函数体里、缩进着的直接调用认不出，现在行首的缩进也算命令位置。样本 onelinefunc（绿）、onelinebody（红）、indentcall（绿）。
- shell-lint 新增 S6：命令位置上不带参数的 `wait` 判红。它的退出码恒为 0，并行跑的检测项红了几个父进程也看不见——一道并行化之后再也红不了的门禁，比串行的慢门禁危险得多。退出码确实在别处收了的，在那一行写 `# shell-lint:exit-collected <怎么收的>` 放行，理由不许省（只写标记不写理由的另判一种红）。样本 parallelwait（红，两处各一种形态）、good 里加一段带标记的正确并行写法（绿）；三个变异各自翻得动它瞄准的那一处。
- selftest 的六批样本用例（doc-lint、gate-lint、shell-lint、pattern-process-guard、changelog-lint、naming-lint）改成并行跑：派活时每项把退出码写进自己的 `.rc` 文件，回收按派活顺序逐个判，判定一个字都不并行。派出去多少项就要收回来多少项，`.rc` 不在就判红。并行前后 350 例判定逐例相同，这一段 24.8 秒 → 21.4 秒、CPU 66% → 105%。写这段时实测撞上一次：子 shell 里 `set -e` 开着，样本一判红就在那一行退出、`.rc` 一个字都不写，119 例全体缺退出码文件——退出码改在 `if` 里取才修好。
- doc-lint 的古风腔词表修一处假红：`是故` 撞上「是故意的」，改成 `是故[^意]`；样本 stylefalse 守着这条排除与另外两条（「不进行」「使得到」）。
- selftest 用例 323 → 351。

规则：
- command-safety：「`pkill -f` / `killall` 一律禁用」一节补上 `proc.py stop`、`find`、`wait` 的写法；「手敲的命令行它管不到」改成由钩子在执行前拒绝，项目在 `.claude/settings.json` 注册一次（给出注册片段），没注册的会话里仍只靠这一条文字。
- command-safety 新增两节：「一个脚本里的检测项，能并行就并行」（判据、三种不并行的情形、并行度按 `nproc` 取；门禁一慢就没人在本地跑，`sop-first.md` 要的「本地能跑且与远端同判」当场失效），「并行不许把失败吃掉」（四种写法各自收不收得到退出码的实测表、输出不许直接往 stdout 写、派出去多少收回来多少、改成并行之后要重新证明它红得出来）。开头「五条会红的检查」改成六条。

## 0.0.51 — 2026-09-19

**kb 的指代检查补上光秃的方位形态；2026-09-17、09-18 在 singlefs 上的几条实测教训写进规则；现状句一律不带日期。**

门禁（`scripts/`，三仓同一份）：
- doc-lint 的上下文指代补上不带「见」的光秃形态（「上述」「下文」「下表」「以下是」「逐条如下：」「上面三条」等）。
  判据是在 singlefs 的 357 份 kb 上量出来的：旧判据之外新命中 103 处，逐条看过全是真指代；
  「上面 / 下面」只认指文档位置的形态，「前面 / 后面」「上方 / 下方」不查。样本 dirref（红）、dirrefok（绿）。
- 上下文指代与自称两条判据先单独编一次 grep，编不过当场红：那条 grep 外面套着 `|| true`，编不过（退 2）与「没命中」长得一样，
  写圈码区间时整条检查对每份 kb 静默判绿。selftest 新例「判据编不过要当场红」，用例 320 → 323。
- 消费侧：用这一版的 doc-lint 扫 singlefs，有两处真指代会红（`.claude/kb/experiments/154-…` 第 8 行「下文 H5…」、
  `.claude/kb/milestone/02-second-txn.md` 第 266 行「下面的数」「下面引的六家」），由 singlefs 改。

规则：
- kb-discipline：第 1 条补上光秃形态与「上面 / 下面」的门禁射程；第 8 条下新增「带日期的现状快照也是历史，会停在那一天」：
  现状句不带日期，已有的删掉日期、保留事实。第 2 条随之改成「日期只跟着事件走」，
  verify-before-claiming「落实」里「留着旧的至少还带着日期」一句随之改写——三处原来互相冲突，按用户定的「现状句坚持不带日期」调和。
- evidence-discipline：「独立计数只对上了总数，印证不了拆法」；「回扫要按旧说法搜，不能只按新名字搜」。
- test-discipline：新节「分段计时在被测进程里计，不在转发输出的循环里计」「实验要写清为哪个决定而量、量到哪算够」；
  「阳性对照的答案，不能放在被测的那一方读得到的地方」；「门禁管哪一半」的全靠人清单补上这三条。
- show-me-test：「射程只到 `.claude/gate.d/`」，项目别处的研究脚本与 hook 要另接本地阶段，交给 gate-lint 与 shell-lint 两个 lint
  （singlefs 的研究脚本：gate-lint 84 处、shell-lint 18 处）；推论第 5 条「交回的清单能被机器核全，不等于判对了」。
- command-safety：新节「起了后台任务和子 agent，就要定时复检，不强制结束」。只报告不处置的是检出卡住与空转的工具，
  拒绝某一种危险写法的钩子不在此列（原句读宽了与 session-wrapup 第 4 条相冲）。
- session-wrapup：「不写进会话私有的记忆」。

## 0.0.50 — 2026-09-16

**一轮全面审核：`--staged` 这条路上三个真 bug、doc-lint 对规则本体整篇免检、一批 0.0.48 之后的残留，一起修掉。**

门禁（`scripts/`，三仓同一份）：
- `gate.sh --staged` 的握手变量 `GATE_STAGED_FROM` 漏进里层起的子进程：selftest 嵌套跑的 gate.sh 拿它当自己的项目根去找兄弟目录，
  「上游比副本旧」「副本落后上游」两例反红——singlefs 在 0.0.49 上跑 `--staged` 必红。用户指定的 `GATE_BASE` 同样漏进 selftest，
  show-me-test 两例退 3。现在 gate.sh 读完 `GATE_STAGED_FROM` 就 `unset`，selftest 起子进程一律 `env -u` 掉这两样。
- `--staged` 在 SOP 仓自身上跑不了：里层用源仓的脚本、ROOT 却是临时树，被当成消费项目报「缺版本戳」判红，
  只在 SOP 仓跑的三个阶段还静默不跑。现在源仓就是本包时跑临时树里那份 gate.sh，i18n-sync 从源仓的父目录找兄弟语言仓。
- `--staged` 的 diff 基准比直接跑窄一档：临时树是 detached HEAD，`@{upstream}` 解析不到，落到 HEAD~1；
  「分两次提交就绕过去」那条口子在这边开着（实测：直接跑 origin/master，`--staged` HEAD~1）。现在基准在源仓上算好再传进去。
- shell-lint 的 S3 命中 `pgrep -f` 后还要同一行含 `xargs|kill|until|while|if` 子串才红：`pids=$(pgrep -f X)` 下一行 `kill $pids`、
  `while` 与 `pgrep -f` 分两行写都全绿，`pgrep -f notify` 却因含子串 if 被判成等待循环。现在命令位置上出现就红，配样本 `pgrepsplit`。
- 「缺版本戳」记 FAIL 却用 `warn` 打、没有出路，gate-lint 只认 bad / die / ✗，看不见它。改成 bad + howto。
- doc-lint 的 `rule-definition` 牌此前整篇免检：往 rules/ 里塞翻译腔、「原先是 X」，doc-lint 全绿，同一句放进 README 当场红。
  现在正文照查，只把反引号与「」里举的例子在比对词表前挖掉；14 篇规则和 CLAUDE.md 从「跳过」变成「检查」（检查 14 → 29）。
  样本 rulesprose / ruleshiststate（红）、rulesexample（绿）。
- doc-lint 排除「装进项目的副本」用的是通配 `*/singlefs-ai-sop/*` 加「ROOT 在包里就不排除」的例外，扫描范围随包所在的路径变：
  同一个样本 projok 在 zh 仓里「检查 1」、在 singlefs 的副本里「检查 2」，同步过去 selftest 当场红一例。
  改成相对 ROOT 的 `$ROOT/.claude/<family>/*`；新用例把脚本拷到路径里带 `/singlefs-ai-sop/` 的地方再跑同一个样本。
- **`--staged` 经项目包装脚本调用时被静默吃掉**：包装把项目根放 `$1`、用户参数接在后面，而 gate.sh 写死「`$1 == --staged`」，
  于是规则与 skill 里推荐的 `bash .claude/scripts/gate.sh --staged` 根本没进那个分支，门禁照常跑工作区、一声不响。
  现在参数顺序不限，认不出的参数直接拒绝。
- **heredoc 识别把三种不是 heredoc 的写法当成开头**（`<<<` here-string、注释里的 `# … <<PY`、`$((1<<SHIFT))`），
  其后整个文件不再检查——越大的脚本越容易中。定界符判据收进 `lib.sh` 的 `HEREDOC_RE` 一处（同 `CMD_POS` 的先例），注释行在判之前跳过。
- **`… | grep -q` 在管道末端**：grep 找到就退出，上游拿 SIGPIPE，`pipefail` 下整条管道退 141、判据当假。
  文件大过管道缓冲（64 KiB）就静默不判了（实测：同一份没报计数的脚本 4 行判红、338 KB 变绿；带测试的 108 KB 新文件被判没带测试）。
  gate-lint 的 G3、show-me-test 的两处、doc-lint 的编号定义比对都改成 `grep -c`。
- **gate-ok 记的是跑完时的 HEAD**：另一个会话在这一轮跑的过程中提交，那个从没验过的提交被一并盖章，此后永远落在 diff 窗口外。
  改成记开跑时的 HEAD；`GATE_BASE` 被显式指定（`--staged` 的里层也是）时不记。
- **diff 基准取 `@{upstream}` 的 tip 而不是 merge-base**：fetch 了没 merge 时，上游 tip 上有本地没有的提交，
  于是工作区干净也被判「改了 crates 代码但没有任何测试改动」。假红会把人逼去绕门禁。
- **`GATE_BASE` 不校验**：写错一个字母（`orgin/master`），`changed_files` 按「空仓」处理、只看未跟踪文件，
  show-me-test 报「无对象可判」、门禁绿、gate-ok 还往前推。现在解析不到就拒绝并给出路。
- **判「被门禁的是不是 SOP 仓自身」比的是 `pwd`**：经符号链接跑就判成消费项目，报「缺版本戳」判红，
  只在 SOP 仓跑的三个阶段还静默不跑。改成 `pwd -P`。
- **项目里单跑 gate-lint / shell-lint 会报副本里的样本**：副本带着一整套故意写坏的样本，被当成项目自己的违规。
  两个 lint 都排除 `$ROOT/.claude/<family>/`（与 doc-lint 同一形态）。
- **kb 的「## 历史版本」标题行尾多一个空格，整条判据落空**：正文扫描不在历史节停机，还报「必须有历史节收尾」。改成去掉行尾空白再比。
- **`x="$(sed -n … I18N)"` 在 I18N 不在时退 2**，`set -e` 当场把脚本带走、零输出（gate.sh、gate-lint、shell-lint、doc-lint 两处、push-all 共六处；第四轮又查出两处）。
- **pre-push 不看要推的是哪个 ref**：推特性分支、tag，甚至 `git push --dry-run`，都会把另外两个语言仓**真的**推出去。
  现在只有推 master 才触发；`CLAUDE.md` 写明了它的射程与 `--dry-run` 这个拦不住的坑。
- **install.sh 铺下去的文件是 0600**（`mktemp` 的权限被 `mv` 原样保留），改成 644。
- `env.sh` 补上门禁自己依赖却一项都没查的工具：gawk、sha256sum、timeout，以及 git ≥ 2.28、bash ≥ 4.3、`sort -V`。
  `manifest.sh` 的排序钉成 `LC_ALL=C`；selftest 隔离用户的全局 / 系统 git 配置。

第三轮（前两轮报告里剩下的项，一并并入）：
- **shell-lint 的 S5 只认一种拼法**：`rm -rf "$d"/x`、`rm -rf -- "$d/x"`、一行里第二个参数没守卫，此前全绿。改成两步判：先挑出 `rm -r`，再逐个参数找没守卫的变量路径。
- **从 git 钩子里跑 `--staged` 会失败**：钩子里 git 设的 GIT_DIR 是相对路径，gate.sh 换了工作目录之后它指错地方，worktree 建不起来，而出路写的是「先跑 git worktree prune」。开头清掉这一组环境变量；建不起来时把 git 的原话打出来，出路改成 `worktree remove --force`。
- **`--staged` 的清理只留 EXIT 一处**：中途任何一条路径退出都带走临时 worktree。
- **「规范版本不一致」那条拒绝一出口就是 unbound variable**：族名定义在几十行之后。挪到用它之前；它的出路也不再叫人在没有 .git 的副本上跑 git log。
- **本地阶段各按各的口径取 diff 基准**：gate.sh 算一次，以 `GATE_DIFF_BASE` 导给每个阶段。
- **「无对象可判」与「判过了」分开**：naming-lint 没有 .rs 时退 3、记「本次未跑」；doc-lint 加 `--not-impl`，没有词表的语言那几条检查进汇总的未实现清单，不再记 PASS。
- **gate-lint 也扫 .py**，只跑「直接打印的 ✗ 要有出路」那一条（singlefs 的 lib-*.py 里 13 处此前一处没查）。
- **doc-lint 两条「已废弃」模式共用一句消息**，删掉任一条样本照绿；拆开，各配样本。
- **install.sh 会把版本戳往下写**：副本比戳旧时照写，降级随提交传给所有人。现在拒绝。包装脚本在副本不在时说清怎么办，不再只有 bash 的「No such file」。
- **i18n-sync 三处只认 `.git` 目录**，在 worktree 上做译文同步会被拒。这一版的发布就是在 worktree 上做的，三处都实测过。
- **日期不许是编的**：三份样本与一处 skill 示例写着 2026-01-01，比本仓第一个提交早大半年，门禁一直是绿的。全部改成真实日期：样本用它自己的创建日，skill 示例改用 `date +%F`。doc-lint 查历史条目与「实测（日期）」，changelog-lint 查版本节日期，selftest 查样本里的日期。下界是被查项目自己的第一个提交往前宽限 7 天（只在它本身是 git 仓顶层、又不是浅克隆时问 git，不往上找外层仓），拿不到就用本包的起点 2026-08-26；上界是最晚的时区（UTC+14）的今天。两端为什么这么定，见第四轮。
- gate.sh 的判决分支补用例（本地阶段交给两个 lint、Show me test 退 3、跑的不是副本、有 .rs 没 Cargo.toml、`--staged` 拷副本），此前把它们改成记 PASS，自检一例都不红；bump.sh 与 i18n-sync `--stamp` 的拒绝分支此前零覆盖，补上。
- lib.sh 删掉没人调用的 `added_lines`。

第四轮（三个模型分正推、反推、校验审核这一版，审了两轮，查出的问题一并修掉）：
- **日期检查把真日期判成不可能**。上界取本机时钟的日期，而本机时钟是 UTC：东京 00:00–09:00 写下的当天日期被判「晚于今天」，
  singlefs 的 194 个提交里有 8 个在这个时段写下了晚于提交时 UTC 日期的历史条目。下界卡死在第一个提交，而 git init 之前做的工作会带着当时的日期进第一个提交：
  singlefs 的初版提交里就有 5 条前一天的历史条目，按移交前的 0.0.50 跑，它的门禁在这 5 处是红的（审核实测）。
  现在上界按最晚的时区算，下界往前宽限 7 天（实测只早一天），2026-01-01 这种照样拦得住。4 个用例钉住两端，时钟用假的 `date` 钉死。
- **点名退役包装的机制随 QEMU 一起删掉了**，而同一版就出现了新的退役包装：singlefs 的 `.claude/scripts/lkmm.sh` 转发到已删的脚本，
  install.sh 照常刷戳，跑它得到的出路是「副本没装」。机制放回来，改成通用的，见下面移交那一节。
- **未实现清单不再提准入标准**：两个 QEMU 键删掉之后，项目一个最终判据的阶段都没接，汇总里也一字不提。换成不点名装置的「最终判据」，见下。
- **I18N 不在时零输出还剩两处**：doc-lint 读 `this=`、manifest 读 `this=` 与 `reference=`。补上 `|| true`，各配一例。
- **selftest 搭译本样本时把盖章的输出丢进 `/dev/null`**：盖章与回读的形态一对不上，lib.sh 的 `set -e` 把整个自检在第 245 例带走，
  后面 58 例一个没跑，只剩退出码 1。现在失败时打出原话再停。
- **误删了与虚机无关的内容，放回去**：`command-safety.md` 的「测试镜像一律放临时目录」「破坏性操作先看清楚再动」两节，以及表里的 `mkfs`、`dd`、`lsblk`。
  崩溃点重放一样要镜像、要 mkfs，singlefs 的代码与脚本也在按标题引「测试镜像一律放临时目录」。`env.sh` 的 dmsetup 查的是崩溃点重放的块层写记录，也放回去。
- 文字：`show-me-test.md` 收进来的「跳过清单」一段写成了 gate-lint 已经在查 `noskip`，实际没有这条检查，改成写明还没做成；
  doc-lint 文件头注释还说 rule-definition 整篇跳过；pre-push 注释说 `--dry-run` 的坑写在 README，实际在 `CLAUDE.md`；
  `test-discipline.md` 两处「不可推翻」上一轮只改了一处；日期那条写的「五份样本」实为三份，fence 样本里写着 2026-01-01 的那一处改成它的创建日；
  env.sh 那句「sort 不认 -V」的例子改成可复核的写法（0.0.9 → 0.0.10 会被判成降级，审核实测）。
- 第二轮审核接着查出：
  - **机器上的 date 不认 `-d` 时，日期下界静默消失**，2026-01-01 照样放行：日期检查是在 `if` 条件里调的，`set -e` 不管。
    doc-lint 与 changelog-lint 开头先试一次 `date -d`，不行就停；env.sh 也查这一项。
  - **浅克隆里「第一个提交」是截断处**，拿它当下界，项目越老误判越多。浅克隆时不问 git，退到本包的起点。
  - **en / ja 仓的「Measured (日期」「実測（日期」一条都没查**：只认中文的「实测（」，而没查的这一半也没列进未实现清单。三种写法都认了。
  - **退役包装只认现行形态**：0.0.49 以前铺的三行包装认不出，照常刷戳。两种形态都认；项目照模板给还在的共享脚本加的包装不算退役。
  - **宽限 30 天放过的编造日期太多**：实测只早一天，收到 7 天。
  - **selftest 没有一例管「工作区指纹不碰真索引」**：把指纹改成直接在真索引上 `git add -A`，算出来的树逐字节相同，原有用例一例不红，
    而使用者每跑一次门禁，没暂存的改动就被悄悄暂存。补一例，直接比调用前后的 `git status`。
  - 文字：并进来的「连词写成连词」一节要求不用 `⇒`，而这一版新写的规则行里就有 7 处 `⇒`，改成连词，并写明门禁不查、旧文还没回扫；
    `show-me-test.md` 的「跳过清单」那句不再写一个没实现的豁免语法；「最终判据」写明先把准入标准写进项目 kb，只做到一部分的阶段不写这个键；
    三处把模型对拍也说成要录制流的句子改正；`session-wrapup.md` 那条实测写明撞的是不带路径提交那一种；
    gate skill 的阶段表补上「工作区跑的过程中没变」；gate.sh 叠在一起的两个节标题分开；doc-lint 与 changelog-lint 几处注释跟上宽限。
- 会红的证据：日期上界、宽限、不往上找外层仓、退役包装、照模板包还在的共享脚本不算退役、两处 I18N、最终判据，第一轮审出的这 8 处修复，
  加上第二轮的 `date -d`、浅克隆、英日实测写法、旧形态包装、宽限 7 天、指纹不碰真索引 6 处，逐一改回旧写法，每一处都让针对它的用例变红。
  盖章失败时打原话那一处没有专门的用例：是把盖章回读改坏，看自检停在第一次搭样本处、打出原话来验的。

另一个会话同一时段的改动，一并收进这一版：
- **门禁跑的过程中工作区变了要判红**：gate.sh 开跑与收尾各记一次工作区指纹（跟踪的文件加没被忽略的未跟踪文件，用拷出来的临时索引算，不碰真索引），
  对不上就判红，出路是等改动停下再跑或者用 `--staged`。selftest 两例：中途改文件要红，中途只暂存不算变；
  「gate-ok 记开跑时的 HEAD」那一例改成跑之前就写好内容，跑的过程中只让 HEAD 动。
- `show-me-test.md` 两段：报了查了多少还不够，没查的也要逐个列出、清单现算；成功行里报的数也要有样本钉住。
- `evidence-discipline.md` 两段：进结论的每个数先问是量的还是拍的；撤回时扫出来的清单不能一把全替换，先分清说的是现状还是那一次的事。
- `writing-discipline.md` 一节：连词写成连词，名词串拆回句子。
- `session-wrapup.md` 两条：不带 `--staged` 跑时工作区变了会判红；「只提交这些路径」不等于 `git commit -- <路径>`。

selftest 268 → 320 例：三轮修复补了 58 例，第四轮补了 12 例，另一个会话的改动带进 2 例，移交 QEMU 与 herd7 删掉 20 例（见下）。会红的证据：三轮的修复逐一改回旧写法，每一处都让针对它的用例变红。
其中四条用例第一版是假的，变异之后一声不吭：大文件样本的填充行写成了注释、`GIT_DIR` 写成了绝对路径、die 之前另外手工清了一次、本地阶段自己判红盖住了 lint 的判定。另有两次变异把 case 语句改坏了语法，重做成整行替换才算数。都改到会红为止。

规则与文档（各语言一起改）：
- `command-safety.md`：会红的检查是五条不是四条，补上 `pgrep -f`；S3 的描述改成与脚本一致（命令位置上一律红）；一处「基于」。
- `sop-first.md`：拒绝形态「两种」→ 三种；「17 处 die 全都免检」「此前全部免检」两句历史叙述删掉或改成实测记录。
- `show-me-test.md`：本地阶段那句「此前它不在任何 lint 的扫描里」改成实测记录。
- `test-discipline.md`：两处「不可推翻」改成与节标题一致的「不可证伪」；「本节主结论」改成点名。
- `verify-before-claiming.md`：节标题「它定了没，和它到底怎么定义的，是两个问题」去掉内层引号，与两处引用一致。
- `kb-discipline.md`：写明「本文件」门禁不查，靠人。`design-doc-discipline.md`：doc-lint 只扫 `.md`，代码注释那一条靠 review。
- `engineering-philosophy.md`：howto 要求在 `sop-first.md` 不在 `show-me-test.md`；判据句改成引用 `machine-first.md` 的原话。
  `machine-first.md`：与 `engineering-philosophy.md` 逐字重复的那段缩成一句加引用。
- `code-discipline.md`：三处处置标签（「废弃这条理由」「留下，而且更硬」「交给类型」）归到声明的六种里。
- `writing-discipline.md`：门禁管哪一半补上规则本体也查、只豁免举例。
- skills：`gate` 补 `--staged` 用法、门禁自检与 shell 纪律的失败原因列全、en / ja 副本下规则清单不适用、rule-definition 新语义；
  `crash-test` 的 gate-covers 键补上「命名纪律（shell）」；`decide` 的「本工程」→「本项目」。
- templates：kb 三篇指向规则的相对路径改成从 `.claude/kb/` 能解析的 `../singlefs-ai-sop/rules/…`；项目模板的 shell-lint 注释列全。
- README：「克隆」→「副本」；三关那段「由 gate-lint 强制」与「靠人判断」两句打架，改成门禁只管第 3 关的形式。
- en / ja：顺带修 0.0.48 / 0.0.49 译文里的用词不一（英文 remedy 同时译「出路」「改法」，日文「写死的 pid」「虚机」各两种写法）。
- 第三轮：`test-discipline.md`、`verify-before-claiming.md` 补「门禁管哪一半」，写明哪些做成了检查、哪些全靠人；`command-safety.md` 补「进程边界上的三种静默失效」；`code-discipline.md` 写明 shell 命名纪律对现有脚本还没回扫过；`sop-first.md` 去掉可数声明；英日两仓「门禁管哪一半」各有两种译法，统一成一种。

QEMU 与 herd7 整个交给 singlefs。这两样只有 singlefs 在用，怎么测、怎么验、接不接进门禁都由它自己定，本包不再测也不再验：
- 删掉 `scripts/lkmm.sh`、`scripts/fetch-deps.sh`、`scripts/fixtures/lkmm/`、`templates/litmus/`。门禁没有 LKMM 阶段了。
- 未实现清单去掉「QEMU 真实负载」「QEMU 崩溃注入」两个键，换成不点名装置的「最终判据」：准入标准由项目定，
  项目的阶段做到了、写了 `# gate-covers: 最终判据`、这一轮跑过且通过，这一项才换成「由谁覆盖」。
- `install.sh` 不再铺 `.claude/scripts/lkmm.sh`，不再往项目根播 `litmus/`。点名退役包装改成通用的：`.claude/scripts/` 里与包装模板（现行或 0.0.49 以前的形态）一字不差、
  它转发的共享脚本这一版里又没有的，一律点名并挡住版本戳，不再只认写死的 `qemu.sh`。包装全文只写在 `wrapper_text` 一处，铺新包装与认退役包装比的是同一份文本。
- `env.sh` 不再查 qemu-system-x86_64、fio 与 `/dev/kvm`。
- `i18n-sync.sh` 去掉 `.litmus` 的溯源标记形态，`install.sh` 剥标记时也不再认它；`manifest.sh` 的译文清单与覆盖率检查不再收 `.litmus`；
  `show-me-test.sh` 的出路删掉并发与内存序那两行。
- 规则：`show-me-test.md` 的「最终判据是 QEMU/KVM 压测」改成「最终判据由项目定」。`machine-first.md` 前提二不再点名 herd7 / LKMM，
  写明工具、判别力与绑定代码由项目自己定，依据指向 singlefs 的 kb；表里两种「模型」分开写，被穷举的那个叫「形式模型」。
  `command-safety.md` 删掉「QEMU 虚机必须把 pid 写进文件」一节；等进程结束那句的「虚机之类」改成不是自己起的进程；
  结果抓取那句的「BIOS 转义序列、内核日志、串口噪声」改成不点名的写法；子 shell 赋值的实测记录不再点名 QEMU harness。
  `test-discipline.md`、`code-discipline.md`、`sop-first.md` 跟着改。
- skills：`crash-test` 删掉 LKMM、QEMU 两节，gate-covers 的键是模型对拍、崩溃点重放、最终判据、命名纪律（shell）；`gate` 删掉 LKMM 那一行。
  项目模板、README 跟着改；GLOSSARY 的「对照组」原先按 litmus 定义，改成与 `test-discipline.md` 一致的属概念：阳性对照或真实基线。
- selftest 删掉 lkmm 样本与 litmus 溯源标记两组，共 20 例；退役包装那 3 例改成拿 lkmm.sh 造。shell-lint 样本里 `stop_vm`、`HAS_KVM`、`KERNEL_PATH` 这类名字换成中性的。
- 删掉之前的原文放在 singlefs 的 `.claude/handover/qemu-herd7/`。
- **这一版不抬版本号，门禁不会提示规矩变了**：singlefs 的版本戳本来就是 0.0.50，「规范版本」「副本与上游同版本」两个阶段照样绿，同步全靠人。
  同步时 install.sh 会拦下两处：`.claude/install-owned` 里两行 litmus（本包不铺这两个路径了）、`.claude/scripts/lkmm.sh` 包装（转发目标已删）；
  前一处先拦，改完再跑才看得到后一处。门禁会拦下一处：`gate.d/55` 头部的 `# gate-covers: QEMU 真实负载`，这个键不在清单里了。
  按 55 号头部写的，它跑真实负载加两个必须判红的对照，没有崩溃注入，所以这一行该删掉；准入标准写进 kb、阶段做全了，再写 `最终判据`。
  `litmus/` 从此没有共享阶段判，要继续判，就把移交过去的 `lkmm.sh` 接成项目自己的阶段。其余不会红、但同步后说的不再是真话的地方，列在移交目录的 README 里。

没动的：`evidence-discipline.md` 里「查出五处……」括号只数得出四处，原始记录在 singlefs，这里核不了；GLOSSARY 里七个全仓未用的术语，待核；
changelog-lint 与 doc-lint 的样本里还有一批日期早于样本入库那天（例如 2026-09-10 入库的样本写 2026-09-01），都在上下界之内。
它们是样本里虚构的版本节与历史条目，不是 2026-01-01 那种占位日期，这一版没改，改不改待定。

另外两项有意没做。`evidence-discipline.md` 的「门禁管哪一半」没补：这一版收进了另一个会话对那一篇的两段改动，补这一节要再走一轮审核。规则里的案例段瘦身与重复判据归并没做：要删的是证据，拿不准就留着。

## 0.0.49 — 2026-09-14

**0.0.48 收尾时查出的四处门禁缺口，一起修掉。**

- `gate.sh --staged` 判红时漏下临时 worktree：外层写成「里层; rc=$?」，而 lib.sh 开着 `set -e`，里层一红外层就当场退出，
  清理走不到——判红正是最要看结果的时候。实测：新仓里里层通过时 worktree 登记 1 → 1 个，判红时 1 → 2 个。现在退出码在 `if` 里取。
- `project_root` 只认 `.git` 目录，而 git worktree 里的 `.git` 是文件；九个脚本都写成 `${1:-$(project_root)}`，
  于是在 worktree 里不带参数跑，一路找到 `/`，在 `set -e` 下零输出退 1。现在 `.git` 是文件也认，真找不到时报出来并给出路。
- 「副本与上游同版本」在副本比上游新时也报「副本落后上游」，出路给反了（去重拷副本，拷回来的是旧版）。
  现在分两个方向：上游旧就报「上游比副本旧」，出路是更新上游。
- `install.sh` 会把项目删掉的模板重新铺回来（`put` 只管不覆盖已有的文件）。现在接管清单里登记了、项目又删掉的那份不再重铺。

selftest 267 例（+7：--staged 判红清理、worktree 里找项目根、找不到项目根要说、上游旧 / 副本落后两个方向、
接管后删掉的不重铺及其回读）。五处修复逐一改回旧写法，每一处都红在针对它的用例上。

另一个会话留在工作区、一直没提交的两条实测教训，一并收进这一版（它们原本没抬版本、没刷清单、没翻译）：
- `command-safety.md`：等待循环里的 `pgrep -f` 会命中循环自己所在的命令行，永远不退出；等进程结束用写死的 pid（`kill -0`）或 `wait`。
  `shell-lint.sh` 的 S3 跟着扩到 `if` / `while` / `until` / `!` 之后的命令位置（`lib.sh` 的 CMD_POS 是这一处的唯一定义），配样本 `pgrepwait`。
- `evidence-discipline.md`「判据自己也会写错」加第四种形态：跑前条款给的改法碰不到打中的格；打中之后先问的三句变四句。

selftest 因此再加 1 例，共 268 例。

## 0.0.48 — 2026-09-14

**singlefs 的 `crates/` 有了代码，LKMM 与 QEMU 两道门禁跟着改。**

LKMM（`scripts/lkmm.sh`）：
- **对照组按内容认**，不再只按文件名：去掉注释与首行之后，对照组只许比 Never 那条少几行屏障，
  或把 `smp_store_release` / `smp_load_acquire` 放宽成 `WRITE_ONCE` / `READ_ONCE`，至少一处。
  只按文件名认时，换一个 exists、换一个读者的「对照组」照样过闸；名字前缀撞车（`a` 与 `a-b`）时，`a-b` 的对照还会被算成 `a` 的。
- **每条 Never 要绑到代码**：头部写 `singlefs-models: <路径>::<函数名>`，门禁查文件在、`fn` 在、`crates/` 下有 `.rs` 写出这个 litmus 的文件名；
  不对应代码的写 `none —— <理由>`。herd7 只判 litmus 写下的形态，代码改了顺序而 litmus 没跟，判定照样是 Never。模板 `commit-publish.litmus` 写成 `none`。
- 新增 `--static-only`：只跑不需要 herd7 的检查，全过也退 3。selftest 用它喂样本，样本的判定不再随机器装没装 herd7 变。

QEMU：
- **删掉共享的 `scripts/qemu/run.sh` 与门禁阶段「QEMU harness 自检」（`GATE_QEMU`）。** 它不挂盘、只收 shell 脚本、不抓结果，
  singlefs 为此另写了虚机装置，门禁 55 用的是那一份——共享那份的自检证明的是一个没人用的东西。
  虚机装置归项目，装置要守的规矩仍在 `rules/command-safety.md`。
- `install.sh` 不再铺 `.claude/scripts/qemu.sh`；项目里一字未改的旧包装会被点名，删掉之前不刷版本戳。

`gate.sh`：
- **未实现清单由项目声明覆盖**：本地阶段头部写 `# gate-covers: <项>`，这一轮跑了且通过，那一项才换成「由哪个阶段覆盖」；
  写了清单里没有的项判红。清单拆出「QEMU 崩溃注入」（准入的最终判据），与「QEMU 真实负载」分开。
  此前清单写死：singlefs 每次门禁都跑崩溃点重放与真设备阶段，汇总仍打印「缺被测对象」「崩溃一致性尚未纳入门禁」。
- 本地阶段退出码 77 记「本次未跑」，不记通过、不算覆盖。

规则跟着改：`show-me-test.md`（虚机装置归项目、覆盖声明、退出码 77）、`machine-first.md`（对照组按内容认、litmus 要绑代码）；
skill `crash-test`、`gate` 与项目模板同步。

## 0.0.47 — 2026-09-13

**0.0.46 三语核对，修正 4 处译文问题和 1 处中文自身的漂移。** 派四个 agent 逐段核对
`evidence-discipline.md`、`show-me-test.md`、`test-discipline.md`、`verify-before-claiming.md`
的中英日三语是否语义一致（show-me-test 未发现问题）。修正：
`verify-before-claiming.md` 英文丢了一处粗体强调（「不等于你知道它定的是什么」）；
同一篇「别人提出的事实性更正」被英文和日文都窄化译成了「the user / 利用者」，
与 `pushback-discipline.md` 里同一句的译法（someone else / 他人）不一致，改回一致；
`test-discipline.md` 英文把「作废条款」（discard clause）与「失败条款」（failure clause）
两个不同术语混成了一个词，改回 `discard clause`；
`evidence-discipline.md` 日文「门禁」一词前后分别译成「門番」和「ゲート」两种说法，统一成「ゲート」；
英文「判据」一词有一处走样译成「Test」，改回「Criterion」。
另发现中文源文自身的漂移：「自问表」在历次追加后已有 6 行，正文却仍写「这四条」，改成「这六条」。

## 0.0.46 — 2026-09-13

**四条规则补七处 2026-09-13 的实测教训，门禁不动。** `evidence-discipline.md`：「不许先有结论再建模型」的自问表加一行
（这个数是不是某个没扫过的参数的函数）；「臂的定义也在跑前写死之列」补一段——跑产物之前修订臂或判据合法，但要在跑前登记里
写明改了什么、依据哪个单测读数、时点在产物之前；新增一节「判据自己也会写错：打中之后先判是哪一种」，列打中不分辨臂、
判别子观测不到、打中归错了判据三种形态，以及打中之后先问的三句。`test-discipline.md`：失败条款一节下新增小节
「判据不写成合取，门槛不能是臂定义的同义反复」；新增一节「端点不是轨迹：被条款当谓词输入的量，实验要报轨迹」。
`show-me-test.md`：跨装置的检查也可能只钉住了值、没钉住量——两个量就登记两个名字，各钉各的值。
`verify-before-claiming.md`：截断过的输出也是「窄的那一句」，要说「只有这几处」输出不许截断，嫌长先数。

## 0.0.45 — 2026-09-11

**`gate.sh --staged` 跑到一半被打断也清掉临时 worktree。** 此前 Ctrl-C 打断时 worktree 留在仓里，下一次要手工
`git worktree prune`；现在建好 worktree 之后挂 INT / TERM 的 trap，清掉再退出。selftest 加一例：睡 20 秒的项目阶段
跑到一半给整组发 INT，打断之后仓里只许剩一个 worktree 登记；删掉 trap 这一例判红。

## 0.0.44 — 2026-09-11

**`gate.sh --staged`：只拿「HEAD + 暂存区」跑整道门禁。** 几个会话共写一个仓时，工作区里混着别人没收尾的改动与未跟踪文件，
门禁在工作区上判的红分不清是谁的——`session-wrapup.md` 第 4 条此前只能让人逐个文件去对。现在在临时 worktree 上把
`git diff --cached` 套到 HEAD 上再跑一遍整道门禁：别人的未提交改动与未跟踪文件都不进来，红的就是这一次提交带进来的；
规范副本不进 git 时原样拷进 worktree，兄弟目录里的上游照旧从原来的项目根找。起因是 singlefs 2026-09-11 的一轮收尾：
工作区上的门禁红了五个阶段，其中三个是另一个会话的，靠手工搭 worktree 才分清。selftest 加三例：没暂存的违规在
`--staged` 下不算；不带 `--staged` 时同一处要算进来（证明那个阶段本来会红，少了这一例，`--staged` 的绿分不清是没算进来
还是阶段根本不红）；暂存了的违规算。`session-wrapup.md` 第 4 条第二款补一句用法。

## 0.0.43 — 2026-09-11

**`i18n-sync.sh --update` 自己刷新译本仓的 `SOURCE-MANIFEST.sha256`，不再手抄。** 发 0.0.42 时，
`--update` 因为 en / ja 的 SOURCE-MANIFEST 还是旧清单，整个被「落后」拒掉，共享部分一份都没同步过去——
那一步以前靠人记得把 zh 的 `MANIFEST.sha256` 抄过去。现在 `--update` 碰到 SOURCE-MANIFEST 落后或缺失，
先逐篇核对译文的溯源标记：全部对上当前源文就照本仓清单刷新，抄完回读；有一篇缺、没盖章或译自旧版源文就不抄，
列出是哪几篇。逐篇溯源的判据收成一个函数 `stale_articles`，这一步和原有的第 5 项逐篇比对共用它。
两处教人手抄的「怎么办」改成跑 `--update`，三个 README 同步改了说法。`selftest.sh` 加 5 个用例：
重译并盖章后会自己抄且与清单逐字节一致、没重译时不抄且 SOURCE-MANIFEST 一个字节没动、缺了会补上。

## 0.0.42 — 2026-09-11

**推送改成全部语言仓一起验、一起推。** 0.0.41 只推了 zh，en / ja 各落后两个提交：远端上三种语言说的不是同一版规矩，
而门禁只在本地跑、看不见远端，没有任何东西报警。新增 `scripts/push-all.sh` 与 git 钩子 `scripts/githooks/pre-push`：
每个语言仓各设一次 `core.hooksPath`，之后推任何一个仓，都先验全部语言仓（在 master、工作区干净、VERSION 相同、
各自门禁全绿），全过了先推其余语言仓、再放行本仓；任何一项不过就一个都不推，推到一半被拒时报出已推的是哪几个。
在 git worktree 里推时，git 给钩子设的 `GIT_DIR` 是本仓的绝对路径，会压过 `git -C`，脚本开头先清掉，
不然查验和推送其余语言仓时实际落在本仓上（普通仓里推，钩子里没有这个变量）。
`selftest.sh` 加 10 个用例，走真实的 `git push` → 钩子路径，拿本地裸仓当远端。`CLAUDE.md` 补一句怎么启用。

**规则补四条，来自 singlefs 这一轮踩的坑。** `command-safety.md` 新增「带闸的脚本，判完了才交出产物」：
先输出、后判，调用方的重定向文件里就留下一份被判作废的产物，看着和合法的一样。`evidence-discipline.md` 补两条：
臂的定义里「怎么做」要推得出「做完会怎样」，推不出来，各条腿按不同的句子判的就是两条不同的臂；
扫描出来的极值落在区间端点，就不是量到的数，只能写成「≤ 端点」。`session-wrapup.md` 第 4 条从三个前提加到四个：
新建文件可能盖掉另一个会话刚写的未提交文件，要用排他方式新建。

## 0.0.41 — 2026-09-10

**新增 `rules/code-discipline.md`：machine-first 的实施细则。** 原则只有一条：不让过去的最佳实践替我们做决定。
`machine-first.md` 讲了为什么要重审老规矩、怎么审，没写审完之后代码怎么写；命名那条（名字不限长度、不用缩写）
写在 `engineering-philosophy.md` 里，是 review 时看的一段说法，不是规则。新的一篇把这些落成细则：名字、分支、类型、
错误、函数与嵌套、注释，外加一张按出处分组的表——《Clean Code》、SOLID、《重构》、《程序员修炼之道》、
Rust API 指南、Linux 内核编码风格等流行做法 85 条、分 10 组，逐条给出处置和我们的写法。
代码层面的审视结果从另两篇挪了过来，那两篇只留理念与设计、流程层面的表；挪过来的示例里的缩写名
（`dev`、`m`、`Lba`、`commit_txn`、`num_`）一并写全。

同一版里按审阅意见收紧了六处说法：路径数只量控制流，不是验证难度的全部，循环的迭代上界、跨轮状态、
提前出口要另外写清；禁通配臂的对象是封闭集合，语义上允许未知值的把「未知」做成显式成员，`match` 照样穷举；
「一个概念一个名字」的单位是语义概念，不是词；名字不靠模块路径补全，写明这是有意让名字带命名空间信息；
`as_` / `to_` / `into_` 是约定不是保证，以 C-CONV 的表为准；错误成员按调用方要做的决定分，不按底层原因逐个展开。
`engineering-philosophy.md`、`machine-first.md` 里「路径数有限就能验」的说法跟着改成必要条件。

**新增门禁阶段「命名纪律」（`scripts/naming-lint.sh`）。** 扫项目里每个 `.rs` 中我们自己声明的名字，
判单字母和常见缩写（词表 144 条，每条带「该写成什么」）。项目在 `.claude/abbreviations` 登记领域缩写，
也可以按类登记自己的编号（`e<数字>`）；在 `.claude/naming-lint-exclude` 声明不扫的目录或单个文件（回扫旧代码时按文件列、改完一个删一行）；两份都要写理由。
行内豁免是 `// naming-lint:external <理由>`。trait 实现的方法名、`extern` 块、Cargo 定的文件名不判。
shell 脚本的名字还没做成检查，`gate.sh` 把它列在未实现的阶段里。
样本 12 组；在副本上做了 39 条变异（去掉一条豁免、一类声明处、一步剥注释或字符串），全部被样本抓到。
拿 singlefs 的 research 代码试跑（119 个文件、16792 个名字，未登记任何缩写）报 7246 处；
抽看各类命中，两类误报已修：Cargo 定的 `lib.rs`，名字中间的英语冠词 `a`。

**`scripts/check.sh` 的 clippy 多带七条编码纪律的 lint**：`wildcard_enum_match_arm`、
`allow_attributes_without_reason`、`cast_possible_truncation`、`cast_sign_loss`、`cast_possible_wrap`、
`undocumented_unsafe_blocks`、`shadow_unrelated`。在样本 crate 上实测：每条各放一处写错的，七条都红；
照细则写的版本，格式、clippy、构建、单测四步全绿。

**`doc-discipline.md`、`writing-economy.md`、`writing-style.md` 合并成 `rules/writing-discipline.md`。**
三篇管的都是写给人读的文字（写给谁、多长、怎么说）。合并稿逐行对过，三篇的正文一句没丢，
只删了三篇之间互相指路的话。引用它们的地方一并改指新文件。

**doc-lint 的规则清单检查扩到模板与项目。** 原先只查 SOP 仓的 `CLAUDE.md` 与 `rules/` 逐项相等；
现在 `templates/CLAUDE.project.md`，以及项目的 `CLAUDE.md` 对装进来的副本，也按同一判据查。
逼出这一改的是两处实测缺口：模板从 0.0.31 加入 `pushback-discipline` 起就没引用过它；
singlefs 的 `CLAUDE.md` 从来没 @ 过 `engineering-philosophy`、`sop-first`、`pushback-discipline`、`writing-style`，
这四条在 singlefs 的会话里一直没读进上下文。模板已补齐。

`GLOSSARY.md` 改了「缩写」「路径数」的说明，新增「缩写登记表」「通配臂」两条。

## 0.0.40 — 2026-09-10

**新增门禁阶段「CHANGELOG 连续」（`scripts/changelog-lint.sh`）：每一版都要有自己的一节，最新一节就是 VERSION。**
版本纪律只管「改了规范本体就抬 VERSION」，不管 CHANGELOG 跟没跟上。实测：0.0.39 那次 VERSION 从 0.0.35
抬到 0.0.39，三个语言仓的 CHANGELOG 一起跳过了 0.0.36，那一版的两处改动没有任何一节记着；全部门禁照绿，
是逐段对 diff 才看出来的。

判的是整份文件，不是 diff 窗口：二级标题只许是 `## x.y.z — YYYY-MM-DD`，最后一节可以是「x.y.z 及更早」
这种不带日期的收尾；最新一节等于 VERSION；相邻两节必须是紧后一版（补丁 +1、次版本 +1 且补丁归 0、
主版本 +1 其余归 0），跳号、重复、倒序都红；一节都没有也红。只在 SOP 仓自己跑，各语言仓各判各的 CHANGELOG。
`CLAUDE.md` 首屏补了一句，`skills/gate/SKILL.md` 的「只在 SOP 仓自己跑的阶段」加上了它。

## 0.0.39 — 2026-09-10

**`rules/verify-before-claiming.md` 新增一节：核了窄的那一句，说出口的却是宽的那一句。**

原来那一篇管两件事：说外部状态之前现查；以及「它定了没」和「它到底怎么定义的」是两个问题。
两条都假定**没查**是失败模式。这一节管的是**查了也失败**的那一种——
你确实跑了命令、读了文件，手上是一条被核实的命题，**错在说出口的那句比它宽**。

判据：说出口的那句话，它的主语和范围，是不是就是刚才核的那一个？
核的是「这条路不通」，只能说「这条路不通」，不能说「做不到」；
核的是「这个文件里没写」，只能说「这个文件里没写」，不能说「全仓没有」。
做法是把那句宽的话当成待证命题，问「要让它为真，需要排除掉哪些情况」，逐个排除；
排不完就把话缩回真排完的那个范围。

实测于 singlefs（2026-09-10，同一天同一个人两处）：
① 核到「`sudo` 被沙箱拦下」⇒ 写下「拿不到 root，这个观测做不了」，
而同一个仓里另一条路**不需要那个权限**、文档里逐字写着「已实测通过」
⇒ 整轮零观测，而记录在案的理由是假的。
② 核到「某条类规则的枚举里没列这个对象」⇒ 写下「这一格全仓没有落点」，
并据此立了一整个实验的题；而**类归属写在另外两个文件里**，那条类规则本来就罩着它
⇒ 立题作废，同一笔欠账连写错两次。

⇒ 该节末尾另附一条：「一个对象有没有被条款罩着」尤其容易中招，
因为**条款可以写在别处、按类罩着它**，而它自己那一节一个字都没有；
判它之前拿它的名字全仓搜一遍，看它有没有被归进某个已有的类。

## 0.0.38 — 2026-09-10

**两条各自补在已有的一节里，都是「条款还在、但已经不起作用」这一族。**

**`rules/evidence-discipline.md`「重跑之后要回对正文」补第二种形态：不是数漂了，是限定词没了。**
原来那一节只管数值漂移——正文写 1.475× 而产物是 1.625×，区间断言罩不住。
但正文与产物对不上还有一种：**每个数都是真的，而那句结论比产物支持的范围宽**，
因为正文那张表把一个参数维度整个脱掉了。数漂了还有两个数可以并排对，
限定词没了**连对照物都没有**。判据是：结论说「只有 A 才买得到」时，
去产物里读**非 A 的臂在每一个参数点上的值**；正文那张表没有那个参数的列，那句「只有」就不成立。

实测于 singlefs（2026-09-09）：一份实验正文写「真正只有聚集才买得到的是回收那一格……
另两条臂一个都腾不出来」，而同一份留存产物里另一条臂在不交错那一格上与它**逐格相同**；
正文那张表没有交错步长这一列。**装置的断言射程一直是对的**——单测写死了那个参数，
断言消息里就带着「交错之后」——脱掉射程的是正文。复跑逐字节一致、**门禁全绿**。
那句结论已被三处下游继承，其中一处是靠它定案的那条决策分项本身。

**`rules/test-discipline.md`「失败条款不许让结论不可证伪」补反面：前件可以写反，写反之后永不发火。**
主结论管的是「条款让结论不可推翻」；这一条管的是「条款自己不可能被触发」。
写反不长成「错了」的样子，长成「**没触发**」的样子——而在轮次报告里，
「这条条款没触发」与「这条条款检查过、结论没问题」看不出差别。
做法：**每写一条失败条款，紧接着写一句「什么观测会让它触发」**；写不出就是写反了或写空了。

实测于 singlefs（2026-09-09）：一条跑前写死的条款写「某条臂的收益只在**不交错**负载上出现
⇒ 记条件未知」，而那一轮的发现是收益只在**交错**负载上出现 ⇒ 前件恒假、一次没触发，
而它本该触发。写条款的人自查两遍都没看出来，是另一条腿逐字核前件时打中的。

## 0.0.37 — 2026-09-09

**`rules/evidence-discipline.md`「不许先有结论再建模型」补一节：臂的定义也在「跑前写死」之列，
以及失败条款打中时的唯一合法出路。**

此前的条款只给了禁令——判据、阈值、作废条款跑前写死，「不许回头改判据」「不许事后把规则改宽
再宣布它赢」——但**没给合法出路**。于是失败条款真的打中时，只剩两条路：装作没触发，或整轮作废。
而臂本身写含糊时，攻击会打中它**最弱的读法**，顺手把臂「澄清」成强的那个再宣布它赢，
形式上判据一个字没改，实质是事后建模。

补的三步是：按最弱读法**记一次输**、新形态**只许收严**（要被原来那套判据判得更严或相同）、
**写明收严在哪**（说不出新形态多要求了什么，那就是放宽）。并点明第一步最容易省，
而省掉之后，诚实的收严与「改宽再宣布赢」在文本上长得一模一样。

实测于 singlefs（2026-09-09）：一轮三方论证里，反推腿按跑前写死的失败条款判一条臂出局，
理由是它罩不住「字段顺序」。核下来那条臂的原文并没有说过它只投影标量——打中的是最弱读法。
判决按三步走完，收严后的形态写进了那条决策正文。

## 0.0.36 — 2026-09-09

**`rules/evidence-discipline.md`「撤回一个数或一条结论，同样要当场回扫谁在引它」之后补一节反面：
撤回的理由失效，不等于被撤回的结论自动回来。** 撤回是一次判决，理由塌了只说明这次判决的依据没了，
不说明反面成立，要让原结论回来得重新论证。而且撤回之后那一格通常已经有另一条依据顶上来，
只盯着被撤回的那条会把它整个漏掉。做法是按顺序问三句：今天顶在这一格上的是哪条依据、
它自己站不站得住、复活所需的重新论证做了没有。

**`skills/decide/SKILL.md` 新增第 7 条：待定项的问法必须只有一种读法。**
把每一种读法各写一遍，答案不一样就是问法还没定完——先定问法，再谈依据。

实测于 singlefs（2026-09-09），两条出自同一格：一条依据 2026-09-06 因「与 X 互斥」被撤回，
X 次日取消，提问者据此要求重判，方向指着复活。三方论证的反推腿打中的三处，都与「互斥还在不在」无关：
另一份文档当天就留了一条不依赖那个互斥的替代依据；那条替代依据的两个支点各断一处；
而这一格问的根本不是被撤回那条依据回答的事——问法「要不要同等完整性」有两种读法
（问它自己的字节，还是问它指向的目标），被撤回的依据答的是前一种，措辞问的是后一种。
那一格卡了三天、走了两轮论证，问法定死之后当场收口。

## 0.0.35 — 2026-09-06

**`rules/show-me-test.md`「踩过的坑要做成会失败的检查」补一节射程：立在一个装置里的检查，
管不住下一个装置。** 断言与变异测试只在它所在的那套装置里生效；换一套装置把同一件事
重新建一遍模型，那条检查一个字都不会说。

实测于 singlefs（2026-09-06）：一个计数模型把「容量 × 填充率」那笔预算当成其中一类对象的数量、
再往上加另一类，等于往盘上摆了 126% 的对象；当天修好并留了会红的断言。几小时后另一个模型
重犯同一个错（135%），那条断言在别的装置里，一声没吭——新装置自己单测全绿、变异全抓、门禁全绿，
两个模型对同一个物理量报的数差 1.5 倍，没有任何东西去对过，错的那个数还写进了一条已定条款。

判据因此从「这个坑做没做成会红的检查」改成「**这个坑在哪一层**」：坑在一段代码的行为里，
检查立在代码旁边就够；坑在**建模口径**上（同一个量该怎么算），就必须立成**装置之间的交叉断言**。
快速判据是「换一套装置从头再做一遍，还会不会再踩」。并点明修坑的人最容易在这里收手——
他确实把坑做成了会红的检查，证据齐全、门禁全绿，所以不会再想一遍那条检查的射程。

**`rules/evidence-discipline.md`「引产物就整行抄」补一节：重跑之后要回对正文，复跑绿不代表正文对。**
复跑钉的是结论落在哪个区间，区间有多宽，正文就能在里面漂多远。实测：一份实验正文写
1.475× / 22.33× / 5 123 506 ns，而它自己的留存产物逐字是 1.625× / 30.36× / 5 199 857 ns，
三个数全在区间断言之内，门禁全绿。同节顺带管住「N 个单测 / M 条变异 / 产物 K 行」这类
可以被一条命令数出来的声明——同一天在同一个仓里查出五处与源码或产物对不上。

两处都只加规则本体，没有新增门禁阶段：跨装置交叉断言要先给产物定一套「这个数是什么量」的
机器可读标注，本包里没有；计数声明的机检落点是各自项目的本地阶段。

## 0.0.34 — 2026-09-06

**`rules/evidence-discipline.md`「新立一条判据就回扫已有条目」补一节：撤回一个数或一条结论，
同样要当场回扫谁在引它。** 同一条纪律换个对象，但更隐蔽——撤回的人通常确实扫了几处，
于是有理由认为扫完了，漏掉的那处要过几天才发作。

实测于 singlefs（2026-09-06）：一个位置条目的宽度被改写时，那条决策正文自陈「本项定的是
一个此前从没走过决策流程、却已经被消费掉的数」，并当场点名扫了下游两个派生数；三天后另一份
文档里第三处引用仍写着旧值，被抄进一次三方论证的背景材料，三条腿一起继承，凡踩在那个数上的
论证整轮作废。撤回的人扫了两处、漏了一处，而他并不知道自己漏了。

判据写成「撤回之后答得出一份『全仓还有谁在用这个数』的清单才算撤完」，并点明扫描范围是全仓
不是记忆——记忆挑出来的正是好找的那几处。同时写明它与既有的「喂给多方论证的背景材料本身要先核」
是同一个洞的两端：一端是引的人没现查，另一端是撤的人没扫干净，两端都堵才堵得住。

规则本体只加一节，没有新增门禁阶段：这条今天还没有可机检的形态（要判「这个数被撤回了」需要
一份撤回登记，本包里没有）。使用方要机检的话，落点是各自项目的本地阶段。

## 0.0.33 — 2026-09-06

**`install.sh` 学会分辨「项目接管了这份文件」和「项目落后于上游」。** 此前它只判
「与上游模板不同」，两种情形一模一样。而 kb 骨架、skill 桩本来就是给项目改的——
于是**任何一个动过自己 kb 的项目，装完第一次之后版本戳就再也刷不动了**，
门禁阶段 0 从此长红。实测于 singlefs：12 份「落后」全是项目自己改的
（`.claude/kb/INDEX.md` 有 36 行是项目自己的写法）。

项目把接管的那几份写进 `$ROOT/.claude/install-owned`，一行一条 `<相对路径>  # 为什么`。
**理由不许省**：接管一份文件的代价是此后上游对它的改动都不会再送到，
理由那一栏就是让人正面对上这一点。清单一律报进输出——静悄悄少比几份，
和这道守卫没实现长得一模一样。

两条会红：没写理由；写了 `install.sh` 根本不铺的路径（那种条目一点作用都没有，
却让人以为那份文件已经被豁免了）。**清单坏了当场挡住，不许接着刷版本戳。**

`README.md` 里「版本戳每次都刷新」那句是错的，一并改掉——它和 `install.sh` 的实际行为
早就对不上了。

5 个变异逐个跑过。其中一个暴露了盲区：把「清单坏了就挡住」整段删掉，原有两个样本
**一起全绿**——它们同时还有内容落后，是那条路让它们红的。补了一个没有别的落后的场景
才隔离出来。自检 182 → 188 例。

## 0.0.32 — 2026-09-06

**gate-lint 补上第三种拒绝形态：直接打印的 `✗`。** 此前它只认 `lib.sh` 的 `bad` 与 `die`，
而**项目本地的阶段多半不 source `lib.sh`**——它们直接 `echo "  ✗ …"`，或者把判据写在
内嵌的 python 里 `print('  ✗ …')`。这一整类拒绝一条都没被查过。

实测于 singlefs 的本地阶段：46 处这样的拒绝全部免检，补上检查后 **14 处一句下一步都没有**
（`15-research-build.sh` 的「没有 cargo」、`70-citations.sh` 的「找不到 $S」这种，
都是直接 `exit 1` 而不告诉人怎么办）。gate-lint 覆盖的拒绝数 125 → 170。

两处判据是照真实语料定的：

- **窗口不按 5 行算，按「到下一处拒绝之前」算。** python 常常先打一句 `✗`、再循环列明细、
  最后才给出路，5 行窗口会把这一批整体误判成没出路（样本 `printrejok` 盯着它）。
- **heredoc 体默认不当代码读，但解释器 heredoc 要读。** `python3 - <<'PY'` 里的 `print`
  是真的会打给提交者看的；照旧跳过的话，python 写的阶段仍然整体失明
  （样本 `printrejpy` 盯着它）。

两种豁免都要显式写出来，猜不着的东西不猜：循环里逐条列明细的行标 `# gate-lint:detail`，
汇总行标 `# gate-lint:summary`。

`rules/sop-first.md` 的拒绝形态表加了第三行。样本 4 个，4 个变异逐个跑过，
每个恰好被一个用例抓到。自检 178 → 182 例。

⚠️ **这条会让 singlefs 的门禁红 14 处**，都在它自己的 `.claude/gate.d/` 里，
上游三个仓不受影响（共享包里一处直接打印的拒绝都没有，全走 `bad`）。

## 0.0.31 — 2026-09-06

**新增规则 `rules/pushback-discipline.md`：提议不因为来自谁而免检。** 用户提的方案，
和别处来的方案过同一道闸。和实测数据、或者已经核实过的事实对不上时，动手之前就要说清
三样：对不上的是哪一条（带出处）、按提议做会出什么问题（什么现象说明它出现了）、
有没有第三条路。对方明确重申就照做、不再劝、不许消极执行，但**警告必须留下来**。
**做完了才发现对不上，照样要说，该撤就整个撤回**——成本由用户承担，代码只对正确性
负责，「已经做了这么多」不是继续的理由。代码改动里没有撤不回来的事：撤回的代价过去是
人的时间，现在那部分是机器做的，几万行和几百行没有量级差别。真正退不回去的是
`git checkout`、`rm -rf` 与对外的永久承诺，`command-safety.md` 管那一类。

**警告落在 `.claude/warnings/<日期>.md`**，一天一个文件，一次警告一个 `##` 小节，
四项齐全：提议 / 异议 / 已知风险 / 结果。别处一律链过来，不抄第二份
（`kb-discipline.md` 第 4 条）。按日期分文件是为了**不用回头改旧文件**——警告写下就是
当时的记录。`install.sh` 会在项目里铺出这个目录。

**doc-lint 新增两项检查**：

- `.claude/warnings/` 下的文件名必须是 `YYYY-MM-DD.md`，每个 `##` 小节四项要齐。
  项名按语言取，三种语言都跑：它认的是固定项名，不是靠字形黑名单猜语义，
  所以不进「没有词表就未实现」那一档。
- `rules/*.md` 与 `CLAUDE.md` 里的 `@rules/` 引用必须逐项相等。两个方向都无声：
  没被引用的规则不会进上下文，却和生效的规则长得一模一样；引用了不存在的文件，
  那一行只是不展开，CLAUDE.md 读起来照样完整。这条正是这一轮自己需要的——
  新加一份规则而忘了写进 CLAUDE.md，此前一点也不会红。

样本 7 个；5 个变异逐个跑过，每个恰好被一个用例抓到。自检 171 → 178 例。

## 0.0.30 — 2026-09-06

**en / ja 两仓的门禁修红。** 两处，都是「一份规则复制成多语言仓」漏掉的口子：

- `doc-lint` 的样本是中文写的，而 `scripts/` 逐字节复制进每个语言仓。于是在 en 仓里，
  这批样本被拿去跟 `## Revision history` 对判——44 例一起假红，而 doc-lint 自己一个字都没坏。
  语言是**样本的属性**，不是仓的属性：`selftest` 现在用 `DOC_LINT_LANG=zh` 钉住样本的语言。
  这个口子能换掉判据，所以**设了就打印出来**，并有一条自检盯着那句话还在不在。
  0.0.25 按语言取判据时留下的，en / ja 从那时起一直红着。
- en 仓把 `templates/kb/` 里 D1 与 E1 的占位简称都译成了 `<name, 24 characters or fewer>`，
  撞在「一个简称不许两个编号共用」上。改成各带名词；zh / ja 的译法本来就是分开的。

**doc-lint 新增排除清单：原样保存的证据不许事后改。** `research/prompts/` 这类目录存的是
当时原样发给模型的提示，与产物一一对应，事后改一个字，产物就不再对应它的输入。
项目在 `.claude/doc-lint-exclude` 里声明，一行一条、**每条要写明为什么**；指向不存在的目录、
或者一个文件都没排到，都判红——不起作用的排除项会让人以为那批文件已经被绕开了。
排除项一律报进输出：静悄悄少扫两百个文件，和这道检查没实现长得一模一样。
规则见 `rules/evidence-discipline.md`；七个样本，含一个不带排除声明的对照组。

## 0.0.29 — 2026-09-06

- `doc-lint.sh`：「已被 X 覆盖」这条的编号前缀从任意大写字母收窄到 `D/E/C/I/A/O`。
  实测误判：一句讲盘上字节的话「要重建 U1，需要 U2 的原始字节 —— 已被 U9 覆盖」被判成
  「正文不许就地标注被某条覆盖」。那句里的「覆盖」是字节被写掉，不是条款被推翻，
  两个义项撞在同一个词上，只能靠「被覆盖的那个东西是不是一条编号条款」来分。

## 0.0.28 — 2026-09-05

**计数判据认 python 的 f-string。** 只认 shell 的 `$n` 时，用 python 实现的阶段
整批假红——它们的成功摘要在 python 里格式化（singlefs 的两个阶段实测）。
样本 `countpy`；`nocount` 仍红，判据没有被掏空。

## 0.0.27 — 2026-09-05

**修 0.0.26 自己引入的一处无限循环，并给 selftest 加超时保护。**

- `gate-lint` 挖算术展开时，配对的 `))` 只在 `$((` 之后找。在整行里找第一个 `))` 会挂死：
  `if ((okc)); then …; pass=$((pass+1)); fi` 这样的行，第一个 `))` 落在 `$((` 前面，
  切完的串仍含 `$((` 且不变短。真实语料上当场无限循环——跑了 9 分钟没结束，
  既不红也不绿。样本 `arith2` 必须跑得完且是绿的。
- `selftest` 的两处样本执行点加 `timeout`（默认 60s，`SELFTEST_TIMEOUT` 可调）。
  **挂死的检查比红的检查危险**：它在门禁输出里什么都不是，只是永远不回来。

## 0.0.26 — 2026-09-05

**项目本地阶段第一次被门禁自己管起来，并补上三条从 singlefs 三天作业里剥出来的纪律。**

一、**`.claude/gate.d/` 纳入两个 lint**

`gate.sh` 把项目本地阶段目录一并交给 `gate-lint` 与 `shell-lint`。此前它不在任何一个
lint 的扫描里——那些脚本和共享阶段一样会拒绝提交者，却从没被查过：一喂就是 7 条
没有出路的拒绝（singlefs 实测）。

二、**gate-lint 新增第三条：成功摘要要报出检查了多少项**

「扫到 0 项」不是通过。判据的搜索范围写窄一点，对象就全被第一步跳过，
既不算通过也不算失败，末尾照样报绿（singlefs C114：一个阶段的第 3 项就这样绿着）。
只对**报了成功**的脚本判，确实不扫对象的写 `# gate-lint:nocount <理由>`。
样本 `nocount` / `countok`；本包自己的 `show-me-test.sh` 是第一个被它咬到的。

三、**gate-lint 修一处假红**：`bad=$((bad + 1))` 里的 `bad ` 紧跟 `(`，按 CMD_POS 读
成了一处拒绝。判定前挖掉算术展开；样本 `arith`。

四、规则增补（都带实测代价，各一节或一行）

- `evidence-discipline`：**引产物就整行抄**（同一处差值连错四轮）；
  **新立判据当场回扫已有条目**（尺子只挥向新来的那个）；
  取样表加一行「同一份产物里有没有反例」；稻草人臂那节加「引某条臂的数要带它的定义」。
- `show-me-test`：会红那条**同样管设计论证**——对抗轮打中的每一条，先做成必报非 0 的世界再改规则。
- `skills/decide` 硬要求第 6 条：**动了由人拍板的那一句，要在 `checks-owed.md` 记一笔未还的账**。

⚠️ **本轮发现、未修**：译本仓（en / ja）自己跑 `gate.sh` 不是绿的——`selftest` 有 44 处判错。
`i18n-sync` 只在参照仓跑，译本仓的门禁此前没人跑过。归因已做：拿 0.0.23 的英文 rules
配当前脚本跑是 47 处，比现在还多 ⇒ 与 0.0.26 的改动无关，是包的既有状态。
病灶是 selftest 里那批「拿仓内真实语料喂检查」的用例——它们的判据按中文语料写，
对译本仓成不成立还没判过。修它要先回答这个问题，所以不在本轮顺手改。

## 0.0.25 — 2026-09-02

**译本仓里最后一批中文清掉，`agents/` 这一层立起来。** 两件都落到会红的检查上。

一、**skills / templates 从「原样复制」改成「逐篇翻译」**

此前它们在 `i18n-sync` 的 `SHARED` 里逐字节复制，于是日语仓的 skill 正文、项目骨架、
litmus 注释全是中文——而 `templates/CLAUDE.project.md` 会被 `install.sh` 写成使用者
项目根的 `CLAUDE.md`。与「用日文的不必读中文」直接冲突。

- 清单从 14 条扩到 28 条：`CLAUDE.md`、`rules/`、`agents/`、`skills/`、
  `templates/`（含 `*.litmus`）。判据一条：**里面有没有面向人的散文。**
- **新增覆盖率检查**：两边都不沾的文本当场红，`howto` 逼你二选一。
  这是「空缺」的可机检形态——新加一份 `.md` 而忘了决定它翻不翻译，门禁替你想起来。
- **溯源标记的位置与包裹形式按文件类型定**：`SKILL.md` 的 YAML frontmatter 必须从
  第 1 行起（拍在它前面 skill 安静地装不上）；`.litmus` 第 1 行必须是 `C <名>`，
  herd7 报 `splitter error in sublexer first line`（跑 herd7 实测）。
  盖章后回读确认，并做成会红的检查。
- **`install.sh` 铺进项目时剥掉溯源标记**：那是分发层的账，抄进使用者项目就是一条
  永不更新的陈旧标注，而且贴在他马上要改的文件上（装一遍实测到）。
- 28 篇译文（en/ja 各 14 篇）全部重写并盖章。三语的 litmus 经 herd7 实跑，
  判定一致：Never 0 3 / Sometimes 1 3。

二、**`agents/` 纳入治理**

- `agents/INDEX.md` 写明这一层放什么（与 `skills/` 的分界：读的还是委派的）、
  怎么写、三条纪律、怎么接。进清单、逐篇翻译。
- 进 `GOVERNED`（改了要抬 `VERSION`）、`install.sh` 铺 agent 桩（与 skill 同构）。
- **空是状态，要说出来**：目录为空时 `manifest.sh` 显式报「已纳入治理，当前为空」，
  不静默通过。
- doc-lint 新增：agent 定义不留历史节；必须有 `name`（与文件名一致）与 `description`——
  两样都不会报错，只会安静地不生效。

三、顺带修的

- `manifest.sh` 的 `gen()` 在管道里丢了 `cd`——从仓根跑时 cwd 恰好就是包根，看不出来，
  selftest 拿样本仓一喂就露了。
- `translated_paths` 里 `find` 撞上不存在的目录整条失败：`2>/dev/null` 只藏消息不藏
  退出码，`--update` 退出码 1 而一个字都不打印。
- `stamp_read` 原先用 sed，两种包裹形式要写交替，而 BRE 的 `\|` 跟分隔符撞车——
  它静默匹配不上，靠盖章后的回读断言才抓出来。改用 awk。
- **GLOSSARY 的语言缺口补掉了**：说明列改成三语并列（`zh<br>en<br>ja`）。
  它仍然不翻译——**它本身就是对照表，抄成 N 份必然漂移**；而说明是面向人的散文，
  必须让读它的人读得懂。两件事在同一张表里各按各的规矩办。
  `doc-lint` 判「说明列不是三语」：段数不等于 3、或某段为空，都红。
  样本里四种坏法（1 段 / 2 段 / 3 段但中间空 / 4 段）各踩一条判据，互相盖不住。
  **本包至此没有已知的语言缺口。**

判别力：用例 111 → 120。新加的检查逐个变异验过，改前全绿、改后全红——
其中五条是本轮自己制造的新盲区（覆盖率检查、第 1 行被压住、install 剥标记、
agent 的 name、`GOVERNED` 的 `agents/`），补样本后才咬得住。

## 0.0.24 — 2026-09-02

**这一版没有单独发布过，和 0.0.25 一起在同一次提交里出去。**
下游看到的版本会从 0.0.23 直接跳到 0.0.25，这里记下来免得有人去找 0.0.24。

第二轮对抗审计（变异测试驱动）后的整批修复。**主线是判别力**：上一轮补的门禁里，
有六条删掉之后 selftest 仍然 54/54 全绿——检查在，盯着检查的东西不在。

- **判别力**：doc-lint 的历史陈述模式组 / CLAUDE.md 历史节 / kb 历史节、
  gate-lint 的 howto 窗口值、lkmm 的两条静态检查、show-me-test 的标注广度，
  各配单一职责样本；`blind` 的 `want` 从「正文不许」（六类检查共用）拆成逐条。
  八个变异现在全部转红。用例 54 → 69。
- **doc-lint 的死模式**：`'[〔【\[]已废弃[〕】\]]'` 在 GNU grep 下永不命中——
  POSIX 规定方括号集合内的反斜杠是字面量。改成 `'[[〔【]已废弃[]〕】]'`。
- **die 不再免检**：`die` 是 `bad` + `exit`，同样是拒绝。lib.sh 的 `die` 改成
  「消息 + 出路」两段，gate-lint 判「只带一句话的 die」，17 处调用点补齐出路。
- **新增 shell-lint.sh**：把 command-safety 里两条可机检的做成会红的项——
  按模式匹配杀进程、子 shell 里的赋值往外带值。
- **qemu/run.sh 的 `$QEMU_LOG`**：只在 `$( )` 里的函数内赋值，父进程六处引用
  在 `set -u` 下是 unbound variable，**五处失败分支在打印 howto 之前就被带走**。
  改成工作目录由调用方持有。这正是 command-safety 自己写下的那条坑。
- **gate skill 的「证明它会红」示例实测退出码 0**：`>>` 追加落在「## 历史版本」
  之后，而正文扫描在那里停机。换成另起目录的样本。
- **规范本体只定义一次**：`version-discipline.sh` 的 `GOVERNED` 为唯一权威，
  CLAUDE.md / README / session-wrapup 三处各自的清单改成链过去；
  README.md 与 I18N 纳入治理（此前 README 载着规范性内容，doc-lint 扫得到它，
  但版本纪律与清单对账都够不着）。
- 去重与陈旧：CLAUDE.md 与 README 重复且已漂移的多语言段（「不必读英文」/
  「不必学英文」）合并到 README；README 三节讲同一件事合成一节；
  install.sh 的「三件事」实为六样（含写到项目根的 `litmus/`）；
  gate skill 的阶段表 4 行补到 9 行、假失败表里那句不存在的消息换掉；
  「三语」写死的 15 处改成与 `I18N` 的 `languages=` 一致的说法。
- gate.sh：「未检查副本是否落后上游」进入汇总的「本次未跑」——此前只在开头
  warn 一行，末尾却报「N 个阶段全部通过」。

**本轮复核后的第二批**（两个审核 agent 各查一遍，逐条现查过才收）：

- **en 版 `show-me-test.md` 丢了一个否定**，「不保证任何人达到了正确」被译成
  「保证没人能达到正确」——本仓最核心的那条分界句，意思正好反过来。
- **gate-lint 与 shell-lint 只扫 `scripts/`，扫不到仓根**：`install.sh` 在
  `GOVERNED` 里、是使用者跑的第一个脚本，它那 4 处光秃秃的 `die` 一处没查到。
  扫描范围改成整个包，样本排除写成相对本次 SCAN 的前缀（写死 `*/fixtures/*`
  会让样本把自己排除掉——9 个用例盯着这一点）。
- `sop-first.md` 的窗口写成「从 bad 那行起 4 行内」差了一格，脚本是 5（含 bad 自己）。
- 「规则清单」在消费项目里也跑（比对的是装进去的那份副本），gate skill 说反了。
- `machine-first.md` 对 lkmm 对照组的描述停在「全局数一条 Sometimes」的旧口径。
- 「分工判据」原本写在三处且已开始各说各的，正文留 CLAUDE.md，README 链过去；
  `design-doc-discipline` 与 `writing-economy` 逐字重复的两行删掉一处。
- README「里面有什么」表漏了 `rules/`，而两行之后就说规范正文是 `CLAUDE.md` + `rules/`；
  安装段与 en/ja 说的不是一回事（它们用安装器仓，zh 只写了手动路径）。
- en/ja 的 `CLAUDE.md` 外链到 README 的节名在译本里不存在；两仓 CHANGELOG 的
  0.0.23 还写 51 例。
- `skills/` 与 `templates/` 逐字节复制进译本仓、内容是中文，与「用日文的不必读中文」
  冲突。**没修，按 GLOSSARY 的办法把缺口显式写在文件里**——补法是让它们进 MANIFEST
  逐篇翻译，那是设计判断。

**第三批：126 个变异跑出来的判别力盲区**（用例 69 → 111）

- **`gate.sh` 自己此前零覆盖**，而它是整道门禁唯一的判决点：把 `run_stage` 改成
  无条件记 PASS，造一处真实文档违规，**退出码是 0**、自检全绿。补法是把 `gate.sh`
  连同 `lib.sh` 拷进临时包、子脚本换成桩——测的是记录与汇总的判读，不递归。
  现在钉住「全绿 ⇒ 退出码 0 且阶段清单齐全」与「任一阶段红 ⇒ 门禁红」（7 个阶段各一条）。
- **`GOVERNED` 9 项只有 2 项有人盯**：其余 7 项可静默摘掉，`VERSION` 的整行匹配
  写成 `grep -q` 后新增一个 `VERSIONING.md` 就能冒充抬过版本。逐项补样本。
- **`i18n-sync` 8 条检查只钉住 1 条**，其中三条在脚本注释里被标成「实测过的回归」——
  清单陈旧、GLOSSARY 漂移、抄了清单没重译，都可以再犯一次。8 条分支各补一例。
- **`lkmm` 的配对判据可以被静默改回旧 bug**（全局数一条 Sometimes 就算），
  补「3 条无关 Never + 1 条无关 Sometimes」的样本。
- **`check.sh` 零用例**、**`lib.sh` 的 gawk 与 LC_ALL 守卫零用例**、
  **`manifest` 的 `CLAUDE.md` 覆盖零用例**、`show-me-test` 的未跟踪文件扫描零用例，
  各补齐。摘掉 LC_ALL 守卫后 C locale 下编号检查会把每处正确引用都误判成
  「括注没闭合」——这类「悄悄改判」比漏检更难发现。
- **一个样本触发多类违规、却只有一条 `want`**：`原先`/`以前`/`之前` 三条模式共用
  一句 why，删任一条都不红——把 why 拆开，一条一句。`pkill -f` 与 `killall`
  拆成两个样本。
- **豁免也要有人盯**（方向相反的盲区：门禁开始误拒，人就会绕过它）：注释里的 `bad`、
  bad 与 howto 之间的注释、历史节里按规则写的「曾经 X / 现在 Y」、heredoc 里的赋值、
  与外层同名的 `local` 变量、在 `$( )` 里设了外面不读的全局——各配一个踩在边界上的绿样本。
- 复跑那 126 个变异：**门禁察觉不到的从 55 降到 6**，其中 5 个验过是等价变异
  （按 `test-discipline.md` 分开记，不补样本），剩下 1 个补掉——`lib.sh` 里 `die`
  少第二个参数时的运行期兜底。gate-lint 在调用点静态拦裸 `die`，但它自己写明有几种
  形态「认不出、不判」，那几种只剩这道兜底，而兜底此前没人盯。用例 111 → 112。
- 规则增补：sop-first 的出路要求覆盖 `die`；design-doc-discipline 给检查代码的
  坑注释开例外；kb-discipline 写明 `INDEX.md` 不要历史节；
  command-safety 标出哪两条已经是检查。

## 0.0.23 — 2026-09-02

对抗审计后的整批门禁修复（审计报告见当轮会话记录）：

- doc-lint：围栏未闭合判红；「历史版本」之后再开 `##` 小节判红；不变量定义
  不再认历史节里的表格；rules 文件留历史节判红；rule-definition 标记限定
  CLAUDE.md / rules / skills 三处；not-numbers 豁免已登记编号判红；
  「脚本文件」「同上游」这类构词不再误判为指代（首字排除）。
- gate-lint：bad 认全形态（单双引号、变量、`;{|&`/`then`/`else` 之后）；
  注释里的 howto 字样不算出路；汇总豁免收紧为「失败/未通过/未过：$计数」。
- Show me test 拆成 show-me-test.sh：注释里的 `#[test]` 不算；tests/ 只认 `.rs`；
  build.rs 也是代码；在默认分支上基准退到 HEAD~1，先提交再跑门禁不再「无对象可判」。
- lkmm：每条 Never 必须有同名 `-nofence` 配对对照，全局数一条 Sometimes 不再算数；
  静态检查前置到 herd7 探测之前；全部拒绝补 howto。
- i18n-sync / manifest：失败分支的 diff 诊断管道在 set -e + pipefail 下会把脚本
  中途带走（howto 与后续语言全丢）——补 `|| true`；三语同步前先验清单新鲜度；
  GLOSSARY.md 并入共享区同步。
- 新增 version-discipline.sh：改规范本体不抬 VERSION 直接红（原是提醒句）。
- selftest 泛化到全部门禁脚本：doc-lint / gate-lint / lkmm 样本目录 +
  show-me-test / version-discipline / manifest / i18n-sync 脚本化用例，共 54 例。

## 0.0.22 — 2026-09-02

- session-wrapup 增补「同一个仓里有没有别的会话在飞」一节；show-me-test 增补
  变异清单；test-discipline 增补「确定性模型 N 轮」「变异测试证明的是断言会红」；
  GLOSSARY 新增变异测试相关术语。

## 0.0.21 及更早

见 `git log --oneline`——每条提交信息都按「版本：改了什么」写。
