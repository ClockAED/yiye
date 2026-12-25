# 一页

一个安静、只保存在本机的极简记事本，使用 Godot 4.8 构建，支持桌面端与 Android。

## 特点

- **极简**：只有新建、编辑、搜索、删除与撤销，没有账号、云同步和多余功能。
- **本地优先**：笔记保存在 `user://notes.json`，设置保存在 `user://settings.cfg`，不联网、不上传。
- **自动保存**：停止输入约 0.6 秒后自动写入；窗口失焦、应用暂停或退出时立即保存；保存失败会留在应用内并提示重试。
- **可靠存储**：写入 `.tmp` 回读校验，轮换 `.bak` 备份；主文件损坏时自动从备份恢复，并把损坏文件另存为 `*.corrupt-<时间戳>`。
- **两种主题**：暖纸色亮主题与「夜墨」深色主题，可一键切换并记住选择。
- **自适应布局**：桌面端左右双栏；窄屏（< 720 逻辑像素）单栏，列表与编辑区按页切换，Android 返回键可回到列表。
- **搜索与统计**：按标题和正文实时搜索；顶部显示不计空白的字数。
- **手动排序**：在笔记列表长按任意笔记约 0.4 秒后即可上下拖动调整顺序，松手后立即保存；拖动到列表上下边缘会自动滚动；搜索状态下暂不开放拖动。默认顺序为最新新建的在上，编辑内容不会改变位置。
- **删除与撤销**：删除当前笔记后回到主页面（窄屏回到列表页，宽屏编辑器显示欢迎页），不会自动跳到下一条；5 秒内点按「撤销」会把笔记恢复到原来的手动顺序位置，并留在列表滚动到该笔记（若撤销前已打开其他笔记，则保持那条笔记不变）。
- **点按再编辑**：进入笔记（点击列表、新建、桌面小部件跳转）时默认不聚焦标题或正文，手机端不会一进入笔记就弹出输入法；点按输入框后才开始输入。
- **快捷键**：`Ctrl+N` 新建、`Ctrl+F` 搜索、`Ctrl+S` 立即保存、`Esc` 清空搜索 / 返回列表。
- **Android 桌面小部件**：提供 4×2 与 4×4 两种尺寸，默认显示主界面列表**最上面的最多 5 条**笔记的标题与一行摘要（4×4 额外显示更新时间），按内容高度从上往下自然排列。点按任意一条可直接打开应用并定位到该笔记，空状态时点按打开应用。小部件跟随应用主题，不联网、不申请额外权限。

## 运行

用 Godot 4.8 打开本目录，或直接运行：

```powershell
& 'C:\Users\ZhaoQinpan\Desktop\Tools\Godot\Godot_v4.8-stable_win64.exe' --path .
```

## 测试

存储层自动测试位于 `tests/run_tests.gd`，在临时目录中验证读写、备份轮换、损坏恢复、删除撤销与结构校验：

```powershell
& 'C:\Users\ZhaoQinpan\Desktop\Tools\Godot\Godot_v4.8-stable_win64_console.exe' --headless --path . --script res://tests/run_tests.gd
```

## 导出 Android 发布版（Release）

发布版使用 Godot 的 release 导出模板、Gradle 构建和本地 release 密钥签名，不启用调试模式，并且不包含 `tests/`、`native/`、`addons/` 等开发文件。

```powershell
powershell -ExecutionPolicy Bypass -File tools\export_android_release.ps1
```

脚本会依次：

1. 调用 `tools/build_widget_plugin.ps1`，用 Gradle 编译 `native/android_widget` 中的小部件原生库并复制到 `addons/yiye_widget/yiye_widget.aar`（已是最新时仅需数秒）；
2. 读取 `android/keystore/keystore.properties` 中的本地签名信息，通过 `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`、`GODOT_ANDROID_KEYSTORE_RELEASE_USER`、`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD` 环境变量传给 Godot；
3. 通过 Gradle 构建并签名 release APK 到 `build/android/yiye-v<版本>-release.apk`（当前为 `build/android/yiye-v1.2.4-release.apk`）。

导出包文件名必须带版本号：脚本从 `project.godot` 的 `config/version` 读取版本，并校验 `export_presets.cfg` 的 `version/name` 与之相同；自定义 `-Output` 时文件名若不包含 `v<版本>` 或以 `.apk` 结尾会直接报错。

> 首次 Gradle 构建需要联网下载 Gradle 8.14.5、Android Gradle Plugin 8.13.2 及其依赖（缓存在 `%USERPROFILE%\.gradle`），耗时可能较长；之后为增量构建。需要已安装 Godot 的 Android 构建模板（`android/build`，Godot 4.8.stable）以及 Android SDK / JDK 17。传 `-SkipPluginBuild` 可跳过第 1 步。

单独重新编译小部件原生库：

```powershell
powershell -ExecutionPolicy Bypass -File tools\build_widget_plugin.ps1
```

等价的手动导出命令（需先构建好小部件插件并设置环境变量）：

```powershell
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = "<项目目录>\android\keystore\yiye-release.keystore"
$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = "yiye"
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = "<密钥库密码>"
& 'C:\Users\ZhaoQinpan\Desktop\Tools\Godot\Godot_v4.8-stable_win64_console.exe' --headless --path . --export-release "Android" "build/android/yiye-v1.2.4-release.apk"
```

- **导出预设**：`com.yiye.notes`，显示名「一页」，版本 `1.2.4`（versionCode 7），arm64-v8a，APK，启用 Gradle 构建并已启用编辑器插件 `res://addons/yiye_widget/plugin.cfg`。已启用 `compress_native_libraries=true`（压缩存放 native 库），APK 约 29 MB；代价是安装时系统会解压 `libgodot_android.so`，安装后占用空间略增、首次启动稍慢。
- **签名**：`android/keystore/yiye-release.keystore`（PKCS12，别名 `yiye`，RSA 4096，有效期 10000 天）。密码只保存在同目录的 `keystore.properties` 中；`export_presets.cfg` 里不保存密码。`.gitignore` 已忽略整个 `/android/`（含签名密钥与密码文件）、`/build/`、`.godot/`、`*.apk`、`*.keystore`、`keystore.properties`，以及构建生成的小部件 `addons/yiye_widget/yiye_widget.aar`。
- **注意**：请勿提交或公开密钥库与密码，并妥善离线备份。丢失签名密钥后将无法覆盖升级已安装的版本。
- **在编辑器中导出**：在「项目 → 导出」中选择 Android 预设，使用发布导出并确认不要勾选调试导出（Export With Debug）；预设的 Release 密钥库与 Release User 已指向本地密钥库，只需填写 Release Password。
- **验收命令**：`apksigner verify --print-certs build/android/yiye-v1.2.4-release.apk` 应显示 `CN=Yiye Notes ...`（而非 Android Debug）；`aapt2 dump badging build/android/yiye-v1.2.4-release.apk` 不应包含 `application-debuggable`。

### GitHub Actions 自动构建

仓库包含 `.github/workflows/android-release.yml`：每次向 `main` 分支 push 代码（或在 GitHub Actions 页面手动运行 `workflow_dispatch`）时，GitHub 托管运行器会自动完成：

1. 安装 JDK 17、Android SDK（`platforms;android-36`、`build-tools;36.1.0`），并下载、缓存 Godot 4.8 与 Android 导出模板；
2. 从官方 `android_source.zip` 安装 Android 构建模板到 `android/build`（`android/` 不入库）；
3. 用 Gradle 重新编译小部件 AAR 并复制到 `addons/yiye_widget/yiye_widget.aar`；
4. 导入项目、运行存储自动测试，再用 Secrets 中的 release 密钥导出签名 APK；
5. 校验签名、版本号、非调试包与 `zipalign`，计算 SHA-256，并把 APK 与 `.sha256` 上传为 Actions 产物 `yiye-v<版本>-release`（保留 30 天）。

首次使用前，在 GitHub 仓库 **Settings → Secrets and variables → Actions → New repository secret** 添加两个 Repository secret：

| Secret | 内容 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `android/keystore/yiye-release.keystore` 的 Base64（单行、无换行） |
| `ANDROID_KEYSTORE_PASSWORD` | 密钥库密码（与 `keystore.properties` 中的 `storePassword` 相同；密钥别名固定为 `yiye`） |

在 Windows 上生成 Base64（复制到剪贴板后粘贴为 Secret 值）：

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("android\keystore\yiye-release.keystore")) | Set-Clipboard
```

密钥库与密码只保存在本地 `android/keystore/` 和 GitHub Secrets 中，不会进入 git 仓库。构建完成后在该次运行页面的 **Artifacts** 下载 `yiye-v<版本>-release.zip`（文件名带版本号），解压后得到 `yiye-v<版本>-release.apk` 与对应的 `.sha256`。CI 产物与本地导出的包使用同一包名、同一签名密钥、`arm64-v8a` 与 `compress_native_libraries=true` 设置。

## 目录结构

- `scripts/main.gd`：主界面、交互、自动保存调度与响应式布局
- `scripts/note_store.gd`：笔记数据模型与持久化（含备份与损坏恢复）
- `scripts/app_theme.gd`：亮 / 暗配色、字体回退链与控件主题
- `scripts/note_item.gd`：侧栏列表条目
- `scripts/undo_toast.gd`：底部撤销与提示浮层
- `scenes/main.tscn`：唯一场景，挂载 `main.gd`
- `assets/icons/`、`assets/illustrations/`、`assets/android/`：图标、空状态插画、Android 启动图标与启动图
- `tests/run_tests.gd`：存储层自动测试（不包含在 release 包中）
- `addons/yiye_widget/`：Godot 导出插件（`plugin.cfg`、`export_plugin.gd`）；`yiye_widget.aar` 由构建脚本生成，已被 `.gitignore` 忽略
- `native/android_widget/`：Android 小部件与 Godot 原生插件源码（Java + XML + Gradle）
  - `YiyeWidgetProvider` / `YiyeWidgetCompactProvider` / `YiyeWidgetRoomyProvider`：4×2 与 4×4 小部件渲染与点击跳转
  - `YiyeWidgetPlugin`：Godot 单例句柄 `YiyeWidget`，向 GDScript 提供 `syncWidget` 刷新触发
  - `YiyeWidgetClickActivity`：小部件点击跳板，写入待打开笔记 id 后启动主界面
- `tools/build_widget_plugin.ps1`：构建小部件 AAR 并复制到 `addons/yiye_widget/`
- `tools/export_android_release.ps1`：构建小部件插件并导出 Android release 包
- `.github/workflows/android-release.yml`：push 到 `main` 时自动测试并导出带版本号的签名 APK（上传为 Actions 产物）
- `android/keystore/`：本地 release 签名密钥与密码文件（不入库，不随项目分发，需自行备份）
- `build/android/yiye-v1.2.4-release.apk`：本地已签名的 Android release 包（产物名带版本号 `yiye-v<版本>-release.apk`，不入库）

## Android 桌面小部件

- **入口**：在小米桌面上双指捏合或长按空白处 → 添加小部件 → 找到「一页」，可看到「一页 · 最近笔记 4×2」和「一页 · 最近笔记 4×4」。
- **内容**：主界面列表最上面的最多 5 条笔记（顺序取手动排序，新建的笔记默认排在最前），每条显示标题与一行摘要；4×4 额外显示「刚刚 / N 分钟前 / 今天 HH:mm / 昨天 HH:mm / M月d日」等更新时间。空标题显示「无标题笔记」，空内容显示「暂无内容」。没有笔记时显示空状态。拖动排序后小部件的前五条会同步更新。
- **布局**：4×2 与 4×4 都保留原来的自然排列效果：每条笔记按内容高度从上往下排列，卡片更高时下方留白，不拉伸行高。两个尺寸最多显示 5 条，行距已略微收紧以容纳 5 行；预览布局与真实布局一致。布局只使用 `RemoteViews` 白名单内的 `LinearLayout` / `TextView`。
- **点击**：点按某条笔记会通过一个不可见的原生跳板 Activity 把笔记 id 写入 `files/yiye_widget_pending.txt`，再打开「一页」；应用启动/恢复时及每 0.35 秒读取该文件并定位到对应笔记（小屏直接进入编辑页，同时清空搜索）。这条点击链路不依赖 Godot Android 插件。点按卡片空白或标题区域只打开应用并停留在上次打开的笔记；没有新增笔记快捷入口，也没有删除按钮。
- **数据来源**：小部件运行在应用同一进程、同一私有存储中，每次刷新时**直接读取 `files/notes.json`**（与主界面相同的 `order` 手动顺序规则；文件损坏时回退 `notes.json.bak`），主题读取 `settings.cfg`；只有笔记文件无法读取时才回退到应用推送的 SharedPreferences 快照。因此即使 Godot 插件未加载或应用未推送快照，小部件添加时也能显示正确内容。
- **同步**：应用启动、保存成功（自动保存 / 立即保存 / 失焦保存）、新建、切换、拖动排序松手、删除、撤销以及切换主题时会通过 `YiyeWidget` 插件的 `syncWidget` 触发小部件重绘（同时写入兜底快照）。
- **刷新频率**：小部件本身不发起任何网络请求；除应用内触发外，系统约每 30 分钟触发一次刷新以更新相对时间。小米系统的省电策略可能延后该周期刷新，不影响应用内保存后的立即刷新。
- **离线可用**：重启手机后小部件重新读取 `notes.json`，继续显示当前笔记（相对时间会随刷新更新）。

## 数据位置

- Windows：`%APPDATA%\YiyeNotes\`（`notes.json`、`notes.json.bak`、`settings.cfg`）
- Android：应用私有目录下的 `files/`（由 Godot 的 `user://` 映射）
