# Folderis

Folderis 随 macOS 访达或 Windows 文件资源管理器显示文件处理面板。先选文件，再输入指令。能明确匹配的任务优先使用本地内置技能。未匹配的请求可能使用已配置的 AI，并提供文件上下文。敏感资料请先在无 API Key、无 CLI 后端的环境用副本验证。

## 安装与第一次运行

| 系统 | 安装包 | 操作 |
| --- | --- | --- |
| macOS 13+，Apple 芯片 | `Folderis-AppleSilicon.dmg` | 在“关于本机”确认芯片。把 Folderis 拖到“应用程序”，推出磁盘映像，从“应用程序”启动 |
| macOS 13+，Intel | `Folderis-Intel.dmg` | 同上。两种包的 Python、原生组件和媒体工具随架构区分 |
| Windows 10 / 11 x64 | `Folderis-Setup.exe` | 从系统托盘退出旧版，运行可信的已签名安装器。使用默认的当前用户安装目录，安装后打开资源管理器 |

正式完整包包含 Python 和核心依赖，Windows 版另含 .NET 桌面运行时。不要单独复制主程序。Windows 32 位和原生 ARM64 暂无对应包。macOS 抠图需 14+。Windows 音视频、语音转写等可能需要另装组件，文档转 PDF 可能需要 Word 或 WPS。先确认来源及下载需求。

1. 没有 AI 账号时选 DeepSeek，Key 留空继续即可使用内置技能。需要 AI 时再在设置中填写 Key，或选择已安装且已登录的 Claude Code、Codex 或 Cursor CLI。
2. Mac 在引导页按需允许“辅助功能”和“自动化 → 访达”。两项就绪后才能完成引导。Finder Sync 工具栏按钮是可选项。Windows 请完成引导，关闭引导窗口会退出，下次启动重新引导。
3. 打开普通本地文件夹，仅选一张 JPG 副本，输入“顺时针旋转 90 度”。应提示通过内置技能完成，生成 `原名_rotated.jpg`，重复执行生成 `原名_rotated_2.jpg`。批量输出放到新建的 `Output`、`Output_2` 等目录。
4. 面板没出现时检查 Mac 菜单栏或 Windows 托盘折叠区，点击“显示/隐藏面板”，再切回文件管理器。若系统报告开发者未知、签名无效或文件损坏，先停下并向提供方索取匹配架构的已签名包及校验值。保留系统安全设置。

**故障定位**　记录安装包名、系统版本、处理器、设置中显示的版本和构建号、操作步骤以及首个错误。不要仅以下载文件夹名判断版本。Mac 在“控制台”筛选 Folderis，另查 `~/Library/Application Support/FinderSidebar/error.log`。Windows 查 `%LOCALAPPDATA%\Sider\startup.log` 和 `error.log`，备用 .NET 安装器还写入 `%TEMP%\Folderis-Setup.log`。只分享脱敏后的错误片段。不要删除历史记录、密钥或用户配置目录。缺组件时用完整包修复，避免混用旧的 Python 或 skills。

## 开发与离线验证

从仓库根目录运行。下面使用已有的 Xcode、Python 和已准备好的同架构运行时，不需要安装新组件。`RUNTIME_SRC` 使用绝对路径，可以是完整 App 的 `Contents/Resources/runtime`，也可以是构建依赖目录，内含 `pyrt/python`、`ffmpeg`、`ffprobe`、`pngquant`。Intel 从 `pyrt-x64/python` 和 `intel/` 取依赖。缺依赖时先停止，不能把开发机的绝对路径打进安装包。

```bash
python3 scripts/bump_version.py --check
qa="$(mktemp -d)"
export RUNTIME_SRC="/Applications/Folderis.app/Contents/Resources/runtime"
ARCH="$(uname -m)" ./01-finder-sidebar/stage_runtime.sh "$qa/runtime"
py="$qa/runtime/python/bin/python3"
export PYTHONDONTWRITEBYTECODE=1 FOLDERIS_TEST_RUNTIME="$qa/runtime"
export FS_FFMPEG="$qa/runtime/bin/ffmpeg" FS_FFPROBE="$qa/runtime/bin/ffprobe"
test-fixtures/reset_test_folder.sh "$qa/Test Folderis"
(cd 01-finder-sidebar && swift test --scratch-path "$qa/swift")
PATH="$qa/runtime/python/bin:$PATH" "$py" -B -m unittest discover -s 01-finder-sidebar/tests
"$py" -B -m unittest discover -s test-fixtures/tests
python3 -B -m unittest discover -s win-explorer-sidebar/tests
"$py" -B test-fixtures/run_qa_macos.py --runtime-root "$qa/runtime" \
  --work-dir "$qa/Regression" --report "$qa/results.json"
```

最后一条命令自动重新复制测试素材，覆盖本地匹配、文件格式、同名碰撞、取消和原件保留。Vision / Core Image 需要正常的 macOS 桌面环境。验证包内技能时不要录屏或调用外部 AI。要比较同机耗时，用基线提交的脚本和当前脚本分别处理同一张图片副本。

```bash
git show e9a5017:01-finder-sidebar/skills/skills.py > "$qa/baseline.py"
"$py" -B scripts/benchmark_dispatch.py \
  "$qa/Test Folderis/Test Image/michail-sapiton-alCEnNmzhPE-unsplash.jpg" \
  --baseline "$qa/baseline.py" --runs 5 --unrelated 10000
```

脚本在临时目录内运行，每版先预热一次，然后交替计时。查看端到端中位数 `median_ms`。技能返回的 `timing_ms` 分为匹配、准备、子进程和结果解析，不含宿主 UI 和启动第一个 Python 进程的时间。文件收集只检查本次预留的新路径，批量任务只遍历本次新建的输出目录。

## macOS 打包

- `swift build` 和单独的 Xcode 工程构建只编译应用代码。开发机可设置 `OUTPUT_DIR` 为新目录、设置 `RUNTIME_SRC` 后运行 `01-finder-sidebar/build_app.sh`，生成不含扩展的 `Folderis.app`，需要本机 Developer ID。缺运行时时仅供开发，不要分发。
- 正式打包使用独立构建目录、Developer ID、已配置的公证凭据和 `dist/` 以外的运行时源。分别指定 `ARCH=arm64` 或 `ARCH=x86_64` 运行 `01-finder-sidebar/make_release_matrix.sh`，每次一种架构。该流程会签名、向 Apple 提交公证并装订票据。只有完成这些步骤并通过检查的 DMG 才进入 `Release/<构建号>/`。相同架构已有产物时停止，先核对版本。
- `SKIP_NOTARIZE=1` 只跳过公证，仍需签名和时间戳。旧的 `make_installer.sh` 只归档已经公证的完整 App，不再生成安装命令脚本。Windows 的离线构建、签名和真机检查见 [Windows 说明](win-explorer-sidebar/README.md)。

## 版本公告（更新提示）

两端更新提示走同一条轻量通道（产品决策 2026-07-30，替代此前的 Sparkle/NetSparkle 静默安装方案）：应用启动 20 秒后（此后每 24h）静默拉取

```
https://folderis-announce.folderis.workers.dev/announce.json
```

（Cloudflare Worker 静态托管，源码在 `announce/`；客户端可用 `FOLDERIS_ANNOUNCE_URL` 环境变量覆盖，测试用。）发现比本机新的版本号，就在面板顶部出温和横幅「新版本 X 已发布 → 前往下载」，点击用浏览器打开 JSON 里配置的网页；点「稍后」则该版本内不再提醒（下发更新的版本号后重新亮起）。不下载、不安装、无签名验签，AI 任务进行中横幅自动挂起。

**上传下载件（发新版时,先于公告）：**

DMG 传到公开仓库 [folderis-releases](https://github.com/imvanessali/folderis-releases) 的 Release,附件用**固定文件名**——官网下载按钮用的是 `releases/latest/download/Folderis-AppleSilicon.dmg` 永久链接,发新版链接不变：

```bash
cd Release/<构建号>
gh release create <构建号> --repo imvanessali/folderis-releases \
  --title "Folderis <构建号>" --notes "SHA256: $(cut -d' ' -f1 *SHA256*.txt)" \
  Folderis-AppleSilicon.dmg Folderis-macOS-AppleSilicon-SHA256.txt
```

**下发/撤回公告：**

```bash
# 编辑 announce/public/announce.json:
#   mac.version / win.version  比装机版本新才亮横幅(与构建号同格式,如 20260730.1)
#   mac.url / win.url          「前往下载」打开的网页
#   message.zh / message.en    可选自定义横幅文案,留空用默认「新版本 X 已发布」
./publish_notice.sh   # 校验 JSON → wrangler deploy → 回读边缘验证
```

撤回 = 把 version 改回线上已发布的版本号再跑一次；横幅在客户端下一轮检查时收起。发布机一次性准备只有 `npm i -g wrangler && wrangler login`。

## 统一版本号

macOS 与 Windows 的发布/工程版本由一个命令原子同步。先预览，再写入并校验：

```bash
python3 scripts/bump_version.py 1.2.0 20260731.1 --dry-run
python3 scripts/bump_version.py 1.2.0 20260731.1
python3 scripts/bump_version.py --check
```

应用版本接受 2–4 段数字；构建号必须是 `YYYYMMDD.N`。无效输入或任一目标
无法更新时不会留下半套版本修改，重复执行同一版本不会产生额外变更。
`announce/public/announce.json` 是发布后的公告开关，不属于构建版本源，仍在
上传发布件后通过 `publish_notice.sh` 单独下发。

## 工程结构

```
01-finder-sidebar/
├── Package.swift            # SwiftPM 构建核心 App（无需 Xcode）
├── build_app.sh             # 打包开发版 Folderis.app
├── HostApp/                 # 全部核心源码
│   ├── FinderWindowTracker  #   Accessibility API 轮询 Finder 窗口位置
│   ├── FinderContext        #   AppleScript 轮询当前文件夹 + 选中文件
│   ├── FloatingPanelController # 贴边悬浮面板（非激活式 NSPanel）
│   ├── ChatViewModel        #   聊天 + 文件附件 + 两种 API 协议
│   └── …
├── FinderExtension/         # 可选增强：Finder Sync 扩展（工具栏按钮）
├── project.yml              # XcodeGen 配置（仅扩展路线需要）
└── FinderSidebar.xcodeproj  # 已生成，含扩展 target，需完整 Xcode 编译
```

## 技术边界（PM 视角需要知道的）

- **macOS 不允许第三方把 UI 真正嵌进 Finder 窗口内部**。本方案是"两个窗口视觉贴合"：Accessibility API 以 0.35s 间隔轮询 Finder 窗口 frame，拖动 Finder 时面板有轻微跟随延迟，这是系统层面无法消除的。
- `FinderExtension/`（Finder 工具栏按钮）是可选锦上添花，必须用完整 Xcode 编译嵌入，且用户要在系统设置里手动启用扩展。核心体验不依赖它。

## 功能现状

- ✅ **文件与编码代理模式（类 Claude Code）**：当前 Finder 文件夹即工作目录。AI 拥有 10 个工具——`list_files` / `search_files`（正则全文搜索，跳过 node_modules/.git 等）/ `read_file` / `edit_file`（精确字符串替换，要求唯一匹配，修改文件的首选方式）/ `write_file` / `move_file` / `copy_file` / `trash_file` / `make_directory` / `run_command`，可自主多轮循环（上限 40 轮）完成搜索、读写、精确编辑、批量重命名、运行脚本、git、构建等任务；工具活动实时显示，**发送按钮在 agent 工作时变为停止按钮，随时可中断**。两种 Provider（Anthropic tool use / OpenAI function calling）都支持流式工具调用，代理循环、文件操作、编辑/搜索与 shell 执行均有独立测试覆盖。
- ✅ **命令执行确认机制（对齐 Claude Code）**：AI 每次想执行 shell 命令，面板会弹出橙色确认卡（显示完整命令 + 目的说明），你点"允许执行"或"拒绝"后代理才继续；命令以 zsh 在工作目录执行，输出上限 50KB、超时 120 秒强制终止；拒绝会如实回传给 AI 并要求它尊重决定。文件工具的路径仍锁死在绑定文件夹内；`trash_file` 只进废纸篓不做永久删除。注意：shell 命令本身不受文件夹沙箱限制（与 Claude Code 一致），确认卡就是安全闸门，看清命令再点允许。
- ✅ **DeepSeek 支持**：Provider 里直接选 DeepSeek，自动配好 `api.deepseek.com` + `deepseek-chat`，走 OpenAI 兼容协议，完整支持工具调用与代理循环。
- ✅ **自动压缩上下文**：会话字符数超过阈值时，自动把较早的对话调用模型摘要成要点、只保留最近若干轮，长会话不再撑爆上下文；压缩时对话流会显示"🗜️ 已压缩较早的对话"。
- ✅ **子代理**：AI 可用 `spawn_subagent` 把自包含的子任务外包给独立子代理（拥有独立上下文和文件工具，但不能执行命令或再派生子代理），只把结论回传，主上下文保持精简；子代理循环与 DeepSeek 路由已用 mock 端到端验证。
- ✅ 会话与文件夹绑定（每个 Finder 文件夹一份独立聊天记录，切换文件夹自动切换；流式回复中切走会安全取消）
- ✅ AI 在当前文件夹创建文件（工具直写为主；`create-file` 卡片作为工具不可用时的后备，支持子目录，拒绝 `../` 路径穿越）

- ✅ 流式输出（回答逐字显示，SSE 双协议解析已用本地 mock 服务器验证）
- ✅ 会话历史持久化（存于 `~/Library/Application Support/FinderSidebar/histories/`，纯文本，不含图片；菜单栏可"清空对话"）
- ✅ 图片视觉理解（jpg/png/gif/webp 直发，heic/tiff/bmp 自动转 JPEG；超过 API 5MB 上限的自动降分辨率压缩，用户无感）
- ✅ Finder 选中自动附到对话（手动移除的芯片在选中变化前不会被加回）
- ✅ 原生窗口镀铬（真实标题栏 + NSToolbar，圆角/阴影/高度与 Finder 由同一套系统渲染保证一致）
- ✅ 附件处理在后台线程（大图不卡 UI）
- ✅ 稳定开发者签名（重编译不再丢辅助功能授权）

## 已知待办

- 面板贴左/贴右可配置；多显示器边缘处理
- Markdown 渲染（当前纯文本显示回答）
