# Artifacts produced by this recipe (2026-11-27, job 66326633)

> **⚠️ 已被 2026-11-28 真机验收取代——历史记录，勿作发布依据**
>
> 下表是 11-27 构建作业 `66326633` 的产物清单，**不是发布件**：两个候选都**未签名**，当时**也未在真机跑通转换**。
> 11-28 的最新事实（**发布候选 = 交付版，机制版仅作历史**）：
> - **交付版**（干净树重建，发布用）：未 strip 2,434,910,832 B（`f91b9ca6549f534a…`）→ strip 后 **216,052,144 B** → 自签 **216,061,304 B**、sha256 `1e0da8f5ca377fa771a6aa76910c8b786f07dd082fbeeaaff948f8f448102a21`、`.codesign` VALID；真机复测 **7/7 产物与参照逐对象一致**、381–529 ms。证据：`../acceptance/device-delivery-20261128/`。
> - **机制验证版**（历史）：未 strip 2,434,925,776 B（`5a21f851…`）→ strip 后 **216,054,656 B** → 签名 216,061,304 B（sha `e87078b2…`；其未签名副本 216,054,656 B / sha `e0449ae9…` 已归档到 `~/lo-dist-mech/unpackaged/bin/dsoffice.unsigned`，不随发布包分发）；真机 DOCX→PDF **6/6**（387–552 ms）。证据：`../acceptance/device-native-20261128/`。
> - **体积三口径（2026-11-28 打包演练实测）**：解包后裸载荷 `du -sb` ≈ **294.25 MB**（bin + `lo/` 78,186,267；磁盘占用约 300 MiB；旧"≈308 MB"为 216 MB+92 MiB 混合单位近似）；**发布 tar = 296,691,712 B（lpsolve 产物）/ 297,195,520 B（上一交付版）**（`package-release.sh --payload` 干净 staging 实测；两版均已从解包目录跑通 basic/long，产物与验收 PDF 对象级规范化比对全匹配）；xz 后 63,773,368 B。含 unsigned 的旧 staging tar 才是 **512,665,600 B**，对测试 staging 直接重打实测 **513,944,064 B**——**staging 目录不是发布 staging**。详见 `../release/RELEASE.md` §2。
> - **重要**：下方 11-27 表格里的 static engine bin（216,027,488 B / `dd43955c…`）是**旧构建**，不是发布候选；交付版以上面第一行为准。
> 保留在原地（不移入归档目录）的理由：它是「这份 recipe / 这次 job 产出了什么」的溯源台账，与 recipe 文档互相引用；移动会断掉路径引用，且项目没有 `build-recipe/` 归档约定。标题已含日期与 job 号，加横幅足以防止误用。

## 历史清单（2026-11-27 状态）

| item | path (sylogin) | size | sha256 |
|---|---|---|---|
| static engine bin | `~/libreoffice-ohos/dsh-libreoffice-kit/packages/linux-arm64-ohos/bin/libreoffice-kit` | 216,027,488 B | `dd43955cb78edf67befa32319409ca0e2b00491ed009f0489277ce575ab552ed` |
| prebuilds.json | same `packages/linux-arm64-ohos/prebuilds.json` | 110,600 B | `99a06ffa15b749600706e360ff1fb99c5e39e90714ac7e3477f2e54a00f2a629` |
| whole package | `packages/linux-arm64-ohos/` | 231,805,807 B / 835 files | (per-file hashes inside prebuilds.json) |
| dynamic fallback (kept) | `~/libreoffice-ohos/artifacts/libreoffice-kit.dynamic-stripped` | 215,482,408 B | `6278fd442165d1987399570fb5c9cce97ce7e86cc04cd5bef75fb3bd5f697b45` |
| unstripped (debug) | `~/libreoffice-ohos/artifacts/libreoffice-kit.unstripped` | 2,431,686,800 B | (dynamic build, pre-strip) |

ELF facts of the static engine: `ELF64, AArch64, EXEC`; `DT_NEEDED` count = 0; `PT_INTERP` absent;
no `.codesign` section; stripped with NDK `llvm-strip` (2,434,828,008 B → 216,027,488 B at stage time).
**Not signed, not executed on the device.**（2026-11-27 状态，已被本页顶部横幅取代）
