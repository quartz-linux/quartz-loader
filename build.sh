#!/bin/sh
# builds the loader's initramfs and packs the boot images that carry it.
# output goes to loader/out: boot.img init_boot.img vendor_boot.img dtbo.img vbmeta.img
set -eu

here=$(cd "$(dirname "$0")" && pwd)
# the kernel build, busybox, sysroot and image packer still come from the
# community repo's tree
ref=${QUARTZ_REF:-$here/../../ref/hp-googlebook-linux}
kbuild=$ref/src/build-arm64
out=$here/out
cc="clang --target=aarch64-unknown-linux-gnu --sysroot=$ref/src/sysroot -fuse-ld=lld"

# regulator_ignore_unused: nothing in the loader claims the panel's supply, and
# without this the kernel switches the screen off 30 seconds in
cmdline="console=tty0 fbcon=font:TER16x32 clk_ignore_unused pd_ignore_unused regulator_ignore_unused loglevel=4 rdinit=/init"
# added to every kernel the menu boots. s2idle because deep sleep has no resume
# path in this firmware. reboot=warm is what depthcharge passes itself: with the
# default cold reset the laptop powers off instead of restarting.
board_cmdline="clk_ignore_unused pd_ignore_unused mem_sleep_default=s2idle reboot=warm"

mkdir -p "$out"
$cc -static -O2 -Wall -Wextra -o "$out/kexec-file" "$here/kexec-file.c"

# busybox can't decompress zstd, and fedora's kernels are zstd zboot images
zstd_ver=1.5.7
if [ ! -x "$out/zstd" ]; then
	dl=$here/../../downloads
	url=https://github.com/facebook/zstd/releases/download/v$zstd_ver/zstd-$zstd_ver.tar.gz
	[ -f "$dl/zstd-$zstd_ver.tar.gz" ] || curl -fsSL -o "$dl/zstd-$zstd_ver.tar.gz" "$url"
	curl -fsSL -o "$dl/zstd-$zstd_ver.tar.gz.sha256" "$url.sha256"
	(cd "$dl" && sha256sum -c "zstd-$zstd_ver.tar.gz.sha256" > /dev/null)
	rm -rf "$out/zstd-$zstd_ver"
	tar -C "$out" -xzf "$dl/zstd-$zstd_ver.tar.gz"
	make -s -C "$out/zstd-$zstd_ver/programs" -j"$(nproc)" zstd-decompress \
		CC="$cc" LDFLAGS=-static HAVE_ZLIB=0 HAVE_LZMA=0 HAVE_LZ4=0 > /dev/null
	llvm-strip -o "$out/zstd" "$out/zstd-$zstd_ver/programs/zstd-decompress"
fi

echo "$board_cmdline" > "$out/board-cmdline"
cat > "$out/initramfs.list" <<EOF
dir /bin 0755 0 0
dir /dev 0755 0 0
nod /dev/console 0600 0 0 c 5 1
dir /etc 0755 0 0
dir /etc/loader 0755 0 0
dir /proc 0755 0 0
dir /root 0700 0 0
dir /sys 0755 0 0
file /bin/busybox $ref/src/busybox-1.38.0/busybox 0755 0 0
slink /bin/sh busybox 0777 0 0
file /bin/kexec-file $out/kexec-file 0755 0 0
file /bin/zstd $out/zstd 0755 0 0
file /etc/loader/board-cmdline $out/board-cmdline 0644 0 0
dir /usr 0755 0 0
dir /usr/share 0755 0 0
dir /usr/share/udhcpc 0755 0 0
file /usr/share/udhcpc/default.script $ref/initramfs/udhcpc.script 0755 0 0
file /init $here/init 0755 0 0
EOF
"$kbuild/usr/gen_init_cpio" "$out/initramfs.list" > "$out/loader.cpio"
# stock vendor_boot always carries a vendor ramdisk, so keep a near-empty one
echo 'dir /dev 0755 0 0' | "$kbuild/usr/gen_init_cpio" - > "$out/vendor.cpio"

mk="python3 -I $ref/tools/mkimages.py"
$mk boot --kernel "$kbuild/arch/arm64/boot/Image.lz4" -o "$out/boot.img"
$mk init_boot --ramdisk "$out/loader.cpio" -o "$out/init_boot.img"
$mk vendor_boot --cmdline "$cmdline" --ramdisk "$out/vendor.cpio" -o "$out/vendor_boot.img"
cp "$ref/out/vbmeta.img" "$out/"
sh "$here/../quartz-support/tools/make-dtbo.sh" "$out/dtbo.img"
