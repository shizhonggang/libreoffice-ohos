# RELEASE — 资产结构、打包与版本策略

> **发布状态：待源码与许可材料补齐，尚未公开发布。** 当前本地资产仅供验收；移除 lpsolve 不代表已履行全部第三方义务。完整源码获取入口、实际补丁集、第三方许可文本/版权声明与资源树清单仍须对账，文档和元数据补齐后统一重打资产及 SHA256SUMS；本轮不重打包。

本文件定义 `libreoffice-ohos` 的发布工程规格：产物怎么打、叫什么、里面有什么、怎么校验、tag 怎么起、版本号怎么走。目标读者是**发布执行者**（人或在 HPC 上跑脚本的代理），不是终端用户（用户看 `README.md`）。

> 现状（2026-11-28 15:40 订正）：DOCX→PDF 已在鸿蒙 PC 真机跑通 6/6（机制验证版，`../acceptance/device-native-20261128/`）；**交付版（干净树重建）已完成真机复测**：签名件 216,061,304 B、sha256 `1e0da8f5ca377fa771a6aa76910c8b786f07dd082fbeeaaff948f8f448102a21`、7/7 产物与参照逐对象一致（`../acceptance/device-delivery-20261128/`）。**发布候选：交付版已定版；lpsolve 合规轮产物（`7f90cc33…`，215,557,496 B）已出并通过本机 basic/long 冒烟，待 recalc 冒烟后定最终版**；正式发布仍待：最终版打包（**`--payload` 模式，自动排除 `bin/dsoffice.unsigned`**）、真实产物安装/校验/卸载演练、`BUILD-INFO.txt` 回填。`scripts/package-release.sh` / `scripts/verify-release.sh` 已可在交付版上直接跑。

---

## 1. 发布物总览

以下为未来 GitHub Release 的目标资产（当前尚待源码/许可补齐，未公开）：

| 资产 | 必需 | 说明 |
|---|---|---|
| `libreoffice-ohos-cli-<ver>-aarch64-ohos.tar.xz` | ✅ | 引擎二进制包（已签名静态 ELF `bin/dsoffice` + `lo/` 资源 + 文档）。**资产名固定含 `cli`/`aarch64`/`ohos` 三个搜索 token** |
| `libreoffice-ohos-<ver>-source.tar.gz` | ✅ | 源码形式包（补丁 + 修改说明 + 构建配方，MPL §3.2 的 Source Code Form 入口；**不含**上游 4.8 GB 源码树） |
| `SHA256SUMS` | ✅ | 上述两个资产的 SHA-256 清单 |
| `*.minisig` / `.asc` | ⬜ 可选（**建议首版就做**） | 对 `SHA256SUMS` 的签名（minisign/GPG）。见 §1.1 |

### 1.1 两种「签名」不要混（法务/安全语义）

| 层 | 机制 | 证明什么 | 不证明什么 |
|---|---|---|---|
| 可执行完整性 | 鸿蒙 `.codesign` 自签段（`FLAG_SELF_SIGN 0x10`，无证书/无设备绑定） | 该文件**自签后未被改动**（内核校验 Merkle 根，改 1 字节即 EPERM） | **不证明是谁构建的**；任何人拿到合法自签的二进制都能跑 |
| 发布者身份 | 对 `SHA256SUMS` 的 minisign/GPG 签名 + GitHub 仓库权限/TLS | 「这份资产由持有该密钥的人发布」 | 不证明构建过程无恶意（除非 reproducible build + 第三方复现） |

因此：`.codesign` 是**分发前提**（不签根本不能执行），不是信任锚。用户侧验证顺序应为：TLS/仓库 → `SHA256SUMS` → （若提供）minisign/GPG → 包内 `BUILD-INFO.txt` 的 `sha256_dsoffice` → 文件本身。

**不做**：不做 npm 包（`@deepseek-ai/libreoffice-kit` 的引擎包格式可作为将来可选项，但不在本次范围）、不做 HAP、不做 AppGallery、不做滚动 latest。

### 1.2 发布物料命名与可发现性（2026-11-28 拍板）

**命名（已定，不要改）**

| 位置 | 定名 |
|---|---|
| 仓库 | `libreoffice-ohos` |
| 发布资产 | `libreoffice-ohos-cli-<ver>-aarch64-ohos.tar.xz`（全小写连字符，**不驼峰**；文件名同时携带 `cli`/`aarch64`/`ohos` 三个搜索 token） |
| 命令 | `dsoffice`（不变） |

**① GitHub topics（发布时填）**

```
harmonyos  openharmony  libreoffice  office  cli  headless
docx  xlsx  pptx  pdf  converter  aarch64  musl  static
```

**② README 首段的关键词要求**（人们实际搜的是这些，自然命中，不要堆砌）

- 中文：鸿蒙 docx 转 pdf / 鸿蒙 office 引擎 / 鸿蒙 文档转换 命令行
- 英文：libreoffice harmonyos / headless office cli / docx to pdf arm64

首段应出现「LibreOffice headless for HarmonyOS」「鸿蒙 DOCX/PDF 转换引擎」「aarch64 静态单文件 CLI」这类组合，不能只写抽象介绍。**现状：已按此改写 `README.md` 首段并在英文摘要补 search terms。**

**③ 性能对比表（这类内容最容易被引用转贴；数据来源 `../acceptance/device-delivery-20261128/`）**

> **样本边界**：6 份历史机制版逐份单次 387–552 ms；约 370 ms（335–440 ms）及约 950 ms（914–986 ms）的后续复测只用 basic.docx（最终候选 7f90cc33 / 交付版 1e0da8f5 热态各 20 次、warmup、共用已初始化 profile；冷启 4 组新 inode）。long/表格/图片未在该轮重测；不能用 basic 推全部、推初始化地板或推新倍率。依据 `perf-coldstart/FINAL-PERF.md` §2/§3/§5/§8。

| 场景 | WASM 版 | 本原生版 |
|---|---|---|
| basic.docx（2 页，独立复测） | 历史中位 6.444 s | A/B 热态中位 372.1/370.6 ms（不据此更新倍率） |
| 24 页长文档 | ~6.9 s | 历史机制版单次 552 ms（本轮 A/B 未重测） |

**④ 商标声明（发布物料必须带独立一段；README 已有同名段落）**

> 本项目是**非官方构建（unofficial build）**，与 The Document Foundation 无隶属或背书关系。LibreOffice 是 The Document Foundation 的注册商标。

并**不得**出现「LibreOffice 官方鸿蒙版」这类措辞。

**⑤ 发布说明必须明示的裁剪（措辞待 rtti-impl 定稿，先占位）**

> lpsolve 移除导致 Calc 的 **Tools ▸ Solver** 中 lpsolve 后端消失；`DEPSSolverImpl` 非线性 swarm 求解器仍在。这是**许可证合规的有意裁剪**（配方 0050），不是缺陷。

背景：本产物是**改过的二进制**（**71 项**：本项目补丁 6 个 + kit 配方补丁 0001–0068 共 63 文件/229 hunk，两套编号有部分重叠；其中含 0049 RTTI 查表与 0050 lpsolve 移除），必须按 MPL-2.0 如实标注派生关系（见 `NOTICE`、`MODIFICATIONS.md`）。**注（2026-11-28 现状）**：`build-recipe/patches/` 目录目前到 `0049`；`0050`（lpsolve 移除）随 lpsolve 重建落地，编号与最终措辞以 rtti-impl 交付为准。

---

## 2. 二进制包内的目标目录结构（当前资产未满足全部条目）

```text
libreoffice-ohos-26.8.0.3-r1/
├── bin/
│   └── dsoffice                   # 静态 worker ELF（已签名；216,061,304 B；无 NEEDED/INTERP）
├── lo/
│   ├── program/                   # 引擎资源（--program-directory 指这里；可含 .so，非 worker 动态依赖证明）
│   ├── share/
│   ├── presets/
│   ├── readmes/
│   ├── LICENSE
│   └── NOTICE
├── install.sh                     # 安装/卸载 + wrapper 生成（MIT）
├── README.md                      # 用户门面
├── LICENSE                        # MPL-2.0 全文
├── LICENSE-MIT                    # 我们自有脚本/文档的许可证
├── NOTICE                         # 版权与来源声明
├── MODIFICATIONS.md               # MPL 修改说明 + 源码获取/重建
├── THIRD-PARTY-NOTICES.md         # 第三方组件清单（发布前必须从构建树生成完整版）
├── BUILD-INFO.txt                 # 目标规格，当前资产缺失；统一重打前补齐
└── VERSION                        # 目标规格，当前资产缺失；版本须与实际资产一致
```

> **布局变更（2026-11-28）**：早期规格沿用 `libreoffice-kit` 引擎包命名（`bin/libreoffice-kit` + `program/program/`，对应 `engine.executable` / `engine.programDirectory` 约定）。11-28 真机验收的交付产物改为 `bin/dsoffice` + `lo/{program,share,…}`，与 `prebuilds.json` 的 `bin/` + `program` 语义一致。**发布以新布局为准**；旧布局仅作历史保留（见 `RELEASE.md.bak-20261128`）。
>
> **体积口径（2026-11-28 15:40 订正，两个口径分开写）**
> - **交付版（发布候选）**：未 strip 2,434,910,832 B（`f91b9ca6549f534a…`）→ strip **216,052,144 B** → 自签 **216,061,304 B**，sha256 `1e0da8f5ca377fa771a6aa76910c8b786f07dd082fbeeaaff948f8f448102a21`（`.codesign` 段 4096 B、`--verify` VALID）。
> - **解包后裸载荷 = 294,247,571 B**（`du -sb` 实测：bin 216,061,304 + `lo/` 78,186,267；≈294 MB apparent，磁盘占用约 300 MiB；旧"≈308 MB"为混合单位近似）。
> - **发布 tar（脚本 `--payload` 模式实测，两版二进制分别验证）= 296,691,712 B（lpsolve 产物 `7f90cc33…`，215,557,496 B）／ 297,195,520 B（上一交付版 `1e0da8f5…`，216,061,304 B）**，≈296.7–297.2 MB；xz -9e 后 **63,773,368 B**（约 2 分 47 秒）。包内数据 ≈294.43 MB（bin + `lo/` 78,186,267 + 发布文档约 173 KB）+ 约 2.7 MB tar 头/填充；体积随二进制与包内文档微变（>100 字符路径多 GNU longname 头）。旧 staging tar 512,665,600 B 含 `bin/dsoffice.unsigned`（216,054,656 B）与测试 profile，**不是发布体积**；对测试 staging 直接重打实测 513,944,064 B——所以**必须**用 `--payload` 模式。
> - 注：tar 体积会随**包内文档内容**微变（本 tar 内嵌的就是本版文档）；该数是 `--no-compress` 未压缩 tar 的实测值。
> - **打包演练已通过（2026-11-28 15:45）**：该 tar 解包到 `../packaging/rehearsal-release-20261128/`，解包后 `du -sb` = **294,420,578 B**；`bin/dsoffice` sha256 与打包前一致（`1e0da8f5…`）、`--verify` VALID；basic.docx rc=0/2 页/26,791 B、long.docx rc=0/24 页/76,254 B，与交付验收 PDF **对象级规范化比对全匹配**（38/38、113/113 对象，仅时间戳不同）。
> - **结构化修复**：`package-release.sh` 新增 `--payload` 模式（从零建干净 staging：只拷 `bin/dsoffice` + `lo/{program,share,presets,readmes,LICENSE,NOTICE}` + 发布文档；禁止 `*unsigned*`/`*mech-*`/`profile*`/`out/`/`*.bak*`）、**签名断言**（`self-sign.py --verify` 非 VALID 拒绝打包）、**体积断言**（未压缩 tar >310,000,000 B 即报错退出）。`verify-release.sh` 同步接受新布局 `lo/program`（原只认 `program/`，会对新布局误报 error）。
> - **可复制的完整打包命令**（发布用；drill 加 `--no-compress --no-source`）：
> ```bash
> cd ~/Documents/libreoffice-ohos
> bash release/scripts/package-release.sh \
>   --payload ~/lo-dist-mech/device-stage \
>   --version 26.8.0.3-r1 \
>   --out ~/Documents/libreoffice-ohos/packaging/dist-20261128
> ```
> - `BUILD-INFO.txt` 的 `link_mode=static`/`sha256_worker` 必须与交付版签名件一致；机制验证版（`5a21f851…`，含 `[DIAG9]` 探针）的任何哈希不得填发布件。动态版（旧 sha256 `6278fd44…`）仅作历史候选。

约束：

1. **`bin/dsoffice` 与 `lo/` 必须保持同一包内相对位置**；worker **不按 exe 相对位置推导资源路径**（无编译期硬编码路径），调用方必须用 `--program-directory` 显式指向 `lo/program`。
2. **`bin/dsoffice` 的字节在签名后不得再变**。打包只读文件，不会改字节；但**严禁**在打包前/后对它跑 `strip`、`objcopy`、`upx`、`patchelf`。
3. `program/` 里**不允许**出现构建中间产物、`.git`、绝对路径软链、`*.o`。
4. 当前包内含两份 OpenSymbol `opens___.ttf`，须补齐对应许可与版权声明；额外字体由调用方合法提供（见 README §8）。
5. 顶层目录名 = `libreoffice-ohos-<ver>`（解包即得，不要多套一层）。

---

## 3. `BUILD-INFO.txt`：构建指纹（可追溯性）

每次构建生成，模板见 `BUILD-INFO.txt.template`。必填字段：

| 字段 | 例 | 用途 |
|---|---|---|
| `version` | `26.8.0.3-r1` | 与 tag/文件名一致 |
| `upstream` | `LibreOffice/core 26.8.0.3 @ bce0998afefdbc355585ca324285661a2170ba77` | 精确上游 commit |
| `patches` | `0016,0038,0046` | 与 `MODIFICATIONS.md` 对应 |
| `target` | `aarch64, HongMeng kernel 1.13.0 (OpenHarmony 7.0.0.115), musl` | 运行平台 |
| `link_mode` | `dynamic`（NEEDED libc.so + libfontconfig-lo.so）或 `static`（无 NEEDED/INTERP） | 决定运行时是否需要 `LD_LIBRARY_PATH` |
| `toolchain` | `zig 0.15.2 (clang 20.1.2, libc++20)` | 复现用 |
| `kit_contract` | `@deepseek-ai/libreoffice-kit 0.2.3 native helper (resolve schema 1)` | 契约对账基准 |
| `built_at` / `built_by` / `build_host` | `2026-11-27T..` / `step2 worker` / `sylogin` | 追溯 |
| `sha256_worker` | `1e0da8f5ca377fa771a6aa76910c8b786f07dd082fbeeaaff948f8f448102a21`（交付版签名件；若再重建则以新产物为准） | worker 文件哈希；与 SHA256SUMS 交叉核对。**不得填机制验证版（含诊断探针）的哈希** |
| `codesign` | `self-signed, FLAG_SELF_SIGN (0x10), no device binding` | 执行前提 |

> 校验 `sha256_dsoffice` 与 `SHA256SUMS` 里的 tar 包哈希是两件事：前者证明「包里的可执行文件就是那次构建/签名的那个」，后者证明「下载的包没被改」。

---

## 4. 文件名与 tag 规则

### 4.1 版本号：跟 LibreOffice 走，加我们自己的修订号

采用 **`<upstream-version>-r<revision>`**：

```
26.8.0.3-r1          ← 首个发布（上游 26.8.0.3，第 1 次修订）
26.8.0.3-r2          ← 同上游版本，重打补丁/换工具链/重签名后重发
26.8.0.3-r1-rc.1     ← 预发布（预发布标记放在最后，SemVer 风格）
27.2.0.1-r1          ← 上游升版
```

**为什么不用纯 semver `1.0.0`**：本产物的能力边界直接由上游版本决定（支持的过滤器集合、渲染保真度、已知 CVE 修复），调用方真正关心的是「这是哪个 LibreOffice」。用 semver 会把「上游 26.8 → 27.2 的格式行为变化」藏进一个 `major` 里，反而误导。`r<N>` 表达的是「同一上游版本的构建修订」，与 Debian 的 `-1`/`-2` 同义。

**为什么不叫 `libreoffice-kit-*`**：反向依赖 `@deepseek-ai/libreoffice-kit` 的命名会把发布节奏绑定到别人的发版上（CHARTER §2 已拍板不做）。

### 4.2 文件名

```
libreoffice-ohos-cli-<ver>-<platform>.tar.xz
```

- `platform` = `aarch64-ohos`（面向用户的平台标签）。真实构建三元组 `aarch64-linux-musl` 写进 `BUILD-INFO.txt`，**不进文件名**——避免用户把它当成「这是个 Linux 包」。
- 全小写、`-` 分隔、不含空格与 `+`（URL 友好）。
- 源码包：`libreoffice-ohos-<ver>-source.tar.gz`（`-source` 保留字，便于 GitHub 依赖分析工具识别）。

### 4.3 Git tag 与 Release

| 项 | 规则 | 例 |
|---|---|---|
| tag | 带注释 tag，`v` 前缀 + 版本号 | `v26.8.0.3-r1` |
| Release 标题 | `libreoffice-ohos <ver> (LibreOffice <upstream>, aarch64-ohos)` | `libreoffice-ohos 26.8.0.3-r1 (LibreOffice 26.8.0.3, aarch64-ohos)` |
| 预发布 | `-rc.N` 一律勾 **Pre-release**；不覆盖正式 tag | `v26.8.0.3-r1-rc.1` |
| 分支/提交 | tag 指向发布提交；构建产物由该提交 + 记录的补丁集合能重建 | — |
| 变更说明 | 固定四段：**兼容性**（契约/协议有无变化）、**修复**、**已知问题**、**校验信息** | — |

**不做** `latest` 浮动语义；不 force-push 已发布 tag；不发「同版本号不同内容」的包（要换包就 `r+1`）。

---

## 5. 打包流程（执行顺序）

```text
[1] 构建完成（HPC）
      ↓ 产物：静态 ELF + lo/ 目录
[2] 剥旧 .codesign（若有）→ self-sign.py 自签
      ↓ 此后 ELF 字节冻结（内核校验 Merkle 根，改 1 字节即 EPERM）
[3] 组装 staging 目录（§2 结构）+ 填 BUILD-INFO.txt
      ↓ 拷文档（README/LICENSE/NOTICE/MODIFICATIONS/…）
[4] scripts/verify-release.sh <staging>   ← 发布前自检（结构/架构/签名段/文档齐）
[5] 打 tar.xz + 源码包
[6] 生成 SHA256SUMS（对 [5] 的两个文件）
[7] 在真机（hishell 终端）解包安装 → 冒烟转换（见 §7 检查单）
[8] 上传 Release → 打 tag → 粘贴 SHA256SUMS
```

### 5.1 打 tar.xz（用脚本，不要手工 tar）

```sh
cd ~/Documents/libreoffice-ohos
bash release/scripts/package-release.sh \
  --payload <payload-root> \
  --version <ver> \
  --out <dist-dir>
```

- `--payload` 模式从零建**干净 staging**（只白名单拷贝 `bin/dsoffice` + `lo/{program,share,presets,readmes,LICENSE,NOTICE}` + 发布文档），自动排除 `*unsigned*`/`*mech-*`/`profile*`/`out/`/`*.bak*`。
- 脚本内含**签名断言**（`self-sign.py --verify` 非 VALID 拒绝打包）与**体积断言**（未压缩 tar >310,000,000 B 报错退出）。
- 产物：`libreoffice-ohos-cli-<ver>-aarch64-ohos.tar.xz`（drill 加 `--no-compress` 出 `.tar`）。
- 底层等价参数：`tar --sort=name --owner=0 --group=0 --numeric-owner --mtime='2026-01-01 00:00:00Z' -cf - libreoffice-ohos-<ver> | xz -9e -T0`（顶层目录仍是 `libreoffice-ohos-<ver>`，`cli` 只出现在**资产文件名**里）。

- `--sort=name --owner=0 --group=0 --mtime=...` 让相同内容产出相同包（可复现；也不泄露构建机用户名）。
- 必须保留可执行位（`tar` 默认保留）。**不要** `--preserve-permissions --same-owner` 之类会引入 uid 的选项。
- 解包验证：`tar -tvJf ... | head` 看 `bin/dsoffice` 权限含 `x`。

### 5.2 源码包（MPL 合规入口，体积小）

```sh
mkdir -p staging-src/libreoffice-ohos-<ver>-source
cp -a patches/ MODIFICATIONS.md NOTICE LICENSE build-recipe/ \
      staging-src/libreoffice-ohos-<ver>-source/
tar --sort=name --owner=0 --group=0 --numeric-owner -czf \
    libreoffice-ohos-<ver>-source.tar.gz -C staging-src libreoffice-ohos-<ver>-source
```

目标内容 = 上游精确 commit、全部实际补丁与配方的可获取集合；当前尚须补齐源码/许可并验证无断链，不能据此宣称合规已完成：

- `patches/`（全部补丁，含 `reference/` 里未应用的参考补丁，附说明）
- `MODIFICATIONS.md`（逐文件修改说明）
- `build-recipe/`（configure 参数、工具链版本、签名脚本接口）
- `NOTICE` / `LICENSE`

**不含**上游源码本体（那部分由 `git checkout <commit>` 获得，见 `MODIFICATIONS.md` §3）。

### 5.3 `SHA256SUMS`

```sh
cd <release-assets-dir>
sha256sum -b libreoffice-ohos-cli-<ver>-aarch64-ohos.tar.xz \
             libreoffice-ohos-<ver>-source.tar.gz \
  | LC_ALL=C sort -k2 > SHA256SUMS
```

- 用 `-b`（binary mode），避免 Windows 端按文本模式校验出差异。
- 只对**发布资产**算，不要把 `SHA256SUMS` 自己算进去。
- 校验：`sha256sum -c SHA256SUMS`（在资产同目录）。**`install.sh`/`verify-release.sh` 默认是严格模式**：SHA256SUMS 必须存在、必须含目标文件的**唯一、格式正确**条目（64 hex + 精确文件名），不允许 `--ignore-missing` 式放行；`--no-verify` 是显式自担风险开关。
- 发布说明里贴出 `SHA256SUMS` 全文（GitHub 附件可被替换，贴正文里便于交叉核对）。

### 5.4 组装脚本

| 脚本 | 作用 | 用法 |
|---|---|---|
| `scripts/package-release.sh` | 把 staging 打成 tar.xz + 源码包 + SHA256SUMS；产出 `dist/` | `scripts/package-release.sh --staging <dir> --version 26.8.0.3-r1 --out dist/` |
| `scripts/verify-release.sh` | 发布前自检：结构、ELF 架构、`.codesign` 段、文档完整性、SHA256SUMS 一致性 | `scripts/verify-release.sh <staging-or-dist>` |

两个脚本都**只做打包/校验，不编译**，可在构建机上跑，也可在真机上跑（`xz`/`tar`/`sha256sum` 在鸿蒙 brew 环境有）。

安全回归：`scripts/security-tests.sh` 覆盖版本遍历、prefix 注入、恶意归档（`..`/符号链接/hardlink/设备文件）、缺/错/重复 checksum、符号链接 target、缺 readelf、相对 `--out`、wrong-arch、unsigned 默认拒绝、外来软链、写 launcher 失败回滚等 **36 项**负例，必须全绿才算能进入发布检查。**注意这些测试用合成 ELF，不是真实引擎**；脚本对真实产物也还没做过一次完整演练。

---

## 6. 发布前检查单（必须逐条勾，缺一条不发）

**构建与签名**

- [ ] `readelf -h bin/dsoffice`：`Class = ELF64`、`Machine = AArch64`
- [ ] `readelf -d bin/dsoffice` 的 NEEDED 与 `BUILD-INFO.txt` 的 `link_mode` 一致（发布形态按静态：应为**空**；`readelf -l` 无 `PT_INTERP`。动态版旧口径见 §2 历史说明）
- [ ] `.codesign` 段存在（`readelf -S bin/dsoffice | grep -i codesign`），且**签名后无任何字节改动**（对比签名时记录的 sha256）
- [ ] `BUILD-INFO.txt` 的 `sha256_worker` 与实际文件一致
- [ ] 补丁集合与 `MODIFICATIONS.md` 一致（3 个：0016/0038/0046，或更新后的实际集合）

**可复现构建（未做完不得宣称可复现）**

- [ ] `build-recipe/` 在**干净 worktree** 上 `git apply` 全部补丁通过（已做过一次，需在发布提交上重做）
- [ ] 在 clean tree 上跑过一次 **configure + 全量重编**，产物 sha256 与发布物一致（或差异有解释）
- [ ] 工具链与依赖 tarball 的**下载地址 + sha256 已固化进配方**
- [ ] 重建耗时与资源（节点/核数/小时）写入 `BUILD-INFO.txt` 或 release notes

**功能冒烟（真机，系统终端 hishell）**

> **2026-11-28 15:40 订正**：机制验证版已在真机完成 DOCX→PDF **6/6**（`../acceptance/device-native-20261128/`）；**交付版（干净树重建）已复测通过**——7/7 产物与参照逐对象一致、逐份单次 381–529 ms、sha256 `1e0da8f5…`（`../acceptance/device-delivery-20261128/`）。下表冒烟项在交付版上已覆盖第 2/3/8 项；**仍须补做**：安装到 `$HOME` 的打包产物形态、表格重算、render-images、从发布 tar 解包后从零跑通。（2026-11-27 的「首次 basic DOCX→PDF SIGSEGV」已被取代，保留为历史。）

- [ ] `cat /proc/self/attr/current` = `u:r:hishell_hap:s0`（不是 `u:r:sh:s0`）
- [ ] 安装到 `$HOME` 下，`dsoffice` wrapper 能起进程（不崩、不 126、不 EPERM）；直接 spawn `bin/dsoffice` 同样能起（静态版无需 `LD_LIBRARY_PATH`）
- [x] 一份真实 docx → pdf 成功，PDF 页数与 WASM 基线一致（机制版与交付版均已过；交付版 7/7 逐对象一致）
- [ ] 中文文档无乱码（字体发现的回归哨兵）；同时检查 PDF 内嵌字体：`strings out.pdf | grep -o '/BaseFont */[A-Za-z0-9+,-]*'`，只有 `OpenSymbol` 说明 `--font-file` 没生效（原生 worker 的 `missingFonts` 恒为空，不可作判据）
- [ ] 表格重算（xlsx→xlsx）成功，公式保留
- [ ] 渲染 1 页出图成功（若实现 `render-images`）
- [x] 记录耗时/峰值内存，回填 `README.md` §11（机制版逐份单次 387–552 ms、峰值 RSS 138.9 MB；交付版逐份单次 381–529 ms。**basic 单输入复测口径**：热态 ~370 ms（实测区间 335–440 ms）、冷启 ~950 ms（区间 914–986 ms）、两版无可测差异（中位差 +0.4%，4 遍符号翻转），依据 `../perf-coldstart/FINAL-PERF.md`）

**合规**

- [ ] `LICENSE`（MPL-2.0 全文）与 `LICENSE-MIT` 都在包里
- [ ] `NOTICE` 里上游 commit / 派生来源 / 商标声明齐全
- [ ] `MODIFICATIONS.md` 与二进制实际补丁一致
- [ ] `THIRD-PARTY-NOTICES.md` 从真实构建树生成（不是骨架）
- [x] 社区补丁（AirWord，`patches/reference/airword/`）来源与许可已核对并写进 `NOTICE`：上游 gitcode `Andy88/Harmony-LibreOffice` commit `3c4c0a9a…`，补丁逐字节一致，按 MPL-2.0 处理（证据：`patches/reference/airword/PROVENANCE.md`）
- [ ] 源码包可解包，`MODIFICATIONS.md` §3 的重建步骤无断链

**分发**

- [ ] `SHA256SUMS` 覆盖两个资产、校验通过
- [ ] 发布说明写清「`.codesign` 只证完整性、不证发布者身份」，并给出身份验证方式（minisign/GPG 或仓库 TLS）
- [ ] 文件名/版本号/tag 符合 §4
- [ ] Release 说明含「兼容性 / 修复 / 已知问题 / 校验信息」四段
- [ ] README 里所有 `待验证` 已销项（或明确写进「已知问题」）

---

## 7. 版本与兼容策略

| 变化类型 | 处理 | 例 |
|---|---|---|
| 上游 LibreOffice 升版 | 新 `<upstream>-r1`；Release 说明写清格式/保真度差异 | `26.8.0.3-r1` → `27.2.0.1-r1` |
| 同上游版本重打补丁/换工具链/修复崩溃 | `r+1`；必须说明「是否需要重装」 | `-r1` → `-r2` |
| CLI 契约变更（破坏 kit 兼容） | `r+1` + Release 说明标 **BREAKING** + 保留上一版下载 | — |
| 只改文档/install.sh | `r+1`（包内容变了），或在同一 tag 的 release notes 里注明文档修订（**不覆盖已发布资产**） | — |
| 紧急安全修复 | `r+1`，优先发布，四段说明写清影响面 | — |

**保留策略**：不删除历史 Release（用户可回滚到上一个 `r`）；预发布（`-rc.N`）不承诺兼容，只用于内部验收。

---

## 8. 待定项（发布前需拍板）

1. GitHub 仓库的实际 owner/名字与 URL（README/NOTICE 里的 `<owner>` 占位）。
2. 是否随 Release 附带**完整生成源码树**（体积数 GB）——当前按「补丁 + 精确 commit + 配方」处理，见 `MODIFICATIONS.md` §3.1。
3. 是否做对 `SHA256SUMS` 的签名（minisign/GPG）与 CI 自动发布。
4. 是否额外发布 kit 引擎包格式（`prebuilds.json` + 目录结构）以便将来上游允许 ohos target 时直接接入——属 step4 之后议题。
