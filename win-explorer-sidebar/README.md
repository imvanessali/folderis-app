# Folderis Windows 版

目标为 Windows 10 / 11 x64。正式安装包包含 .NET 8 桌面运行时、嵌入式 Python 3.12 和核心 Python 依赖。普通用户无须配置 SDK、Python 或系统 PATH。首次使用与故障排查见[主说明](../README.md)。

## 在 Windows 上验证

1. 从托盘退出旧实例。使用已签名的 `Folderis-Setup.exe`，以普通用户安装到默认的 `%LOCALAPPDATA%\Programs\Folderis`。请勿选已有个人文件的目录。安装后从开始菜单启动。
2. 新用户首启时，在 DeepSeek Key 页来回切换“返回”和“继续”。可以留空 Key 完成引导。完成后托盘和面板应仍然存在。点关闭取消引导则应正常退出，再打开重新引导。
3. 用有空格及中文名的文件夹，选一张 JPG 副本要求顺时针旋转 90 度。检查同名版本、相邻未选文件和原件。关闭后重开，再试一个批量任务和一次取消。检查 `%LOCALAPPDATA%\Sider\startup.log` 中的构建号与运行时位置。
4. `runtime` 位于主程序 `Folderis.exe` 同目录。安装版校验脚本、目录和版本摘要。损坏时从完整安装包修复。配置、对话、日志和可选组件在 `%LOCALAPPDATA%\Sider`。可选组件需单独确认后才下载。备用 .NET 安装器更新时将旧程序目录保留为同级 `.previous-*`，日志位于 `%TEMP%\Folderis-Setup.log`。

## 构建和测试

工程固定 .NET 8.0.4xx SDK。Windows 可用 `dotnet build src/Sider/Sider.csproj -c Release --no-restore` 检查已还原项目。单独编译不含完整运行时。macOS 上的交叉编译不能验证 WPF 窗口生命周期、Explorer COM、DPAPI、SmartScreen 或安装/卸载。请在 Windows 真机执行上述检查。

以下命令在项目根目录执行。使用独立的构建副本，因为脚本会重建 `dist/` 暂存产物、刷新运行时缓存。提前准备 .NET SDK、缓存的 win-x64 运行时包、NSIS、`win-explorer-sidebar/runtime-cache/win-x64/runtime` 及对应的缓存标记。不要在已有安装目录内构建。

```bash
python3 -B -m unittest discover -s win-explorer-sidebar/tests
python3 scripts/bump_version.py --check
cd win-explorer-sidebar
FOLDERIS_OFFLINE=1 FOLDERIS_TEST_BUILD=1 INSTALLER_MODE=nsis ./build_release.sh
```

离线模式禁用在线 NuGet 源，拒绝缓存缺失时联网准备 Python，也拒绝网络时间戳签名。可用 `DOTNET` 指定 SDK 可执行文件。备用安装器用 `INSTALLER_MODE=dotnet`。构建会校验 x64、桌面运行时、程序集版本、Python 标准库、核心包及技能内容。安装包保留在 `dist/`。未设置离线模式时，构建脚本可能下载依赖。

## 发布签名（Authenticode）

未签名的安装器和应用会触发 Unknown Publisher / SmartScreen 警告（2026-07-23 QA D3）。
`build_release.sh` 支持在 macOS 上用 [osslsigncode](https://github.com/mtrojnar/osslsigncode)
（`brew install osslsigncode`）对内部 `Folderis.exe` 及安装器签名：

```bash
export FOLDERIS_SIGN_PFX=/path/to/codesign.pfx     # 代码签名证书
export FOLDERIS_SIGN_PASSWORD=…                     # 证书密码（可选）
export FOLDERIS_SIGN_REQUIRE=1                      # 正式发布：缺证书直接失败
./win-explorer-sidebar/build_release.sh
```

时间戳服务器默认 `http://timestamp.digicert.com`，可用
`FOLDERIS_SIGN_TIMESTAMP_URL` 覆盖。未设置证书时脚本会构建成功但在结尾输出
显著的未签名警告，只保留本地暂存产物。正式签名构建按实际构建号写入仓库的 `Release/<构建号>/`，已有同名产物时停止。

## 版本公告（更新提示）

> 产品决策(2026-07-30):砍掉 NetSparkleUpdater 静默下载安装方案,
> 改用与 macOS 端同一条轻量公告通道。原因:静默安装链路需要 R2/域名/
> 签名密钥/真机冒烟一整套基建,而公告横幅零基建、发布者完全可控。

机制(与 macOS 端 `AnnouncementManager` 同一套约定与 JSON 格式):

- 启动 20 秒后(此后每 24h)拉取
  `https://folderis-announce.folderis.workers.dev/announce.json`
  (`FOLDERIS_ANNOUNCE_URL` 环境变量可覆盖,测试用);
- `win.version` 比装机构建号(`ProductInfo.Build`,如 20260727.4;本地 dev 构建按 0 处理)新 → 面板顶部横幅
  「新版本 X 已发布 → 前往下载」,点击用默认浏览器打开 `win.url`;
- 「稍后」把版本号记进 `%LOCALAPPDATA%\Sider\announce.dismissed`,
  该版本内(含重启)不再提醒,下发更新的版本号后重新亮起;
- 不下载、不安装、无签名验签;AI 回复期间横幅自动挂起,空闲再出现;
- 断网/JSON 坏了/公告撤回:静默,不打扰用户;日志落
  `%LOCALAPPDATA%\Sider\announce.log`。

实现:`src/Sider/AnnouncementService.cs` + `MainPanel` 顶部横幅。
下发/撤回公告的操作见仓库根 README「版本公告」一节(`publish_notice.sh`)。

### 本地测试(伪造公告)

```bash
cd /tmp && mkdir -p fake && cat > fake/announce.json <<'JSON'
{ "win": { "version": "99999999.9", "url": "https://example.com" } }
JSON
python3 -m http.server 8900 --directory fake &
FOLDERIS_ANNOUNCE_URL=http://localhost:8900/announce.json Folderis.exe
```

约 20 秒后应出现横幅;点「前往下载」开浏览器;点「稍后」后重启不再提示,
把 version 再调大一档会重新亮起。
