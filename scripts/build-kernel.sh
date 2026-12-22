#!/bin/bash
set -e
git clone --depth 1 -b sdm660-7.3.y https://github.com/sdm660-mainline/linux.git kernel
curl -sL "https://lore.kernel.org/all/9d39cd54-e831-4409-922d-af3c26dfcab3@mainlining.org/t.mbox.gz" | zcat > /tmp/ipa.mbox
python3 - <<'PY'
import re,mailbox,os
os.makedirs('/tmp/patches',exist_ok=True)
mb=mailbox.mbox('/tmp/ipa.mbox')
for msg in mb:
    subj=msg['Subject'] or ''
    m=re.match(r'\[PATCH v3 (\d+)/16\]',subj)
    if not m or int(m.group(1))==0: continue
    payload=msg.get_payload(decode=True)
    body=payload.decode('utf-8','replace') if payload else ''
    open(f"/tmp/patches/{int(m.group(1)):02d}.patch",'w').write(f"Subject: {subj}\n\n{body}")
PY
cd kernel
for p in /tmp/patches/*.patch; do echo "apply $p"; git apply "$p" || { echo "FAIL $p"; exit 1; }; done
ls drivers/net/ipa/data/ | grep 2.6
make ARCH=arm64 defconfig
scripts/config --enable QCOM_IPA
make ARCH=arm64 olddefconfig
make ARCH=arm64 -j$(nproc) Image.gz dtbs
mkdir -p ../out/kernel
cp arch/arm64/boot/Image.gz ../out/kernel/
cp arch/arm64/boot/dts/qcom/*jason*.dtb ../out/kernel/ 2>/dev/null || true
ls -lh ../out/kernel/
