# Note 3 IPA 移植修补项目

小米 Note 3 (jason, SDM660) postmarketOS 内核 7.3.6-sdm660+ 上点亮 IPA v2.6L。

## 目标
1. 合 setotau IPA v2.6L 补丁系列 (2026-12-13 v3, lore.kernel.org)
2. DT 加 IPA 节点 (sdm630.dtsi 参考), 设备 probe 成功
3. modem rmnet 通路验证
4. 研究 WDI 端点接 ath10k 转发卸载

## 铁律
- 编译走 GitHub Actions, 本地不编
- 刷 boot 只走 fastboot, 须用户点头
- 禁止系统 dd / 手工拼镜像
- 高风险实验前先布防护验证

## 基线
- sdm660-mainline/linux sdm660-7.3.y @7932d6f
- Venus+DSP 合并 boot 已刷, boot-merged sha256 2078635f...
