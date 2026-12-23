# 推論ホストの Ubuntu を HDD から NVMe へ移す手順書

作成日: 2026-12-19（実機確認済み）。関連: `local-llm-inference.md`、
`hosts/rtx4070/README.md`。

## 0. 前提

| 役割 | デバイス | モデル | 中身 |
|---|---|---|---|
| コピー元（触らない） | `sda` | HDD 3.6T | `sda1` = EFI、`sda2` = `/`（763G 使用） |
| コピー先（全部消す） | `nvme0n1` | NVMe 3.6T | 旧 Windows の p1〜p4 |

- Secure Boot は無効なので、署名や MOK の作業はいりません。
- `/etc/fstab` はルート、EFI、`/swap.img` の 3 行だけです。
- Podman の 4 サービス（llama-swap、open-webui、searxng、nvidia-gpu-exporter）は
  systemd のユーザーサービスなので、NVMe で起動すれば自動で立ち上がります。
- 停止時間は約 1.5〜2.5 時間です。その間は推論もチャット画面も使えません。Talos クラスタ本体には影響しません。
- 切り戻し: HDD は読み取り専用でマウントするだけです。失敗したら、F11 の Boot Menu で
  旧 `Ubuntu` エントリ（HDD）を選べば元どおり起動します。

### 注意: ESP の grub.cfg

Ubuntu の `grubx64.efi` は、`--bootloader-id` に関係なく、必ず `EFI/ubuntu/grub.cfg` を
読みます。HDD の ESP をそのままコピーすると、このファイルに旧ルートの UUID が残ります。
すると NVMe から起動したつもりでも、実際には HDD のルートで起動してしまいます。
そのため手順 5 で、このファイルも書き換えます。

## 1. 事前準備（シャットダウン前）

1. **復旧用データを PC の外に控える。** 対象は `.local/`、`.flux/`、
   `hosts/rtx4070/.env`、kopia のパスワード、R2 のキーです。
2. **ディスクの識別情報を控える。** 公開リポジトリには書きません。Ubuntu が動いている
   うちに次を実行し、ルートと EFI の UUID、NVMe の型番をメモします。

   ```bash
   findmnt -no TARGET,UUID / && findmnt -no TARGET,UUID /boot/efi
   lsblk -dno NAME,MODEL /dev/nvme0n1
   ```

3. Ubuntu 24.04 Desktop の Live USB（8GB 以上）を用意します。
4. この PC（ASRock B660M Pro RS）にモニタとキーボードを直接つなぎます。
   Boot Menu は **F11**、BIOS 設定は **F2 / Del** です。
5. **この手順書を別の端末に保存しておく。** PC を止めるとリモート接続が切れるためです。

## 2. Live USB で起動して確認

1. USB を挿して再起動し、F11 で **`UEFI: <USB名>`** を選びます。
2. 「Try Ubuntu」に入り、端末を開きます。**ここから最後まで、同じ端末で作業してください**
   （変数を引き継ぐため）。

```bash
ls /sys/firmware/efi/efivars | head -n 3
```

何か表示されれば UEFI モードで起動しています。

```bash
lsblk -o NAME,ROTA,SIZE,FSTYPE,UUID,MODEL
```

HDD のデバイス名は Live 環境では `sdb` などに変わることがあります。そこで、手順 1 で控えた
UUID から取り出します。`<...>` は控えた値に置き換えてください。

```bash
OLD_ROOT_UUID='<ルートの UUID>'
OLD_EFI_UUID='<EFI の UUID>'
SRC_ROOT=$(sudo blkid -U "$OLD_ROOT_UUID")
SRC_EFI=$(sudo blkid -U "$OLD_EFI_UUID")
DST=/dev/nvme0n1
echo "SRC_ROOT=$SRC_ROOT SRC_EFI=$SRC_EFI DST=$DST"
```

```bash
lsblk -dno MODEL "$DST"
```

確認すること:

- `SRC_ROOT` と `SRC_EFI` に、HDD のパーティション（例: `/dev/sda2`、`/dev/sda1`）が入っている。
- 最後のコマンドの結果が、**手順 1 で控えた NVMe の型番**と同じになっている。

どちらかが違う場合は、**ここで中止してください。**

## 3. NVMe を初期化して、パーティションを作る

```bash
sudo umount ${DST}p* 2>/dev/null
sudo wipefs -a ${DST}p1 ${DST}p2 ${DST}p3 ${DST}p4
sudo wipefs -a $DST
sudo parted -s $DST mklabel gpt
sudo parted -s $DST mkpart ESP fat32 1MiB 1025MiB
sudo parted -s $DST set 1 esp on
sudo parted -s $DST mkpart root ext4 1025MiB 100%
sudo mkfs.vfat -F 32 -n EFI ${DST}p1
sudo mkfs.ext4 -L ubuntu-nvme ${DST}p2
lsblk -o NAME,SIZE,FSTYPE,UUID $DST
```

## 4. マウントして rsync でコピー（約 1.5〜2 時間）

```bash
sudo mkdir -p /mnt/src /mnt/src-efi /mnt/dst
sudo mount -o ro "$SRC_ROOT" /mnt/src
sudo mount -o ro "$SRC_EFI"  /mnt/src-efi
sudo mount ${DST}p2 /mnt/dst
sudo mkdir -p /mnt/dst/boot/efi
sudo mount ${DST}p1 /mnt/dst/boot/efi
```

ルート領域をコピーします。

```bash
sudo rsync -aAXH --numeric-ids --info=progress2 \
  --exclude={'/dev/*','/proc/*','/sys/*','/tmp/*','/run/*','/mnt/*','/media/*','/lost+found'} \
  /mnt/src/ /mnt/dst/ ; echo "rsync exit=$?"
```

EFI 領域をコピーします。

```bash
sudo rsync -a --info=progress2 /mnt/src-efi/ /mnt/dst/boot/efi/ ; echo "rsync exit=$?"
```

どちらも **`exit=0`** と出れば OK です。`23` や `24` が出た場合は、エラーが出たファイルを
確認してから先へ進んでください。

## 5. 新しい UUID に書き換える（fstab と ESP の grub.cfg）

```bash
echo "OLD_ROOT_UUID=${OLD_ROOT_UUID:?} OLD_EFI_UUID=${OLD_EFI_UUID:?}"
NEW_ROOT_UUID=$(sudo blkid -s UUID -o value ${DST}p2)
NEW_EFI_UUID=$(sudo blkid -s UUID -o value ${DST}p1)
echo "NEW_ROOT_UUID=$NEW_ROOT_UUID NEW_EFI_UUID=$NEW_EFI_UUID"
```

fstab を書き換えます。

```bash
sudo cp /mnt/dst/etc/fstab /mnt/dst/etc/fstab.bak-hdd
sudo sed -i "s/$OLD_ROOT_UUID/$NEW_ROOT_UUID/g; s/$OLD_EFI_UUID/$NEW_EFI_UUID/g" /mnt/dst/etc/fstab
cat /mnt/dst/etc/fstab
```

ESP の grub.cfg も書き換えます。

```bash
sudo sed -i "s/$OLD_ROOT_UUID/$NEW_ROOT_UUID/g" /mnt/dst/boot/efi/EFI/ubuntu/grub.cfg
cat /mnt/dst/boot/efi/EFI/ubuntu/grub.cfg
```

fstab に新しい UUID 2 つと `/swap.img` が並び、grub.cfg に新しいルート UUID が入っていれば OK です。

## 6. chroot して GRUB と initramfs を更新

```bash
for d in /dev /dev/pts /proc /sys /run /sys/firmware/efi/efivars; do
  sudo mount --bind "$d" "/mnt/dst$d"
done
sudo chroot /mnt/dst /bin/bash <<'EOF'
set -e
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ubuntu-nvme --recheck
update-initramfs -u -k all
update-grub
EOF
```

旧 UUID が残っていないか確認します。**何も表示されなければ OK** です。

```bash
sudo grep -l "$OLD_ROOT_UUID" /mnt/dst/etc/fstab /mnt/dst/boot/grub/grub.cfg /mnt/dst/boot/efi/EFI/*/grub.cfg
```

ブートエントリを確認します。

```bash
sudo efibootmgr
```

`ubuntu-nvme` ができていて、BootOrder の先頭にあれば OK です。旧 `Ubuntu`（HDD）の
エントリも残っています。

## 7. アンマウントして再起動

```bash
for d in /sys/firmware/efi/efivars /run /sys /proc /dev/pts /dev; do
  sudo umount "/mnt/dst$d"
done
sudo umount /mnt/dst/boot/efi /mnt/dst /mnt/src-efi /mnt/src
sudo reboot
```

画面が暗くなったら USB を抜きます。HDD から起動してしまった場合は、F11 で `ubuntu-nvme` を
選ぶか、BIOS で起動順の 1 位にしてください。

## 8. NVMe で起動したあとの確認

```bash
findmnt / /boot/efi
```

`/` が `/dev/nvme0n1p2`、`/boot/efi` が `/dev/nvme0n1p1` になっていれば成功です。

```bash
swapon --show
systemctl --user is-active llama-swap open-webui searxng nvidia-gpu-exporter
nvidia-smi
```

確認すること:

- `swapon` に `/swap.img` が出ている。
- 4 つのサービスがすべて `active` になっている。
- `nvidia-smi` で GPU が見えている。

最後に、Tailscale 経由で Open WebUI を開き、推論が通ることを確かめます。

## 9. 後片付け（安定してから）

- 旧 HDD は **数日〜1 週間はそのまま** 保険として残します。
- 不要になった Windows のブートエントリを削除します:
  `sudo efibootmgr -b 0000 -B`
- 安定を確認したら、HDD をフォーマットしてバックアップ用ドライブにします。
- `hosts/rtx4070/llama-swap/config.yaml` の chat モデルの `ttl` を短くする件
  （例: `600`）は、移行とは別の変更として後で行います。
