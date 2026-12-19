# extra-patches

默认是空的。这里不是放 VegaVK 补丁的地方——VegaVK 的 24 个补丁由
`scripts/build-g1-vegavk.sh` 在构建时自动从 `DavidVega707/VegaVK` 的 tag 1.2.3 拉取并
`git am` 到 JimVulkan v1.6.0 分支，然后与 v1.7.0（r11）做 3-way merge。

以后如果助手发给你一个“额外修复”的 `.patch` 文件（针对某个 variant 构建树的小补丁），
就把文件放到这个目录，文件名例如 `0001-fix-xxx.patch`，然后重新 Run workflow。
脚本会在合并之后、编译之前按文件名顺序 `git apply`：

    for patch in extra-patches/*.patch; do git apply "$patch"; done

要求：补丁必须能应用到对应 variant 的最终树上；应用失败时构建会停止，
`ci-report/extra-patches.log` 会记录是哪一个失败。
