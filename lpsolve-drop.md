# lpsolve 5.5 能否从产物中剔除 —— 只读可行性调查

- 调查对象：`~/libreoffice-ohos/dsh-libreoffice-kit`（sylogin），Core `bce0998af`（26.8.0.3）
- 产物：`packages/linux-arm64-ohos/bin/libreoffice-kit`，216,027,488 B，sha256 `dd43955cb78…52ed`
- 构建目录：`.build/native-ohos-v6-zig`（其 `config.status --config` 为准）
- 只读：未改任何文件、未编译、未提交作业

## 0. 结论

**可以剔除，而且开关是现成的：`--disable-lpsolve`。** headless 的转换/渲染/重算路径不实例化
`solver` 服务，lpsolve 只服务 Calc 的「规划求解」对话框（GUI）与一个可选 UNO API 入口。
当前构建**没有**传这个开关：`config_host.mk:213 export ENABLE_LPSOLVE=TRUE`。

## 1. 依赖链（file:line）

构建/链接链：

1. `configure.ac:12407-12414` —— `if test "$enable_lpsolve" != "no"; then ENABLE_LPSOLVE=TRUE`；`:12433`
   `BUILD_TYPE="$BUILD_TYPE LPSOLVE"`（只有这里的条件成立，`external/lpsolve` 才会被构建）。
2. `external/lpsolve/Module_lpsolve.mk:11-15` —— 注册 UnpackedTarball / ExternalPackage /
   ExternalProject，产物 `liblpsolve55.a`。
3. `RepositoryExternal.mk:2549` `ifneq ($(ENABLE_LPSOLVE),)`；`:2577-2585` 静态链接分支给
   `liblpsolve55.a`（`$(if $(DISABLE_DYNLOADING),…liblpsolve55.a,-llpsolve55)`）；`:2592` 收尾。
4. `sccomp/Library_solver.mk`：
   - `:22` `gb_Library_set_componentfile(solver,sccomp/source/solver/solver,services)`
   - `:26` `$(if $(ENABLE_LPSOLVE),lpsolve)` —— **组件实现注册**
   - `:49-50` `gb_Library_use_externals(solver, coinmp lpsolve)`
   - `:54` `$(if $(ENABLE_LPSOLVE), sccomp/source/solver/LpsolveSolver)` —— 目标文件
5. `sccomp/source/solver/LpsolveSolver.cxx:80` 服务名 `com.sun.star.comp.Calc.LpsolveSolver`；
   `:181` "build lp_solve model"。

**唯一链接 lpsolve 的模块就是 `solver`（sccomp）**。搜索 `ENABLE_LPSOLVE` 的全部消费者只有：
`sccomp/Library_solver.mk`、`sc/common_unoapi_tests.mk`、`sc/Module_sc.mk:314`（UITest_solver）、
`sccomp/CppunitTest_*`、`RepositoryExternal.mk`、`scp2/InstallModule_calc.mk:21`——除 solver 库外
全是测试/安装清单，没有第二个业务模块链接它。

消费侧（谁会用 solver 服务）：

- `sc/source/ui/miscdlgs/solverutil.cxx:37` `SCSOLVER_SERVICE = "com.sun.star.sheet.Solver"`；
  `:54`/`:110` `createContentEnumeration(SCSOLVER_SERVICE)` —— 枚举/实例化求解器
- `sc/source/ui/miscdlgs/solveroptions.cxx:161` `ScSolverUtil::GetSolver(maEngine)`
- `sc/source/ui/miscdlgs/optsolver.cxx:143` `"modules/scalc/ui/solverdlg.ui"` —— Calc「规划求解」对话框
- `sc/source/ui/unoobj/solveruno.cxx:661` `ScSolverSettings::solve()`；`:869` `ScSolverUtil::GetSolver(getEngine())`
  —— 程序化 UNO API 入口（Basic/宏/外部客户端显式调用才会走）
- `sc/inc/SolverSettings.hxx:233` 把 `com.sun.star.comp.Calc.LpsolveSolver` 映射到 MS 的 Simplex LP 引擎码 "2"
- `configure.ac:14657` `libo_CHECK_EXTENSION([NLPSolver],…)` 在 `with_java != no` 时才启用 NLPSolver 扩展

链接进产物的直接证据：

- `workdir/CustomTarget/postprocess/services_constructors.list:67`
  `com_sun_star_comp_Calc_LpsolveSolver_get_implementation`（该文件共 798 条构造器，静态注册表）
- 产物二进制字符串命中：`lp_solve version` 2 行、`com.sun.star.comp.Calc.LpsolveSolver` 2 行
- 版本串源头：lpsolve 源码 `lp_simplex.c:2090`、`lp_params.c:317`（即许可盘点扫到的那条串）

## 2. headless 转换引擎是否需要它

**否（静态证据，高置信）。**

- 全部触发点都在 `sc/source/ui/` 下：`miscdlgs`（Solver 对话框/选项框）与 `unoobj`（UNO API
  `ScSolverSettings::solve`）。没有任何 import/filter/layout/recalc 代码路径创建
  `com.sun.star.sheet.Solver`。
- 原本"为什么要 lpsolve"的那个动机——NLPSolver **扩展**——本来就没编进去：实际 configure 传了
  `--disable-ext-nlpsolver` 且 `--without-java`（`engine/native/configure.mjs:34`）。它现在纯粹是
  sccomp 里一个**多余**的 C++ 求解后端。
- 残留不确定性（诚实边界）：本次是静态代码调查，未做运行时追踪；"转换时不实例化"未用 ltrace/日志实测。
  零成本确定性验证：按第 3 节重编后 `grep -a -c "lp_solve version" <bin>` 应为 0，再跑一次
  DOCX→PDF + render 回归即可闭环。

## 3. 有没有现成开关

**有，`--disable-lpsolve`，且已注册（不是野参数）：**

- 生成的 `configure --help` 第 2782 行：`--disable-lpsolve  Disable compilation of the lp solve solver`
- 声明处 `configure.ac:1672`（`libo_FUZZ_ARG_ENABLE(lpsolve, AS_HELP_STRING([--disable-lpsolve], …))`）
- 逻辑处 `configure.ac:12408`；上游还有更强的旁证：`--with-license=MPL`（MPL 子集）构建会
  **强制要求**传 `--disable-lpsolve`（`configure.ac:16169-16170`："Need to --disable-lpsolve"），
  说明"关掉 lpsolve 仍能完整构建"是上游支持的组合。

当前构建的实际状态（`.build/native-ohos-v6-zig`）：
- 传了：`--disable-ext-nlpsolver`、`--disable-coinmp`、`--disable-extensions`、`--without-java`、
  `--enable-customtarget-components`
- **没传** `--disable-lpsolve` → `config_host.mk:213 ENABLE_LPSOLVE=TRUE`
- 注意陷阱：`--disable-ext-nlpsolver` 只关 Python 的 NLPSolver 扩展，**不关** sccomp/lpsolve
  （这就是为什么关掉扩展后 lpsolve 仍在）。落点：`engine/native/configure.mjs:34` 的参数数组。

**sccomp/solver 组件本身没有开关。** `--enable-customtarget-components` 的"组件清单"不是手写表，
而是自动生成的：`static/Library_components.mk` + `static/CustomTarget_components.mk`
用 `solenv/bin/native-code.py -c postprocess/…/services_constructors.list` 生成
`static/component_maps.cxx`（全部已注册 component 构造器）。所以"从清单里删 sccomp"没有可用的
configure 旋钮，只能改 `sccomp/Module_sccomp.mk` / `Repository.mk`——**但不需要**，因为
sccomp 剩下的是 SwarmSolver（LO 自有遗传算法，MPL），没有许可问题。

### 关掉 `--disable-lpsolve` 的连带影响

- `solver` 组件仍在，`com.sun.star.sheet.Solver` 仍可枚举到 `SwarmSolver`（GRG 非线性/进化算法）。
- 失去：Calc「规划求解」里的 **Simplex LP (lpsolve)** 引擎。CoinMP 那条同类路径本来也已
  `--disable-coinmp` 关掉，所以等于 GUI 规划求解只剩启发式算法。
- headless：零影响。
- 重编注意：干净重建（避免陈旧 `workdir/UnpackedTarball/lpsolve` 与 `liblpsolve55.a` 残留在链接行），
  重编后重新签 `.codesign` / 重算 `prebuilds.json` 哈希。

## 4. 若决定保留：LGPL-2.1 §6 最小合规清单

依据条文（LGPL-2.1 §6，静态链接情形）：

1. **§6(a)(i)** 随包提供 Library 的完整对应源码：lpsolve 5.5 原版 tarball **+ 我们的修改**
   （`external/lpsolve/ccc.static`、`lp_solve_5.5.patch`，见 `build-recipe/patches/0001-…patch`）。
2. **§6(a)(ii)** 提供"使用该 Library 的作品"的**可重新链接形态**——条文允许"目标代码**和/或**源码"，
   所以提供完整可重放的源码 + 构建配方即可满足；但必须**真能重放**（当前 `build-recipe/README.md`
   自认 "has NOT been replayed from a clean tree"，这是合规缺口，不是法律论证问题）。
3. 随包放 LGPL-2.1 全文 + 版权声明 + "如何获取源码/如何重链接"的说明页。
4. 不必公开与该 Library 无关的自有代码。

一句话：**lpsolve 源码 + 我们的补丁 + 能重建可重链接同版产物的完整构建配方 + 许可证文本随包发布**
（静态链接下"给源码+构建脚本"成立，前提是配方真的可重放）。

## 5. 建议

**剔除。** 加一行 `--disable-lpsolve`（`engine/native/configure.mjs:34` 的参数数组），干净重编
（约 2 h，与现有重编流程同价），然后 `grep -a -c "lp_solve version" bin` 应为 0、跑一次
DOCX→PDF+render 回归。代价是 Calc GUI 规划求解少一个引擎（对本产品=转换/渲染/重算引擎，无关）；
收益是 LGPL 清单直接归零，不必再维护"可重链接"义务。
