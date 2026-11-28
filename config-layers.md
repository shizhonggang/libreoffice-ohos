# LibreOfficeKit 静态构建的配置层

## 已读源码

行号基于 HPC 的 `.build/core-v1`。v6 的 `.build/native-ohos-v6-zig/config_host.mk:648` 将该目录指定为 SRCDIR，434–440 行定义 program / share 布局。

### 层清单

`instsetoo_native/CustomTarget_setup.mk:49–66,137,160` 生成两个入口。v6 安装产物 `instdir/program/sofficerc:20` 与 `instdir/program/fundamentalrc:2,6` 中的关键值如下（层清单节录）。

```ini
URE_BOOTSTRAP=${ORIGIN}/fundamentalrc
BRAND_BASE_DIR=${ORIGIN}/..
CONFIGURATION_LAYERS=xcsxcu:${BRAND_BASE_DIR}/share/registry res:${BRAND_BASE_DIR}/share/registry …
```

`comphelper/source/misc/configurationhelper.cxx:39–68` 获取默认 provider 并打开 ConfigurationAccess。`configmgr/source/configurationprovider.cxx:252–263` 在打开访问对象时调用 `Components::getSingleton(context_)`。`configmgr/source/components.cxx:224–229,122–125,499–506` 使用进程级 singleton，并展开层清单。

```cpp
OUString conf(expand(u"${CONFIGURATION_LAYERS}"_ustr));
int layer = 0;
// 跳过空格后
if (i == conf.getLength()) {
    break;
}
```

`components.cxx:750–785,825–828,865–885` 用 OSL 枚举 .xcd，并读取 schema、data、res 子目录。旧 profile 迁移查找 user/registry/data。UNO 的 .rdb 由 unorc 中 UNO_SERVICES / UNO_TYPES 指定，由 `cppuhelper/source/defaultbootstrap.cxx:34–59` 加载。

### 入口与缓存

- `engine/native/worker.cxx:10–18` 的静态 lok_init_2 直调 libreofficekit_hook_2。该 hook 在 `desktop/source/lib/init.cxx:8791–8808` 调 lo_initialize，其首次或 preinit 路径在 8310–8315 行调用 initialize_uno。该函数在 7701–7712 行设置 `rtl::Bootstrap::setIniFilename(aAppProgramURL + "/" SAL_CONFIGFILE("soffice"))` 后创建 UNO context。install_path 指向 program 目录。8242–8243 行在指定 profile 时设置 UserInstallation 和 BRAND_BASE_DIR。静态 Linux 宏分支另外用 BRAND_BASE_DIR 定位 unorc，见 `cppuhelper/source/paths.cxx:55–84`。
- `desktop/source/app/sofficemain.cxx:66–76,122` 先调用 extendApplicationEnvironment，再进入 SVMain。`tools/source/misc/extendapplicationenvironment.cxx:51–84` 查 URE_BOOTSTRAP，缺省按 osl_getExecutableFile 的同目录拼 fundamentalrc，再设置环境变量。Desktop::Init 在 `desktop/source/app/app.cxx:476–484` 创建 UNO 服务管理器，实际调用见 `desktop/source/app/appinit.cxx:67–87`。LOK 多线程也会走 soffice_main，unipoll 在 `desktop/source/lib/init.cxx:7748–7758,8415–8435` 直接 InitVCL。
- `sal/rtl/bootstrap.cxx:235–263` 在无显式 rc 路径时，先查命令行 INIFILENAME，再按可执行文件名推导 rc。423–463 行分别缓存全局 handle 和由 URE_BOOTSTRAP 打开的 fundamental handle。528–538 行从当前 rc 路径计算 ORIGIN。564–585 行尝试 base/direct/fundamental 后，查不到就清空输出并返回 false。602–618 行优先使用 Bootstrap::set、-env 参数、进程环境中的值。776–783 行的 setter 仅改文件名。884–891 行的宏 lookup 忽略 getValue 返回值。

### 静默与硬检查

- 空或全空格清单直接结束，layer 仍为 0。显式设空也会触发该行为。清单非空但注册目录 open 返回 E_NOENT 时也可加载 0 个 .xcd，见 `configmgr/source/components.cxx:499–533,673–685,750–759`。
- 畸形条目、目录非 ENOENT 错误、.xcd 依赖无法解析会抛异常。普通 xcs/xcu 路径对部分 UNO 解析错误只记 warning，见 `components.cxx:508–517,630–665,750–759,784–821`。用户改动文件缺失可正常启动，见 871–885 行。
- UNO ini 无法打开或缺少 UNO_SERVICES / UNO_TYPES 会抛 DeploymentException，见 `cppuhelper/source/defaultbootstrap.cxx:34–59`。soffice 捕获 UNO 服务管理器启动异常后 abort，语言配置异常另设错误状态并在 Main 返回失败，见 `desktop/source/app/app.cxx:476–484,507–517,1330–1334`。LOK 捕获 UNO 异常时打印 Bootstrapping exception，见 `desktop/source/lib/init.cxx:8629–8638`。

### UCB 和实际区分方法

`cppuhelper/source/servicemanager.cxx:696–729` 的 constructor 分支只在带参数的创建路径调用 XInitialization。`ucb/source/core/ucb.cxx:297–335,721–756,765–798,846–856` 的 UCB 工厂只构造实例，initialize 才使用 Local/Office 配置并注册 provider，读配置异常被捕获。file 映射来自 `officecfg/registry/data/org/openoffice/ucb/Configuration.xcu:21–46`。soffice 显式运行生成的 UniversalContentBroker::create，见 `desktop/source/app/appinit.cxx:60–65,118`。LOK 现有探针用裸 createInstanceWithContext，见 `desktop/source/lib/init.cxx:8437–8454`。SimpleFileAccess 的 exists 吞下异常，见 `ucb/source/core/FileAccess.cxx:452–467`。

**推测**：UCB 未初始化、未取得 Local/Office 节点，或查询用了另一个 broker 实例，都可以产生工厂齐全但 file 无 provider 的现象。配置层本身用 OSL 读盘，因此 UCB 故障不能反推 0 层。另一个可能性是 bootstrap handle 在 setter 或 URE_BOOTSTRAP 覆盖之前被缓存。现有现象不足以在这些路径间定案。

要区分时，记录首次进入 Components 的时点、install_path / aAppURL、osl_getExecutableFile、Bootstrap().getIniName、URE_BOOTSTRAP 及其命中文件、BRAND_BASE_DIR、UserInstallation、CONFIGURATION_LAYERS 的 get 布尔值和展开后的完整 conf（含长度），以及每个 type/url 和 osl::Directory::open 返回值。对照显式打开 fundamentalrc 的 handle 和取值，以及 UCB 实际使用实例上的 Local/Office ProviderData、queryContentProviders、queryContentProvider("file:///")。底层入口见 `sal/rtl/bootstrap.cxx:734–783`、`configmgr/source/components.cxx:499–531,750–759`、`ucb/source/core/ucb.cxx:423–451,765–810`。
