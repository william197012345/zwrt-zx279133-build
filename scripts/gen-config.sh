#!/usr/bin/env bash
# ============================================================================
# 把「机型 + 插件选择」翻译成一份 .config 种子
#
#   bash scripts/gen-config.sh build/seed.config
#
# 输入全部走环境变量（工作流里的 INPUT_*）：
#   INPUT_DEVICE / INPUT_PASSWALL / INPUT_OPENCLASH / INPUT_ISTORE / INPUT_ADGUARDHOME
#   INPUT_ZEROTIER / INPUT_UPNP_WOL_DDNS / INPUT_DISKMAN / INPUT_DIAG_TOOLS
#   INPUT_PORT_BLIND / INPUT_INITRAMFS / INPUT_EXTRA_PACKAGES
#
# 输出：
#   <out>                        .config 种子（交给 cp -> zwrt/.config）
#   <out 同目录>/expected-packages.txt   期望进固件的包名，编译后拿 manifest 逐项核对
# ============================================================================
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="${1:-build/seed.config}"

DEVICE="${INPUT_DEVICE:-skyworth_sk-d840n}"
PASSWALL="${INPUT_PASSWALL:-standard}"
OPENCLASH="${INPUT_OPENCLASH:-false}"
ISTORE="${INPUT_ISTORE:-false}"
ADGUARDHOME="${INPUT_ADGUARDHOME:-false}"
ZEROTIER="${INPUT_ZEROTIER:-false}"
UPNP_WOL_DDNS="${INPUT_UPNP_WOL_DDNS:-true}"
DISKMAN="${INPUT_DISKMAN:-false}"
DIAG_TOOLS="${INPUT_DIAG_TOOLS:-true}"
PORT_BLIND="${INPUT_PORT_BLIND:-true}"
INITRAMFS="${INPUT_INITRAMFS:-true}"
EXTRA_PACKAGES="${INPUT_EXTRA_PACKAGES:-}"

# 已知机型（写错机型名时给个提示，不硬拦——上游新增机型也能直接填）
KNOWN_DEVICES="
zte_f7005mv3 zte_f7005tv3 zte_f7015mv3 zte_f7015tv3 zte_f7015uv3b
zte_f7615mv3 zte_f7615mv30 zte_f7615uv3b
zte_g7615 zte_g7615a zte_g7615av5 zte_g7615v2 zte_g7606v6 zte_g7611v2
zte_g7715v5 zte_g100s-17n3 zte_hx5_fm1pro zte_zxslc-sr1010 zte_zxslc-sr1010-max zte_zxslc-sr7420
skyworth_sk-d840n skyworth_sk-d841n skyworth_sk-d847n skyworth_sk-d849n-cu
star_sg350h star_sg651h star_sg659hz cmdc_hx5-9salite cmdc_dcmg150 cmcc_fxm6000
"

is_true() {
  case "${1:-false}" in
    true|TRUE|True|1|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

frag() {
  local name="$1"
  local f="$REPO_ROOT/configs/plugins/${name}"
  if [ ! -f "$f" ]; then
    echo "ERROR: 找不到插件片段 $f" >&2
    exit 1
  fi
  {
    echo ""
    echo "# ===== ${name} ====="
    cat "$f"
  } >> "$OUT"
}

case " $(echo $KNOWN_DEVICES) " in
  *" ${DEVICE} "*) ;;
  *) echo "WARN: ${DEVICE} 不在脚本的已知机型表里，按新机型继续（确认 target/linux/zte/image/boards 下有这个 profile）" ;;
esac

mkdir -p "$(dirname "$OUT")"
: > "$OUT"

# ---------- 1. 基础 + 机型 ----------
{
  echo "# 由 scripts/gen-config.sh 自动生成，请改 configs/ 下的片段而不是改这里"
  echo "# device=${DEVICE} passwall=${PASSWALL} openclash=${OPENCLASH} istore=${ISTORE}"
  echo ""
  cat "$REPO_ROOT/configs/base.config"
  echo ""
  echo "# ===== 机型 ====="
  echo "CONFIG_TARGET_zte_zx279133_DEVICE_${DEVICE}=y"
  if is_true "$INITRAMFS"; then
    echo "# 首刷/救砖用的内存版 initramfs.itb"
    echo "CONFIG_TARGET_ROOTFS_INITRAMFS=y"
  fi
} >> "$OUT"

# ---------- 2. PassWall ----------
case "$PASSWALL" in
  none)
    echo "PassWall: 跳过" ;;
  standard)
    frag passwall-core.config ;;
  full)
    frag passwall-core.config
    frag passwall-full.config ;;
  *)
    echo "ERROR: passwall 档位只支持 none / standard / full，收到 ${PASSWALL}" >&2
    exit 1 ;;
esac

# ---------- 3. 其他插件 ----------
if is_true "$OPENCLASH";      then frag openclash.config;      fi
if is_true "$ISTORE";         then frag istore.config;         fi
if is_true "$ADGUARDHOME";    then frag adguardhome.config;    fi
if is_true "$ZEROTIER";       then frag zerotier.config;       fi
if is_true "$UPNP_WOL_DDNS";  then frag upnp-wol-ddns.config;  fi
if is_true "$DISKMAN";        then frag diskman.config;        fi
if is_true "$DIAG_TOOLS";     then frag diag-tools.config;     fi
if is_true "$PORT_BLIND";     then frag port-blind.config;     fi

# ---------- 4. 额外包 ----------
# `!包名` 表示强制排除，优先级最高：先把它从上面的插件片段里删干净，再写"未选中"。
# （同一个符号在种子里既 =y 又 is not set，kconfig 按后出现的算，但校验脚本会认为矛盾）
if [ -n "$EXTRA_PACKAGES" ]; then
  for p in $EXTRA_PACKAGES; do
    case "$p" in
      '!'*)
        name=${p#!}
        if grep -qxF "CONFIG_PACKAGE_${name}=y" "$OUT"; then
          echo "NOTE: ${name} 在插件片段里被选中，但 extra_packages 用 ! 排除了 —— 以排除为准"
        fi
        sed -i "\|^CONFIG_PACKAGE_${name}=y$|d" "$OUT"
        ;;
    esac
  done

  {
    echo ""
    echo "# ===== 额外包（工作流 extra_packages 输入） ====="
  } >> "$OUT"
  for p in $EXTRA_PACKAGES; do
    case "$p" in
      '!'*) echo "# CONFIG_PACKAGE_${p#!} is not set" >> "$OUT" ;;
      *)    echo "CONFIG_PACKAGE_${p}=y" >> "$OUT" ;;
    esac
  done
fi

# ---------- 5. 期望包清单（去掉 _INCLUDE_ 这类开关项，它们不是包） ----------
EXPECTED="$(dirname "$OUT")/expected-packages.txt"
grep -E '^CONFIG_PACKAGE_[A-Za-z0-9_.+-]+=y$' "$OUT" \
  | sed -e 's/^CONFIG_PACKAGE_//' -e 's/=y$//' \
  | grep -v '_INCLUDE_' \
  | sort -u > "$EXPECTED"

echo "===== 种子生成完成 ====="
echo "  机型      : ${DEVICE}"
echo "  PassWall  : ${PASSWALL}"
echo "  OpenClash : ${OPENCLASH}"
echo "  iStore    : ${ISTORE}"
echo "  其他      : adguardhome=${ADGUARDHOME} zerotier=${ZEROTIER} upnp/wol/ddns=${UPNP_WOL_DDNS} diskman=${DISKMAN} diag=${DIAG_TOOLS}"
echo "  WAN/LAN盲插: ${PORT_BLIND}"
echo "  initramfs : ${INITRAMFS}"
echo "  包数量    : $(wc -l < "$EXPECTED")（详见 ${EXPECTED}）"
