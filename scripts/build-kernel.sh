#!/bin/bash
set -e
git clone --depth 1 -b sdm660-7.3.y https://github.com/sdm660-mainline/linux.git kernel
cd kernel
for p in ../note3-ipa/patches/*.patch; do [ -f "$p" ] && git apply "$p"; done
make ARCH=arm64 defconfig
scripts/config --enable QCOM_IPA
make ARCH=arm64 olddefconfig
make ARCH=arm64 -j$(nproc) Image.gz dtbs
mkdir -p ../out/kernel
cp arch/arm64/boot/Image.gz ../out/kernel/
cp arch/arm64/boot/dts/qcom/sdm660-xiaomi-jason.dtb ../out/kernel/ 2>/dev/null || cp arch/arm64/boot/dts/qcom/*jason*.dtb ../out/kernel/
ls -lh ../out/kernel/
