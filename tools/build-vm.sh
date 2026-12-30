#!/bin/sh
# AliNfcTap —— VM（macOS + theos）双布局打包脚本
#   ..._iphoneos-arm64.deb  = rootless（包内 var/jb/...）
#   ..._iphoneos-arm64e.deb = roothide（包内裸 Library/...）
# 用法: sh build-vm.sh          # 两份都出
#       sh build-vm.sh rootless
#       sh build-vm.sh roothide
set -e
cd "$(dirname "$0")/.."

if [ -z "${THEOS:-}" ]; then
	for c in "$HOME/theos" "$HOME/theos-roothide" /opt/theos /var/theos /usr/local/theos; do
		if [ -f "$c/makefiles/common.mk" ]; then THEOS="$c"; break; fi
	done
	if [ -z "${THEOS:-}" ]; then echo "[!!] 找不到 theos"; exit 1; fi
	export THEOS
fi
[ ! -f "$THEOS/makefiles/common.mk" ] && { echo "[!!] \$THEOS 路径不对"; exit 1; }
echo "[i] THEOS = $THEOS"
ls -d "$THEOS"/sdks/*.sdk 2>/dev/null | tail -n 3 | sed 's/^/    SDK: /'

find . -name '._*' -delete 2>/dev/null || true
find . -name '.DS_Store' -delete 2>/dev/null || true

# 共享/Windows 同步过来的文件可能丢权限：目录 0755、文件 0644、postinst 0755
if [ -d layout ]; then
	find layout -type d -exec chmod 0755 {} + 2>/dev/null || true
	find layout -type f -exec chmod 0644 {} + 2>/dev/null || true
	[ -f layout/DEBIAN/postinst ] && chmod 0755 layout/DEBIAN/postinst
fi

sed -i '' '/^Installed-Size:/d' control 2>/dev/null || sed -i '/^Installed-Size:/d' control || true

for f in $(find . -path './.theos' -prune -o -path './packages' -prune -o \
             -type f \( -name 'Makefile' -o -name 'control' -o -name '*.sh' \) -print); do
	[ -f "$f" ] || continue
	if grep -q "$(printf '\r')" "$f" 2>/dev/null; then
		echo "[i] $f 有 CRLF，已转 LF"
		tr -d '\r' < "$f" > "$f.tmp" && mv "$f.tmp" "$f"
	fi
done

if command -v ldid >/dev/null 2>&1; then
	echo "[i] 签名: ldid ($(command -v ldid))"
else
	echo "[i] 无 ldid，改 codesign ad-hoc"
	export TARGET_CODESIGN=codesign
	export TARGET_CODESIGN_FLAGS="--force --sign -"
	export TARGET_CODESIGN_ALLOCATE=/usr/bin/codesign_allocate
fi

PO_SDK_VERSION="${PO_SDK_VERSION:-15.6}"; export PO_SDK_VERSION
DEFAULT_CFLAGS="-D_PTHREAD_MUTEX_SIG_init=0x32AAABA7 -D_PTHREAD_COND_SIG_init=0x3CB0B1BB -Wno-macro-redefined"
EXTRA_CFLAGS="${EXTRA_CFLAGS:-$DEFAULT_CFLAGS}"; export EXTRA_CFLAGS
echo "[i] EXTRA_CFLAGS = $EXTRA_CFLAGS"

PKGNAME=$(grep -m1 '^Package:' control | sed 's/^Package:[[:space:]]*//')
VER=$(grep -m1 '^Version:' control | sed 's/^Version:[[:space:]]*//')
case "$PKGNAME" in
	'') echo "[!!] control 缺 Package:"; exit 1 ;;
	*[!a-z0-9.+-]*) echo "[!!] 包名 '$PKGNAME' 非法"; exit 1 ;;
esac
echo "[i] 包名: $PKGNAME  版本: $VER"

ONLY="${1:-both}"
case "$ONLY" in
	both|rootless|roothide) ;;
	*) echo "[!!] 参数只能是 both / rootless / roothide"; exit 1 ;;
esac

ARCH_LIST="arm64 arm64e"
DEB_ARM64="packages/${PKGNAME}_${VER}_iphoneos-arm64.deb"
DEB_ARM64E="packages/${PKGNAME}_${VER}_iphoneos-arm64e.deb"
mkdir -p packages
rm -f packages/*.deb

cp control control.as-arch-bak

verify_deb() {
	DEB="$1"; SCHEME="$2"; OK=1
	TMPD=$(mktemp -d 2>/dev/null || echo "/tmp/as-debcheck.$$"); mkdir -p "$TMPD"
	DEB_ABS="$(pwd)/$DEB"
	(cd "$TMPD" && ar -x "$DEB_ABS" >/dev/null 2>&1) || { echo "[FAIL] [$SCHEME] ar 解包失败"; rm -rf "$TMPD"; return 1; }
	TARD=$(ls "$TMPD"/data.tar* 2>/dev/null | head -n1)
	[ -z "$TARD" ] && { echo "[FAIL] [$SCHEME] 无 data.tar"; rm -rf "$TMPD"; return 1; }
	LIST=$(tar -tf "$TARD" 2>/dev/null)
	JB=$(printf '%s\n' "$LIST" | grep -c 'var/jb' || true)
	if [ "$SCHEME" = rootless ] && [ "$JB" -eq 0 ]; then echo "[FAIL] [$SCHEME] 缺 var/jb 条目"; OK=0; fi
	if [ "$SCHEME" = roothide ] && [ "$JB" -ne 0 ]; then echo "[FAIL] [$SCHEME] 含 var/jb 条目"; OK=0; fi

	# control Architecture 必须与越狱类型一致，否则 dpkg 拒绝安装
	CTRLD="$TMPD/ctrl"; mkdir -p "$CTRLD"
	tar -xzf "$TMPD/control.tar.gz" -C "$CTRLD" 2>/dev/null || true
	CTRLF=$(find "$CTRLD" -name control 2>/dev/null | head -n1)
	if [ -n "$CTRLF" ]; then
		DEBARCH=$(grep -m1 '^Architecture:' "$CTRLF" | sed 's/^Architecture:[[:space:]]*//')
		if [ "$SCHEME" = roothide ]; then EXP=iphoneos-arm64e; else EXP=iphoneos-arm64; fi
		if [ "$DEBARCH" != "$EXP" ]; then echo "[FAIL] [$SCHEME] Architecture=$DEBARCH 应为 $EXP"; OK=0; fi
	fi

	# 核心文件 + 设置页入口
	for pat in 'MobileSubstrate/DynamicLibraries/AliNfcTap.dylib' \
	           'MobileSubstrate/DynamicLibraries/AliNfcTap.plist' \
	           'PreferenceLoader/Preferences/AliNfcTapPrefs.plist' \
	           'PreferenceBundles/AliNfcTapPrefs.bundle/Info.plist' \
	           'PreferenceBundles/AliNfcTapPrefs.bundle/AliNfcTapPrefs'; do
		printf '%s\n' "$LIST" | grep -q "$pat" || { echo "[FAIL] [$SCHEME] 缺 $pat"; OK=0; }
	done
	echo "[i] [$SCHEME] var/jb 条目数: $JB"
	tar -xf "$TARD" -C "$TMPD" 2>/dev/null || true
	DYLIB=$(find "$TMPD" -name 'AliNfcTap.dylib' -type f 2>/dev/null | head -n1)
	if [ -n "$DYLIB" ]; then
		ARCHS=$(lipo -archs "$DYLIB" 2>/dev/null || file "$DYLIB")
		echo "[i] [$SCHEME] dylib 架构: $ARCHS"
		printf '%s' "$ARCHS" | grep -q arm64e || { echo "[FAIL] [$SCHEME] 缺 arm64e"; OK=0; }
		printf '%s' "$ARCHS" | grep -q arm64 || { echo "[FAIL] [$SCHEME] 缺 arm64"; OK=0; }
	else
		echo "[FAIL] [$SCHEME] 找不到 AliNfcTap.dylib"; OK=0
	fi
	rm -rf "$TMPD"
	[ "$OK" = 1 ]
}

build_one() {
	SCHEME="$1"
	if [ "$SCHEME" = roothide ]; then DPKG_ARCH=iphoneos-arm64e; else DPKG_ARCH=iphoneos-arm64; fi
	echo; echo "==================== 编译 $SCHEME ($DPKG_ARCH) ===================="
	sed -i '' "s/^Architecture:.*/Architecture: $DPKG_ARCH/" control 2>/dev/null \
		|| sed -i "s/^Architecture:.*/Architecture: $DPKG_ARCH/" control
	make clean >/dev/null 2>&1 || true
	if [ "$SCHEME" = rootless ]; then
		make package ARCHS="$ARCH_LIST" \
			THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_INSTALL_PREFIX=/var/jb \
			THEOS_PACKAGE_ARCH="$DPKG_ARCH" THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip \
			FINALPACKAGE=1
		DEB="$DEB_ARM64"
	else
		make package ARCHS="$ARCH_LIST" \
			THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_INSTALL_PREFIX= \
			THEOS_PACKAGE_ARCH="$DPKG_ARCH" THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip \
			FINALPACKAGE=1
		DEB="$DEB_ARM64E"
	fi
	[ -f "$DEB" ] || { echo "[!!] [$SCHEME] 没找到产物 $DEB"; return 1; }
	if verify_deb "$DEB" "$SCHEME"; then echo "==> [$SCHEME] 体检通过: $DEB"; return 0; fi
	echo "==> [$SCHEME] 体检失败，不回传"; return 1
}

if [ "$ONLY" = both ] || [ "$ONLY" = rootless ]; then
	build_one rootless && BUILT="$BUILT $DEB_ARM64" || FAILED="$FAILED rootless"
fi
if [ "$ONLY" = both ] || [ "$ONLY" = roothide ]; then
	build_one roothide && BUILT="$BUILT $DEB_ARM64E" || FAILED="$FAILED roothide"
fi

cp control.as-arch-bak control
rm -f control.as-arch-bak

echo; echo "==================== 结果 ===================="
ls -l packages/*.deb 2>/dev/null || true
echo "[i] rootless 包内应有 var/jb；roothide 包内不应有 var/jb"
[ -n "$FAILED" ] && echo "[!!] 失败布局: $FAILED"
[ -n "$FAILED" ] && exit 1
echo "ALL_BUILD_OK $BUILT"
