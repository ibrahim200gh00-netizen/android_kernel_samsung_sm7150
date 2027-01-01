#!/usr/bin/env bash

set -euo pipefail

KERNEL_DIR=$(pwd)
if [[ "$#" -lt 4 ]]; then
    echo "Usage: $0 <a70q|a71> <device-alias> <soc-dtb-name> <release-id>" >&2
    exit 2
fi

DEVICE="$1"
DEVICE2="$2"
SOC="$3"
RELEASE_TS="$4"
OUT_DIR="$KERNEL_DIR/out"
AK3_DIR="$OUT_DIR/AnyKernel3"
DEFCONFIG_TARGET="temp_defconfig"

if [[ "$DEVICE" == "a70q" ]]; then
    OUT_DIR="$KERNEL_DIR/out-a70q"
    DEFCONFIG_TARGET="a70q_temp_defconfig"
elif [[ "$DEVICE" != "a71" ]]; then
    echo "Unsupported device: $DEVICE" >&2
    exit 2
fi

AK3_DIR="$OUT_DIR/AnyKernel3"
DEFCONFIG_FILE="$KERNEL_DIR/arch/arm64/configs/$DEFCONFIG_TARGET"
BUILD_JOBS="${BUILD_JOBS:-$(nproc)}"
if [[ ! "$BUILD_JOBS" =~ ^[1-9][0-9]*$ ]]; then
    echo "BUILD_JOBS must be a positive integer" >&2
    exit 2
fi

if [[ -n "${LLVM:-}" ]]; then
    LLVM_VERSION="$LLVM"
elif command -v clang-18 >/dev/null 2>&1; then
    LLVM_VERSION="-18"
else
    LLVM_VERSION="1"
fi

BUILD_MAKE_ARGS=(
    "-j$BUILD_JOBS"
    -C "$KERNEL_DIR"
    "O=$OUT_DIR"
    "DTC_EXT=$KERNEL_DIR/tools/dtc"
    CONFIG_BUILD_ARM64_DT_OVERLAY=y
    ARCH=arm64
    CROSS_COMPILE=aarch64-linux-gnu-
    "LLVM=$LLVM_VERSION"
    "LLVM_IAS=${LLVM_IAS:-1}"
)

DEFCONFIG_CREATED=0
cleanup_defconfig() {
    if [[ "$DEFCONFIG_CREATED" == "1" ]]; then
        rm -f "$DEFCONFIG_FILE"
    fi
}
trap cleanup_defconfig EXIT

build_kernel() {
    echo "-----------------------------------------------"
    echo "Beginning kernel compilation for $DEVICE..."
    echo "-----------------------------------------------"

    mkdir -p "$OUT_DIR"

    if [[ -e "$DEFCONFIG_FILE" ]]; then
        echo "Refusing to overwrite existing defconfig: $DEFCONFIG_FILE" >&2
        return 1
    fi

    cat "arch/arm64/configs/sdmmagpie_defconfig" "arch/arm64/configs/$DEVICE.config" > "$DEFCONFIG_FILE"
    DEFCONFIG_CREATED=1

    if [[ "$DEVICE" == "a70q" ]]; then
        cat arch/arm64/configs/droidspaces.config arch/arm64/configs/a70q-advanced.config >> "$DEFCONFIG_FILE"
    fi

    echo "
CONFIG_THINLTO=y
# CONFIG_LTO_NONE is not set
CONFIG_LTO_CLANG=y
    " >> "$DEFCONFIG_FILE"

    if ! make "${BUILD_MAKE_ARGS[@]}" "$DEFCONFIG_TARGET"; then
        return 1
    fi
    cleanup_defconfig
    DEFCONFIG_CREATED=0
}

build_dtb() {
    echo "-----------------------------------------------"
    echo "Building dtb..."
    echo "-----------------------------------------------"
    make "${BUILD_MAKE_ARGS[@]}" Image vmlinux modules dtbs
}

build_dtbo() {
    echo "-----------------------------------------------"
    echo "Building dtbo.img..."
    echo "-----------------------------------------------"
    mapfile -t DTBO_FILES < <(
        find "$OUT_DIR/arch/arm64/boot/dts/samsung/" \
            -type f -name "sm*150-sec-$DEVICE-eur-overlay-*.dtbo" | sort
    )
    if [[ "$DEVICE" == "a70q" && "${#DTBO_FILES[@]}" -ne 12 ]]; then
        echo "Expected 12 A70Q DTBO files, found ${#DTBO_FILES[@]}" >&2
        return 1
    fi
    if [[ "${#DTBO_FILES[@]}" -eq 0 ]]; then
        echo "No DTBO files found for $DEVICE" >&2
        return 1
    fi
    "$KERNEL_DIR/tools/mkdtimg" create "$OUT_DIR/dtbo.img" --page_size=4096 "${DTBO_FILES[@]}"
    if [[ "$DEVICE" == "a71" ]]; then
        cp "$OUT_DIR/dtbo.img" "$OUT_DIR/dtbo-$DEVICE.img"
    fi
}

build_boot() {
    echo "-----------------------------------------------"
    echo "Building boot.img..."
    echo "-----------------------------------------------"
    MKBOOTIMG="$(pwd)/mkbootimg/mkbootimg.py"
    OUT_KERNEL="$OUT_DIR/arch/arm64/boot/Image"
    DTB_OUT="$OUT_DIR/arch/arm64/boot/dts/qcom/$SOC.dtb"
    CMDLINE="console=null androidboot.hardware=qcom androidboot.memcg=1 lpm_levels.sleep_disabled=1 video=vfb:640x400,bpp=32,memsize=3072000 msm_rtb.filter=0x237 service_locator.enable=1 swiotlb=1 androidboot.usbcontroller=a600000.dwc3 firmware_class.path=/vendor/firmware_mnt/image nokaslr printk.devkmsg=on loop.max_part=7"
    BASE="0x00000000"
    KOFFSET="0x00008000"
    ROFFSET="0x02000000"
    SECOFFSET="0x00000000"
    DTBOFFSET="0x01f00000"
    TAGSOFFSET="0x01e00000"
    BOARD="SRPSF18B011"
    PAGESZ="4096"
    RAMDISK="$(pwd)/boot/ramdisk"
    MONTH="$(date +%Y-%m)"

    $MKBOOTIMG \
        --header_version 2 \
        --kernel "$OUT_KERNEL" \
        --ramdisk "$RAMDISK" \
        --dtb "$DTB_OUT" \
        --cmdline "$CMDLINE" \
        --base "$BASE" \
        --kernel_offset "$KOFFSET" \
        --ramdisk_offset "$ROFFSET" \
        --second_offset "$SECOFFSET" \
        --dtb_offset "$DTBOFFSET" \
        --tags_offset "$TAGSOFFSET" \
        --board "$BOARD" \
        --pagesize "$PAGESZ" \
        --os_version 16.0.0 \
        --os_patch_level "$MONTH" \
        --output "$OUT_DIR/boot-$DEVICE.img"
}

prepare_susfs() {
    echo "-----------------------------------------------"
    echo "Preparing SUSFS KSU module..."
    echo "-----------------------------------------------"

    local stage_dir="$OUT_DIR/susfs-module"
    mkdir -p "$stage_dir"
    cp -a "$KERNEL_DIR/fs/susfs/module/." "$stage_dir/"
    cp "$OUT_DIR/fs/susfs/susfs_guard_lkm.ko" "$stage_dir/lkm/susfs_guard_lkm.ko"
    llvm-strip -d "$stage_dir/lkm/susfs_guard_lkm.ko"
    rm -f "$stage_dir/lkm/placeholder"
    (cd "$stage_dir" && zip -r9 "$OUT_DIR/susfs4ksu-lkm-${RELEASE_TS}.zip" .)
}

prepare_ak3() {
    mkdir -p "$AK3_DIR"
    cp -a "$KERNEL_DIR/AnyKernel3/." "$AK3_DIR/"

    cd "$AK3_DIR"

    cp "$OUT_DIR/dtbo.img" dtbo.img
    cp "$OUT_DIR/arch/arm64/boot/Image" Image

    cp "$OUT_DIR/arch/arm64/boot/dts/qcom/$SOC.dtb" dtb

    sed -i "s/^device\.name1=.*/device.name1=${DEVICE}/" anykernel.sh
    sed -i "s/^device\.name2=.*/device.name2=${DEVICE2}/" anykernel.sh

    if [[ "$DEVICE" == "a70q" ]]; then
        local kernel_release package_name package_path package_contents
        local image_path
        kernel_release=$(<"$OUT_DIR/include/config/kernel.release")
        package_name="A70Q-${kernel_release}-${RELEASE_TS}.zip"
        package_path="$OUT_DIR/$package_name"
        package_contents="$OUT_DIR/package-contents.txt"
        image_path=$(find "$OUT_DIR" -type f -name Image -print -quit)
        if [[ -z "$image_path" ]]; then
            echo "A70Q kernel Image is missing under $OUT_DIR" >&2
            return 1
        fi
        cp "$image_path" "$AK3_DIR/Image"
        zip -qr "$package_path" .
        unzip -Z1 "$package_path" > "$package_contents"
        for required in Image dtb dtbo.img anykernel.sh META-INF/com/google/android/update-binary; do
            if ! grep -Fx "$required" "$package_contents" >/dev/null; then
                echo "Package is missing required file: $required" >&2
                rm -f "$package_contents"
                return 1
            fi
        done
        rm -f "$package_contents"
        echo "A70Q flashable package: $package_path"
    fi

    cd "$KERNEL_DIR"
}

build_kernel
build_dtb
build_dtbo
if [[ "$DEVICE" == "a71" ]]; then
    build_boot
    prepare_susfs
fi
prepare_ak3
