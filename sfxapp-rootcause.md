# LibreOffice OHOS worker 的 SfxApplication 初始化缺口

远程仓库为 sylogin 上的 ~/libreoffice-ohos/dsh-libreoffice-kit。以下 LibreOffice core 路径相对于构建 Makefile 指定的 SRCDIR，即 .build/core-v1。现场寄存器和崩溃栈采用题述的已确证结果。

## 已核实

### 静态产物只有一份单例指针

对 .build/native-ohos-v6-zig/instdir/program/soffice.bin 实跑 nm -a -C，相关原始输出如下。

```text
000000000de3c9c8 b guard variable for SfxApplication::GetOrCreate()::theApplicationMutex
000000000de3c998 b g_pSfxApplication
0000000005ce57f0 t SfxApplication::GetOrCreate()
0000000005ce578c t SfxApplication::Get()
000000000de3c9a0 b SfxApplication::GetOrCreate()::theApplicationMutex
```

g_pSfxApplication 恰有一条定义，类型 b（本地 BSS），零条弱定义或额外本地定义。小写 t 为本地代码。两条额外的 b 是互斥量及其初始化 guard。include/sfx2/app.hxx:236–239 的内联 SfxGetpApp() 执行 return SfxApplication::Get();，nm 未列出独立的 SfxGetpApp 符号。该 ELF 的符号证据排除 (a) 所述重复定义。

### Worker 初始化和装载

- engine/native/worker.cxx:487–489 的 main 返回 execute({argv, argv + argc})。:431–448 分流输出，执行 parse(args)，convert 分支调用 convert(request)。:80–92 解析 --program-directory、--profile-directory 及输入输出路径。
- worker.cxx:230–234 依次执行 prepareEnvironment(request)、createOffice(request)、loadDocument(request, office.get())。:187–199 创建 profile 目录，设置 SAL_LOK_OPTIONS=unipoll、SAL_DISABLE_OPENCL=1、SAL_ACCESSIBILITY_ENABLED=0、LOK_HOST_ALLOWLIST=^$，并在该平台写临时字体配置及设置 FONTCONFIG_FILE。
- worker.cxx:10–16 的 DSH_STATIC_LOK 包装直接调用 libreofficekit_hook_2(program, profile)。:127–140、:209–216 传入 --program-directory 的原始字符串和 --profile-directory 转换所得的 file URL，检查返回值，再注册请求字体。
- worker.cxx:221–226 对输入 file URL 调用 documentLoadWithOptions(..., "Batch=true,EnableMacrosExecution=false")。desktop/source/lib/init.cxx:2974 调用 loadComponentFromURL。

### 谁创建 SFX，谁依赖它

- sfx2/source/appl/app.cxx:65–74 定义 static SfxApplication* g_pSfxApplication = nullptr;，Get() 直接返回它。:90–105 的 GetOrCreate() 在互斥量下执行 g_pSfxApplication = new SfxApplication; 和 g_pSfxApplication->Initialize_Impl();。:182 在析构时清空全局指针。
- 正常启动从 desktop/source/app/sofficemain.cxx:122 的 return SVMain(); 进入 VCL 启动。desktop/source/app/app.cxx:1303 的 Desktop::Main() 在 :1519–1521 通过 theGlobalEventBroadcaster::get(xContext) 加载 SFX。sfx2/source/notify/globalevents.cxx:147–153 中的 SfxGlobalEvents_Impl 构造执行 SfxApplication::GetOrCreate();。实际创建点是这条服务链。
- desktop/source/lib/init.cxx:8610–8629 的 hook 构造 LibLibreOffice_Impl 并调用 lo_initialize；:8142–8155 对无 preinit 的新 worker 选择 FULL_INIT。:8299–8312 初始化 UNO，并选择 svp 和 headless。:8314–8325 的显式 SfxApplication::GetOrCreate(); 只编进 IOS、MACOSX、_WIN32。
- init.cxx:8113–8119 读出 unipoll。:8404–8417 在非 unipoll 时调用 osl_createThread(lo_startmain, nullptr) 并等待 RequestHandler；:7737–7748 的 lo_startmain 调用 soffice_main()，进入正常的 Desktop::Main。unipoll 分支在 :8416–8417 只执行 InitVCL();，随后 :8423–8427 标记初始化成功。init.cxx:7752–7767 的 lo_runLoop() 也能进入 soffice_main()，其中先注册 poll/view 回调。worker.cxx:230–234 的 convert 在 LOK 返回后直接装载，未走该入口。
- sfx2/source/view/frmload.cxx:341–359 的 impl_determineFilter 无条件执行 SfxGetpApp()->GetFilterMatcher()，其后才按显式 FilterName 或探测 TypeName 查找。sfx2/source/appl/appmain.cxx:27–35 读取 pImpl->pMatcher，并按需构造 matcher。前置条件是 SfxApplication 已初始化，显式传 FilterName 也会经过同一解引用。

### 对三种假设的判断

(a) 所查 ELF 中只有一个全局指针定义。(b) 核实到的跳过条件是 unipoll 的分支和提前创建 SFX 的平台白名单。构建 config_host.mk:139、:208、:556、:767 分别记录 DISABLE_DYNLOADING=TRUE、ENABLE_HEADLESS=TRUE、OS=LINUX、USE_HEADLESS_CODE=TRUE。init.cxx:8314 的创建白名单不检查这些构建开关。sfx2/source/appl/appinit.cxx:135–151 的静态分支切换特殊字符函数的直接绑定与动态解析。补丁 0046 实际落在 bridges/inc/vtablefactory.hxx:35–58，控制 UNO 桥 vtable 映射；所查 desktop/source 和 sfx2/source 无 USE_DOUBLE_MMAP 引用。(c) worker 强制选择 unipoll，而 Linux/OHOS 的 LOK 启动分支没有在返回前建立 SFX。这解释了为何 API 初始化成功，随后在共享的 SFX 过滤器查找中崩溃。缺口位于 LOK 分支的初始化契约。

## 修复选项

1. 推荐在 desktop/source/lib/init.cxx:8416–8417 的 unipoll 分支中，在成功初始化 VCL 后调用 SfxApplication::GetOrCreate()，然后才标记 LOK 就绪。已有 sfx2/app.hxx include。vcl/source/app/svmain.cxx:283–308 显示已初始化时返回 true、SAL 创建失败时返回 false，成功创建时取得 YieldMutex。补上对失败返回的检查，沿用 init.cxx:8303–8304 的 return false 方式。sfx2/source/appl/appinit.cxx:186–189、:205–210 创建 Desktop 终止监听及应用状态，因此需验证 LOK 销毁路径。保留现有平台 VCL 初始化与锁释放分支，避免把 :8319–8322 的线程语义一并扩到 Linux。改动影响该分支的 LOK 调用方，使其提前承担一次 SFX 初始化成本。预期增量编译 desktop 的 init.cxx 所在对象并重新链接静态 worker，不涉及重编整个 core。
2. worker.cxx:209–218 在确认 LOK 句柄有效后、注册字体和加载文档前，对 OHOS 静态目标调用同一个 GetOrCreate()。范围限于该 worker，但需引入 core 私有 C++ 头文件和编译配置，建立额外的内部 ABI 耦合，并核对调用时的 SolarMutex 所有权。预期编译 worker 对象并重新静态链接。
3. worker.cxx:188 对目标平台明确取消 unipoll，走 :8408–8414 的已有 Desktop 启动路径。代码改动小，但引入 soffice 线程及 RequestHandler 就绪等待，改变初始化、线程和退出行为。预期编译 worker 对象并重新静态链接，适合在能验证完整生命周期时作为备选。

未运行改动后的构建、设备或 QEMU。修复效果、实际重编耗时及锁和退出行为属于待验证项。
