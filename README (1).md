# G1UltraVK-CI-kit — 天玑9500 驱动 GitHub Actions 构建包

把本文件夹里的 **所有内容**（包括 `.github` 文件夹）放到你的 GitHub 仓库根目录，然后在
GitHub 网页上点一次 **Run workflow**，就能得到 AdrenoTools 风格的驱动 zip：
`G1UltraVK-theirs-27.0.0-devel.zip`。

```
.github/workflows/build-g1-vegavk.yml   GitHub Actions 工作流（网页点 Run 的入口）
scripts/build-g1-vegavk.sh              合并源码 + 编译 + 打包的脚本
scripts/package-g1-vegavk.py            生成 meta.json / 驱动 zip / sha256
config/meta.json                        AdrenoTools 元数据模板
extra-patches/                          以后助手给的小补丁放这里（当前为空）
LICENSE                                  MIT（构建脚本；上游源码各自许可）
```

---

## 0. 目标与变体

工作流把两份公开源码合在一起做驱动：

| 来源 | 固定版本 | 作用 |
|---|---|---|
| `JimVulkan/mali-panvk` | v1.7.0 **r11**，commit `f43437501d8cd8c0733327adaf87d818d86ce64b` | G1-Ultra 修复 |
| `JimVulkan/mali-panvk` | v1.6.0 **r10**，commit `58f2c55854bd48b18df756edb11f187af9cd2fde` | 两边的共同祖先（merge base） |
| `DavidVega707/VegaVK` | tag **1.2.3**（= v1.2.3-exp），commit `3b22d9f8c79c2b5bef4fc08ee9549f28277f22bb` | 24 个性能补丁（`patches/0001…0019` + `patches/exp/0020…0024`） |

构建脚本先在 r10 上 `git am` 全部 VegaVK 补丁，得到一个 `vegavk` 分支；
再把 `vegavk` 分支与 r11 做 3-way merge。因为两个上游都改了很多相同的文件，
合并很可能有冲突，所以提供两个自动取舍的变体：

| `variant` | 含义 | 建议 |
|---|---|---|
| `theirs` | 合并冲突的 hunk **取 VegaVK** 一侧；r11 中不冲突的 G1-Ultra 修复仍保留 | **先试这个**（性能优先） |
| `ours` | 合并冲突的 hunk **取 r11** 一侧；不冲突的 VegaVK 性能补丁仍保留 | 如果 `theirs` 不稳定/不理想，再试这个 |
| `vegavk` | 原版 VegaVK 1.2.3-exp（r10+补丁，**不含** r11 修复） | 用来验证 CI 是否正常 / 基线 |
| `r11` | 原版 JimVulkan r11（**不含** VegaVK 补丁） | 用来验证 CI 是否正常 / 基线 |

> 这是“把两边自动合起来”的实验性构建，**不保证第一次就完美**。冲突文件和构建日志会
> 自动保存成 artifact 发回给助手；如果 `theirs` 或 `ours` 编译失败，这就是下一步改补丁的依据。
> 当前环境无法替你在真机上验证，请以手机实测为准。

---

## 1. 前置准备（一次性，约 10 分钟）

### 1.1 GitHub 账号

- 需要：有一个 GitHub 账号并登录。没有就去 <https://github.com/signup> 注册（免费）。
  注册后到邮箱点验证链接。
- **不需要** fork 任何仓库，**不需要**付费、不需要组织、不需要仓库写权限/token。
  Actions 使用的是 **你自己的新仓库**。

### 1.2 新建一个空仓库

1. 登录后点右上角 **+ → New repository**。
2. **Repository name**：`g1ultra-vegavk`（任取）。
3. 选 **Public**（公开仓库的 Actions 分钟数免费；日志也便于发给助手）。
4. **不要**勾 Add README / Add .gitignore / Choose a license——要一个空仓库。
5. 点 **Create repository**。
6. 新仓库页面应该显示 “Quick setup …” 和 **uploading an existing file** 链接。

### 1.3 把本 kit 上传到仓库

最简单的方式（网页，不需要 git 命令）：

1. 把本 zip 解压到一个文件夹，确认里面有 `.github`、`scripts`、`config`、
   `extra-patches`、`README.md`、`LICENSE`（`.github` 在 Windows 资源管理器里默认可见）。
2. 在你新仓库的首页，点 **Add file → Upload files**。
3. 打开解压后的文件夹，**全选里面的所有内容**（不是外面的文件夹本身），拖到上传区域。
   等所有文件列出来，确认能看到 `.github/workflows/build-g1-vegavk.yml`。
4. 下方 Commit changes 填任意说明，点 **Commit changes**。

**如果上传后看不到 `.github` 文件夹**（有些浏览器的拖拽会忽略隐藏/点开头的目录）：

- 在仓库页点 **Add file → Create new file**；
- 文件名框里直接输入：`.github/workflows/build-g1-vegavk.yml`（输入 `/` 会自动建立目录）；
- 把本 kit 里同名文件的全部内容粘贴进去 → **Commit changes**。
- `scripts/` 和 `config/` 里的文件用 Upload files 上传即可。

成功的结果：仓库根目录能看到 `.github/workflows/build-g1-vegavk.yml`、
`scripts/build-g1-vegavk.sh`、`scripts/package-g1-vegavk.py`、`config/meta.json`。

### 1.4 确认 Actions 已启用

点仓库顶部 **Actions** 标签。第一次可能会显示启用提示；点启用即可。左侧列表应出现
**G1UltraVK hybrid build**。

---

## 2. 第一次运行（网页点击步骤）

1. 点仓库顶部 **Actions**。
2. 左侧点 **G1UltraVK hybrid build**。
3. 右侧点 **Run workflow** 下拉按钮。
4. 弹出小面板：
   - **Use workflow from**：`main`（默认）；
   - **variant**：先选 **`theirs`**；
   - 点绿色 **Run workflow**。
5. 面板关掉后，在页面下方/刷新一下，会出现一条 running 记录（标题类似
   `G1UltraVK hybrid build #1`，带黄色转圈）。点进去可看实时日志。
6. 第一次通常 **20–40 分钟**（下载 780 MB 的 NDK、克隆两个仓库、编译 Mesa）；
   其中大部分时间是编译。只要还是黄点就在跑。
7. 变成绿色对勾 = 成功；红色叉 = 失败（处理见下）。

### 下载产物

成功运行结束后，在 **run 总结页** 最下方 **Artifacts** 区块：

- **`G1UltraVK-theirs`**：点它下载，得到一个 GitHub 打包的 zip。解压后里面有：
  - `G1UltraVK-theirs-27.0.0-devel.zip` ← **这才是要装进 Elden Native 的驱动包**
  - `G1UltraVK-theirs-27.0.0-devel.zip.sha256`
- **`g1-report-theirs`**：构建报告（`build.log`、合并信息、`BUILD_INFO.txt`、冲突文件列表）。
  成功时也可下载留档；失败时必须下载它发给助手。

> 注意两层 zip：浏览器下载的 `G1UltraVK-theirs.zip` 是 GitHub 的 artifact 外壳，
> 解压后得到的 `G1UltraVK-theirs-27.0.0-devel.zip` 才是驱动。
> 不要直接把 artifact 外壳导入 Elden Native。

### 再跑第二个变体

Actions → G1UltraVK hybrid build → Run workflow → variant 选 **`ours`** → Run workflow。
`theirs` 和 `ours` 的驱动名不同（`G1UltraVK theirs D9500 ...` / `G1UltraVK ours D9500 ...`），
方便在 Elden Native 的 GPU driver 列表里区分并做 A/B。

---

## 3. 如果失败：怎么看日志、发什么给助手

### 3.1 在网页上看

1. Actions → 点进那条红色叉的运行记录。
2. 左侧或中间会列出各 step；**红色 X 的那个 step** 就是失败位置。
3. 点开它可看日志；如果太长，点右上角齿轮 **View raw logs**（或类似文本链接）看全文。
4. 常见关键字：在页面里 Ctrl+F 搜 `error:`、`FAILED`、`conflict`、`not found`。
   - 失败在 step **5. Merge, build and package** 时：
     - 编译失败 → 看 `ci-report/build.log` 的末尾（工作流终端也会显示最后 120 行）；
     - 补丁/合并失败 → `ci-report/vegapatch-apply.log`、`ci-report/merge-*.log`、
       `ci-report/conflict-files.txt`。
   - 失败在 step 3 (apt) → 包名/Ubuntu 源问题，把整段发来。
   - 失败在 step 1 → 容器启动/网络，重跑一次。

### 3.2 最方便：下载日志压缩包发给助手

- 失败运行页面右上角 **⋯（三个点）→ Download log archive** → 得到 `logs_….zip`。
- 再下载失败运行对应 artifact **`g1-report-<variant>`**。
- 把以下三样发给助手：
  1. 这次运行的 **网页 URL**（浏览器地址栏，`https://github.com/<你>/<仓库>/actions/runs/<数字>`）；
  2. `logs_….zip`（或失败 step 最后 100–200 行文本）；
  3. `g1-report-<variant>.zip`。
- 如果上传文件不方便，至少把红色 step 的最后 100 行、以及 `conflict-files.txt`
  的全文贴出来。

### 3.3 最简降级方案（都失败时）

1. 先 Run 一次 **`r11`**（不合并 VegaVK）：如果它也失败，说明是 CI 环境/依赖/NDK 问题，
   把日志发来修环境；如果成功，说明基础构建链 OK，问题只在合并补丁。
2. 再 Run **`vegavk`**（r10+全部补丁，不合并 r11）：如果成功，得到一个与你现在能用的
   1.2.3-exp 等价但重新签名的包；如果 `theirs`/`ours` 都编译失败，就先用这个旧基线，
   把冲突/编译日志发来一起改 hybrid 补丁。
3. 任何情况下都**不要删掉你手机上原来的 VegaVK 驱动**；新包只作为额外条目测试。
4. 如果 GitHub Actions 排队/分钟数限制：把仓库保持 Public（公开仓库不扣免费分钟）；
   或隔一段时间再试。若 NDK 下载超时：重新 Run workflow 即可。

---

## 4. 补丁是怎么接入的（不是手工放 patch）

你不需要在本仓库里放任何 VegaVK 的 `.patch` 文件。`scripts/build-g1-vegavk.sh` 会自动：

1. `git clone https://github.com/JimVulkan/mali-panvk.git`
   → 在 `v1.6.0`（r10）上建 `vegavk` 分支；
2. `git clone https://github.com/DavidVega707/VegaVK.git`，检出 tag `1.2.3`；
3. 对 `patches/*.patch`（0001–0019）和 `patches/exp/*.patch`（0020–0024）
   逐个执行 `git am --no-gpg-sign --3way`；
4. checkout r11（`f434375…`）为 `build` 分支，与 `vegavk` 做 3-way merge：
   - 先 `git merge` 尝试干净合并，记录冲突文件名到 `ci-report/conflict-files.txt`
     和 `ci-report/clean-merge-conflicts.diff`，然后 `git merge --abort`；
   - 再用 `git merge -X theirs` 或 `-X ours`（按 variant）自动解决冲突；
5. 可选：如果你把助手后来发的额外补丁放到 `extra-patches/*.patch`，脚本会在
   合并之后、编译之前 `git apply` 它们（默认目录为空）。
6. 调用上游 `build.sh` 和 `scripts/package-g1-vegavk.py` 产出最终的
   `dist/G1UltraVK-<variant>-27.0.0-devel.zip`。

上游 build.sh 的关键环境与依赖：
- Android NDK **r29**（`android-ndk-r29-linux.zip`，API 31 的 aarch64 工具链）
- Ubuntu 26.04 容器里的 Meson/Ninja/Python3、LLVM 21（`clang-21`、`llvm-21-dev`、
  `libclang-21-dev`、`libclc-21-dev`、`libllvmspirvlib-21-dev`）、`glslangTools`；
- `git`、`curl`、`unzip`、`zip`、`build-essential`。

### 手动改 workflow 的位置

- 工作流文件：仓库根的 `.github/workflows/build-g1-vegavk.yml`。
- 想调编译参数/依赖/NDK 版本：改这个 YAML 的 step 3/4/5。
- 想改合并顺序/冲突策略：改 `scripts/build-g1-vegavk.sh` 的
  `JIM_R11` / `JIM_BASE` / `VEGAVK_COMMIT` 常量或 `-X "$VARIANT"` 那一行。
- 想改名/描述/版本：改 `config/meta.json` 或 `scripts/package-g1-vegavk.py`。

---

## 5. 出包后的 A/B（下一轮再做，也可先知道）

- **保留**现有 `VegaVK_G720_mt6899_v1.2.3-exp_18773b9_` 条目，不要删。
- 把新的 `G1UltraVK-theirs-27.0.0-devel.zip` 传到手机，在 Elden Native
  （Performance → GPU driver → install from zip）里安装。
- 在 Elden Native 的 **GPU driver** 列表里会多出 `G1UltraVK theirs D9500 ...`，
  选中它作为游戏驱动并重启应用。
- 相同存档、相同位置，冷机，87.5%、LSFG off、帧率上限 30；把 `DM_VK_GPUPROF=20`
  和 `DM_VK_GPUPROF_LIST=1` 作为额外环境变量加回去抓一份日志。
- 对比基线：冷机 87.5% 的 f1010：5.0 fps，GPU 97.8/114.5 ms，replay 201.3 ms。
- 不要使用 50% 场景做长测（此前两次在 50% 场景下分别遇到 libui SIGBUS 与 ART SIGABRT）；
  换回原 VegaVK 条目即可恢复。

## 6. 版本/来源

- 工作流和脚本为 MIT（见 LICENSE）；上游 JimVulkan/mali-panvk（Mesa）与 VegaVK 的
  许可/声明见它们各自的仓库和构建产物里的 `NOTICE.txt`。
- 这是个人实验用构建包，与 Arm、MediaTek、Google、Mesa、JimVulkan、DavidVega707
  均无隶属关系。
