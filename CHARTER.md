# libreoffice-ohos 项目宪章（CHARTER）
版本 v1.4 · 2026-11-27 · 拍板人：用户 · 裁决：lead（session-d199b35a）；**v1.5 状态更新见 §8（2026-11-28）——阶段门本身未改，只回填履行状态**

## 0. 这份文件是什么
本项目的唯一权威上下文。任何会话/子代理接手前**先读本文件**；每完成一个 stage 更新「状态」节；与本文件冲突的口头/记忆内容以本文件为准（修改需用户拍板）。

## 1. 目标（一句话）
给 HarmonyOS PC（HAD-W24，OpenHarmony 7.0.0.115，aarch64，musl）造一个原生 LibreOffice 引擎（静态单 ELF + program 资源目录），以 spawn CLI 契约服务本机所有 AI/脚本；后续可选注册进 DSH（resolveEnginePackage）。

## 2. 已拍板决策（不可漂移，改动需用户确认）
- 定名 **libreoffice-ohos**（不改名）
- 定位：系统级通用引擎，**不是 DSH 专属**；DSH 集成后置（step4 之后、用户确认再做）
- 分发形态：**不做 HAP，改为 GitHub CLI 公开发布**（用户 2026-11-27 拍板）。产物 = aarch64 musl 静态单二进制 + program/ 资源目录，tar 包分发。
- **不给 dsh-libreoffice-kit 提 PR**（用户拍板：会把发布节奏绑到别人发版上）。集成走"自建 CLI 契约 = 实现 kit 现有契约"（convert 一组 + render-images 一组，支持 `--input-bytes` stdin 与 `--input-path` 旧式），任何 AI 直接 spawn 即可。
- 作业地：SJTU 超算 **sylogin（思源一号）**；pilogin 备选；armlogin=算力备选+ABI 探针实验场（不当主战场）
- 收尾：产物回本机自签（ohos-bst-light）试运行
- 引擎源码：上游 LibreOffice/core 26.8.0.3 @ bce0998a + DeepSeek patches（github.com/deepseek-ai/dsh-libreoffice-kit，MPL-2.0）；recipe 在该仓库与 npm 包 @deepseek-ai/libreoffice-kit-darwin-arm64 的 sources/ 内
- 形态：静态链接单 ELF + program/ 资源目录；CLI 契约对齐 libreoffice-kit（--program-directory/--output-path/--profile-directory/--max-output-bytes/--format/--recalculate/--font-file，stdin 输入，LD_LIBRARY_PATH=programDirectory）

## 3. 范围
**做**：headless 转换/渲染/重算引擎；薄封装脚本；契约文档；中文字体补装；（可选）DSH 钩子。
**不做**：GUI、UNO 编程接口、宏、Java、上游全量 soffice、给 DSH 上游提 PR。

## 4. 阶段与验收门槛（stage gate，不过门不进下一阶段）
- step0 HPC 环境+recipe+NDK 侦察+ABI 探针 → 验收：四交付齐全（环境/配方/NDK/计划）+探针结论+worklog 有账
- step1 工具链落地+configure 打通 → 验收：config.log 无致命 error、生成 Makefile、首个 target 编译启动；configure 命令固化入档
- step2 全量编译（sbatch）→ 验收：产出 bin ELF（file 确认 aarch64）+资源目录齐+sbatch 日志零 error
- step3 回本机签名试运行
  - **入口条件（缺一不测）**：
    - flushCode 直调补丁（`cpp2uno.cxx:583-590`，把 `dlsym(RTLD_DEFAULT,"__clear_cache")` 改为直调 `__clear_cache`）**已应用并验证**——判据是 `dsoffice` 启动不再在首个 vtable flush 时 `pc=0` 崩
    - 二进制**已签名**（流程固定：剥旧 `.codesign` → `self-sign.py` → **此后不得改任何字节**）
    - 运行位置 `$HOME` 或 `~/Download`，**从系统终端 hishell 执行**（不是 hdc shell）
  - **验收判据**：
    - 真 docx → pdf 成功产出
    - 页数与 WASM 基线一致
    - 耗时显著低于 WASM 地板（~6s/次），记录实测数字
      - **【订正 2026-11-28，实测】"~230 ms/页"不得用作验收判据**：`step3-prep/baseline/BASELINE.md` 对 6 份文档中位数做最小二乘，斜率 SE=16.6、**95% CI ≈ −17.2…+74.8 ms/页（含 0）**，已明确"230ms/页 在本测试集不成立"。判据改为"**单次端到端显著低于同机 WASM 区间（本批 WASM 中位 5,982–6,897 ms/次）**"；原生真机实测 6 份 387–552 ms，成本主要是约 0.4 s 的一次性初始化地板，**不外推每页成本**。证据：`acceptance/device-native-20261128/README.md`、`step3-prep/baseline/BASELINE.md` §3
    - 记录 `/system/fonts` 下字体发现是否正常（若需自带 fontconfig conf 则一并记录方案）
  - **为什么必须写进去**：不打补丁的产物 100% 崩在 `pc=0`，而且崩相**极像 W^X 失败**。不写清前置条件，将来接手的人会拿未打补丁的产物去测、然后误判成内核限制，一天就没了。
- step4 封装+文档+字体+（可选）DSH 钩子 → 验收：薄封装一行命令转换成功；契约文档落 .shared/knowledge/；missingFonts=0；（可选）office_render 走原生引擎。集成形态已定：**自建 CLI = 实现 kit 现有契约**（convert + render-images 两组，支持 `--input-bytes` stdin 与 `--input-path`），任何 AI 直接 spawn——不是"做 kit 插件"

## 5. 关键事实库（含证据指针）
- WASM 引擎实测：地板 ~6s/次（worker 重实例化）；字体必须显式 /system/fonts（默认命中 emoji 注册失败）；中文字体缺 2/6 → 装 ~/.local/share/fonts（证据：2026-11-27 office-recon 回报）。**【订正 2026-11-28，实测】原文"~230ms/页"作废**：`step3-prep/baseline/BASELINE.md` 拟合斜率 95% CI 含 0，"在本测试集不成立"；只保留"~6s/次地板"这一条。
- **原生引擎真机结论（2026-11-28，新增）**：静态交付版真机 DOCX→PDF 6/6（页数 2/2/2/3/3/24、387–552 ms、冷启 1,173 ms、峰值 RSS 138.9 MB）；耗时对比 WASM 同机 5,982–6,897 ms/次 ⇒ 快 11–16×。证据：`acceptance/device-native-20261128/`、`acceptance/device-delivery-20261128/`、`release/README.md` §11。
- 原生引擎契约：darwin 版=148MB Mach-O 静态单文件 bin/dsoffice + program/ 资源（证据：npm pack darwin-arm64 解剖）
- 集群：三登录节点共享 slurmdbd(sjtupi)，home 三套独立 FS（dssg/lustre/vault）；本地↔HPC 官方传输走 sylogin dssg；重编译用 sbatch 不用 srun；登录节点 /tmp 节点本地 → 一切放共享 HOME
- 本机：沙箱 /tmp 可写不可执行（运行放 $HOME）；二进制必须签名（ohos-bst-light 自签成熟）；brew 生态=ohos 原生用户态可行的日常证据（120 formula 在跑）
- 本机现状：DSH office 三件套走 WASM（musl 无原生包）；WPS 12.1.3 在装（GUI 人眼用）
- 架构判据：构建边界在 ABI/libc 不在 ISA；异构 host（x86_64）让双世界构建错误更响更安全
- 计算节点无外网：所有下载（NDK/LLVM/补丁/tarball）必须在登录节点完成再提交作业；外部 tarball 149/149 已预取于 sylogin ~/libreoffice-ohos/tarballs/（sha256 全过）
- NDK v7.0 的 clang=15.0.4，LO 26.8 配方要求 clang≥18（config.log:465 实测拒绝）
- config.sub 不识 ohos（config.sub:1773 拒收）
- **W^X 结论按上下文分裂**：在本机 `u:r:hishell_hap:s0`（系统终端 hishell 派生，uid 20020100）内，**匿名 mmap RWX 与 mprotect RW→RWX 均成功**（实测真跑生成代码），**UNO 桥主路不需要静态化补丁**。社区"全禁"结论仅适用于 appspawn app 沙箱，**不适用于我们的 CLI 场景**。
- **文件背书 PROT_EXEC 与 memfd+PROT_EXEC 全禁**（EACCES 13）⇒ `USE_DOUBLE_MMAP` 兜底无效（但 LO 主路不依赖它）。
- **唯一必打的运行时补丁**：`gcc3_linux_aarch64/cpp2uno.cxx:583-590` 的 `dlsym(RTLD_DEFAULT,"__clear_cache")` 无 NULL 检查，静态链接下 `dlsym` 对所有符号返 NULL ⇒ 首个 vtable flush `pc=0` 秒崩。**zig 的 compiler_rt 带此符号可直调；NDK libc.a 无此符号**（⇒ 这是选 zig 的硬理由）。
- `__OHOS__` 静态桥补丁 0044 降级为"仅 HAP 上下文需要"，当前路线不启用。
- **签名机制（分发的前提）**：鸿蒙 ELF 必须有 `.codesign` 段才能执行。段 = ElfSignInfo(8B)+FS-verity descriptor(256B)+SHA256(descriptor)(32B)，`flags=0x10 FLAG_SELF_SIGN`，**不含密钥/证书/UDID，不绑设备**；内核校验 Merkle 根（改动 1 字节即 EPERM）。同输入两次签名逐字节相同 ⇒ **可在 HPC 用纯 Python 离线签**。三态可区分：无段=EACCES、有段但被改=EPERM、有效=可跑。
- **入口矩阵**：系统终端 hishell（=DSH shell 同源）= 能执行 + RWX 可用 + 文件背书 exec 可用（仅限已签名文件）；`hdc shell`（`u:r:sh:s0`）= 不能执行（只认 `*_exec` 标签，与签名无关）。**分发承诺范围限定系统终端 hishell**。
- **toolchain 定案维持 zig 0.15.2 / clang 20.1.2 / libc++20 / `-target aarch64-linux-musl` 静态**；NDK 路线虽可用（brew llvm 23.1.1 + NDK26 sysroot 能出可运行静态 ELF）但**缺 `__clear_cache`**，不作为主线。
- **本机其他内核限制**：`clone3`=SIGSYS(31) 杀进程；`getpwuid(uid)`=NULL；`/etc/fonts` 缺、`/system/fonts` 有 263 字体含 CJK TTC ⇒ 必须自带 fontconfig + 自定义 conf。
- **kit 机制**：包真名 `@deepseek-ai/libreoffice-kit` v0.2.3；原生包只覆盖 4 平台（darwin/win32×arm64/x64），**Linux 也走 WASM**；`resolveEnginePackage` 是公开钩子但 `platformTarget` 硬算，openharmony → undefined。kit 对原生引擎只做 `spawn(executable, argv)`。

## 6. 风险登记册与对策
1. NDK Linux x86_64 不可得 → 退 musl-cross/zig cc（可行性由 ABI 探针判定）
2. 双世界构建混乱（host 工具 vs target）→ sylogin 异构 host 让错误响亮；逐个修并记录
3. musl 静态链接个别库（NSS/curl/iconv）→ bundled 依赖+砍非必要功能
4. ohos 内核 syscall 运行时差异 → ABI 探针先行；step3 暴露则逐个修补
5. R5 签名完整性——交付前签好名后**不得再改任何字节**（改则 EPERM）。发布流程必须固定为：编译 → 剥旧 `.codesign` → self-sign.py → 打包 → 发布。
6. R6 NDK clang 15<18 → 对策：首选自备 LLVM18/19（linux-x86_64 官方包）+ --target=aarch64-linux-ohos + NDK sysroot；备选评估放宽检查
7. R7 config.sub 不识 ohos → 对策：正规补丁加 ohos 或换 gnulib 新版 config.sub；参考社区 Harmony-LibreOffice 的 build scripts
8. `clone3` SIGSYS 会让依赖它的库整进程被杀。
9. 字体缺失（系统无 `/etc/fonts`，需自带 fontconfig conf）。
10. `getpwuid` 返 NULL，依赖它的代码要兜底（次要）。
11. 上下文漂移 → 本宪章 + key 指针 + stage gate + 子代理新开制。

## 7. 工作纪律（防走偏）
- 主会话（lead）只做裁决/验收/派活；执行一律子代理；子代理开工前必读本案
- 每 stage 原则上新派代理（避免单会话上下文膨胀）；HPC 侧记账按 hpc-worklog 规范
- 大产物落盘给路径，回报 ≤20 行；每个 stage 结束更新本文件「状态」节
- 任何偏离本案的「顺手优化」必须先回主会话裁决
- sbatch 资源政策（用户 2026-11-27 拍板）：编译/测试作业一律 -N1 --cpus-per-task=64 --mem=0 --exclusive（整节点独占）；configure 冒烟走 debug64c512g（1h）；全量编译走 64c512g 申请 ≥24h；迭代类任务（configure 变体/下载/探针）并行扇出提交，不串行排队。

## 8. 当前状态

> **【§8 状态更新 · 2026-11-28 15:40】** 以下阶段门为立项/推进时的原始记录，**判据与历史条目一律保留不改**；本段只回填履行状态：
> - step2：**已完成**（zig 编出完整 LO 产物，静态单 ELF + `lo/` 资源目录）。
> - step3：**已过门（真机验收通过，2026-11-28）**——flushCode 补丁+签名后真机 DOCX→PDF 6/6（页数 2/2/2/3/3/24、387–552 ms、冷启 1,173 ms）；RTTI 基类捕获问题由补丁 0049（构建期 247 类型查表，gdb `TARGET_CAUGHT`）修复。证据：`acceptance/device-native-20261128/`、`rtti-impl/README.md`。交付版（干净树，签名件 216,061,304 B、sha256 `1e0da8f5…`）真机复测 7/7 产物逐对象一致：`acceptance/device-delivery-20261128/`。
> - step4：**进行中**（封装+文档+发布准备）——`release/` 全套文档与脚本已就绪，包布局 `bin/dsoffice`+`lo/{program,share,presets,readmes,LICENSE,NOTICE}`；待办：定版打包、真实产物安装/校验/卸载演练、字体与 `missingFonts` 收口。
> - 判据订正：§4 step3 的"~230ms/页"已按 `BASELINE.md` 实测标注作废（见 §4/§5 订正段），不再作为验收门槛。
> - 原记录（保留供追溯）：

- [完成·验收通过] step0（lo-ohos-step0：RECON.md 在 sylogin ~/libreoffice-ohos/；四交付+worklog 齐）。ABI 探针结论：glibc 静态判死（本机=HongMeng Kernel 1.13.0，glibc init「kernel too old」abort exit=134）；musl 静态未被探针判死；armlogin 仅 musl 形态作备胎。NDK 镜像确认可达（openharmony-rs/ohos-sdk v7.0 分卷 / 华为云 3.38GB）。
- [完成] step1——M1 管线全通（静态/动态 hello 交叉→签名→运行 exit=42）、NDK 落地、构建环境就绪、configure 两阻塞已定位
- [进行中] step2（lo-ohos-step2 · M3：验证 zig 能编出完整 LO 产物；产物待补丁，不可用于验收）
- step3 验收条件更新（v1.3）：不是"能不能跑"，而是"打 flushCode 补丁 + 签名后能否真跑出 docx→pdf"
- 待启动：step3-4
- 更新日志：v1.0 2026-11-27 立项；v1.1 2026-11-27 step0 过门、新增资源政策（用户拍板）；v1.2 2026-11-27 step1 过门、新增 R6/R7；v1.3 2026-11-27 分发定案（GitHub CLI 公开发布、不提 kit PR）+ W^X 结论按上下文分裂改写 §5 + R5 重写为签名完整性；v1.4 2026-11-27 §4 step3 改两段式门槛（入口条件+验收判据，lead 裁决）+ step4 集成形态同步；v1.5 2026-11-28 §8 回填 step2/step3 过门（RTTI 修复+真机 6/6）、§4/§5 标注撤 230ms/页 口径（判据未改）
