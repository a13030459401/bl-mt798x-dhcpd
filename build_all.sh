#!/bin/bash
# build_all.sh - Batch build ATF + U-Boot FIP/BL2 images for all MT798x models
#
# Usage:
#   ./build_all.sh [OPTIONS]
#   VERSION=SP2 VARIANT=default ./build_all.sh
#
# Options:
#   --list              Print discovered build targets and exit
#   --help, -h          Show this help message and exit
#
# Environment Variables:
#   VERSION             2025 | SP1 | SP2 | all | comma-list   (default: SP2)
#   VARIANT             default | ubootmod | nonmbm | openwrt | all | comma-list (default: default)
#   SOC_FILTER          all | mt7981 | mt7986 | mt7987 | mt7988 (default: all)
#   MODEL               all | <board> | <soc>_<board>         (default: all)
#   FSTHEME             bootstrap | gl | mtk                  (default: bootstrap)
#   MULTI_LAYOUT        0 | 1                                 (default: 1)
#   FIXED_MTDPARTS      0 | 1                                 (default: 1)
#   FIP_COMPRESS        0 | 1                                 (default: 1)
#   COPY_BL2            0 | 1                                 (default: 1)
#   TELNETD             0 | 1                                 (default: 1)
#   NET_ABORT           0 | 1                                 (default: 1)
#   IPADDR              Default U-Boot IP address             (default: 192.168.1.1)
#   SIMG                0 | 1                                 (default: 0)
#   UBIMNG              0 | 1                                 (default: 0)
#   NAND_RAW            0 | 1                                 (default: 0)
#   SHARD_INDEX         1-based shard index                   (default: 1)
#   SHARD_TOTAL         Total shard count                     (default: 1)
#   OUTPUT_DIR          Output directory                      (default: output)
#   LOG_DIR             Log directory                         (default: logs)
#   SUMMARY_FILE        Optional Markdown summary output path (default: empty)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

VERSION="${VERSION:-SP2}"
VARIANT="${VARIANT:-default}"
SOC_FILTER="${SOC_FILTER:-all}"
MODEL="${MODEL:-all}"
FSTHEME="${FSTHEME:-bootstrap}"
MULTI_LAYOUT="${MULTI_LAYOUT:-1}"
FIXED_MTDPARTS="${FIXED_MTDPARTS:-1}"
FIP_COMPRESS="${FIP_COMPRESS:-1}"
COPY_BL2="${COPY_BL2:-1}"
TELNETD="${TELNETD:-1}"
NET_ABORT="${NET_ABORT:-1}"
IPADDR="${IPADDR:-192.168.1.1}"
SIMG="${SIMG:-0}"
UBIMNG="${UBIMNG:-0}"
NAND_RAW="${NAND_RAW:-0}"
SHARD_INDEX="${SHARD_INDEX:-1}"
SHARD_TOTAL="${SHARD_TOTAL:-1}"
OUTPUT_DIR="${OUTPUT_DIR:-output}"
LOG_DIR="${LOG_DIR:-logs}"
SUMMARY_FILE="${SUMMARY_FILE:-}"

LIST_ONLY=0

usage() {
	sed -n '2,/^[^#]/p' "$0" | grep -E '^#( |$)' | sed 's/^# \?//'
	exit 0
}

for arg in "$@"; do
	case "${arg}" in
		--help|-h) usage ;;
		--list) LIST_ONLY=1 ;;
		*)
			echo "Error: unknown argument '${arg}'" >&2
			exit 1
			;;
	esac
done

if ! [[ "${SHARD_INDEX}" =~ ^[0-9]+$ ]] || ! [[ "${SHARD_TOTAL}" =~ ^[0-9]+$ ]] || [ "${SHARD_TOTAL}" -lt 1 ] || [ "${SHARD_INDEX}" -lt 1 ] || [ "${SHARD_INDEX}" -gt "${SHARD_TOTAL}" ]; then
	echo "Error: invalid SHARD_INDEX=${SHARD_INDEX} / SHARD_TOTAL=${SHARD_TOTAL}" >&2
	exit 1
fi

expand_versions() {
	local input="$1"
	input="$(echo "${input}" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
	if [ "${input}" = "all" ] || [ "${input}" = "ALL" ]; then
		echo "SP1 SP2 2025"
		return 0
	fi
	local out=()
	local item
	IFS=',' read -ra items <<< "${input}"
	for item in "${items[@]}"; do
		item="$(echo "${item}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
		case "${item}" in
			2025) out+=("2025") ;;
			SP1|sp1) out+=("SP1") ;;
			SP2|sp2) out+=("SP2") ;;
			*)
				echo "Error: unsupported VERSION='${item}' (expected 2025/SP1/SP2/all)" >&2
				return 1
				;;
		esac
	done
	echo "${out[*]}"
}

expand_variants() {
	local input="${1,,}"
	input="$(echo "${input}" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
	if [ "${input}" = "all" ]; then
		echo "default ubootmod nonmbm openwrt"
		return 0
	fi
	local out=()
	local item
	IFS=',' read -ra items <<< "${input}"
	for item in "${items[@]}"; do
		item="$(echo "${item}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
		case "${item}" in
			default|ubootmod|nonmbm|openwrt) out+=("${item}") ;;
			*)
				echo "Error: unsupported VARIANT='${item}' (expected default/ubootmod/nonmbm/openwrt/all)" >&2
				return 1
				;;
		esac
	done
	echo "${out[*]}"
}

resolve_dirs() {
	local ver="$1"
	local var="$2"
	local atf_root=""
	local uboot_root="uboot-mtk-20250711"
	case "${ver}" in
		2025) atf_root="atf-20250711" ;;
		SP1)  atf_root="atf-20240117-bacca82a8" ;;
		SP2)  atf_root="atf-20260123" ;;
		*) return 1 ;;
	esac
	case "${var}" in
		default)
			ATF_CFG_DIR="${atf_root}/configs"
			UBOOT_CFG_DIR="${uboot_root}/configs"
			;;
		ubootmod)
			ATF_CFG_DIR="${atf_root}/configs"
			UBOOT_CFG_DIR="${uboot_root}/configs-fit"
			;;
		nonmbm)
			ATF_CFG_DIR="${atf_root}/configs-nonmbm"
			UBOOT_CFG_DIR="${uboot_root}/configs-nonmbm"
			;;
		openwrt)
			ATF_CFG_DIR="${atf_root}/configs"
			UBOOT_CFG_DIR="${uboot_root}/configs-openwrt"
			;;
		*) return 1 ;;
	esac
}

discover_targets() {
	local ver="$1"
	local var="$2"
	resolve_dirs "${ver}" "${var}"
	if [ ! -d "${ATF_CFG_DIR}" ] || [ ! -d "${UBOOT_CFG_DIR}" ]; then
		return 0
	fi

	local atf_list uboot_list
	atf_list="$(mktemp)"
	uboot_list="$(mktemp)"
	find -L "${ATF_CFG_DIR}" -maxdepth 1 -type f -name '*_defconfig' ! -name '*_multi_layout_defconfig' -printf '%f\n' \
		| sed 's/_defconfig$//' | sort -u > "${atf_list}"
	find -L "${UBOOT_CFG_DIR}" -maxdepth 1 -type f -name '*_defconfig' ! -name '*_multi_layout_defconfig' -printf '%f\n' \
		| sed 's/_defconfig$//' | sort -u > "${uboot_list}"

	model_matches() {
		local m_entry="$1"
		local m_board="$2"
		[ "${MODEL}" = "all" ] && return 0
		local item
		local IFS=','
		for item in ${MODEL}; do
			item="$(echo "${item}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
			[ -n "${item}" ] || continue
			if [ "${m_entry}" = "${item}" ] || [ "${m_board}" = "${item}" ]; then
				return 0
			fi
		done
		return 1
	}

	local entry soc board
	while IFS= read -r entry; do
		[ -z "${entry}" ] && continue
		soc="${entry%%_*}"
		board="${entry#*_}"
		if [ "${SOC_FILTER}" != "all" ] && [ "${soc}" != "${SOC_FILTER}" ]; then
			continue
		fi
		if ! model_matches "${entry}" "${board}"; then
			continue
		fi
		printf '%s|%s|%s|%s\n' "${ver}" "${var}" "${soc}" "${board}"
	done < <(comm -12 "${atf_list}" "${uboot_list}")

	rm -f "${atf_list}" "${uboot_list}"
}

read -ra VERSIONS_ARR <<< "$(expand_versions "${VERSION}")"
read -ra VARIANTS_ARR <<< "$(expand_variants "${VARIANT}")"

ALL_JOBS=()
for ver in "${VERSIONS_ARR[@]}"; do
	for var in "${VARIANTS_ARR[@]}"; do
		while IFS= read -r job; do
			[ -n "${job}" ] && ALL_JOBS+=("${job}")
		done < <(discover_targets "${ver}" "${var}")
	done
done

TOTAL_JOBS="${#ALL_JOBS[@]}"
if [ "${TOTAL_JOBS}" -eq 0 ]; then
	echo "Error: no buildable targets discovered (VERSION=${VERSION}, VARIANT=${VARIANT}, SOC_FILTER=${SOC_FILTER}, MODEL=${MODEL})." >&2
	exit 1
fi

SHARD_JOBS=()
for ((i = 0; i < TOTAL_JOBS; i++)); do
	if (( i % SHARD_TOTAL == SHARD_INDEX - 1 )); then
		SHARD_JOBS+=("${ALL_JOBS[$i]}")
	fi
done

if [ "${LIST_ONLY}" = "1" ]; then
	for job in "${SHARD_JOBS[@]}"; do
		IFS='|' read -r ver var soc board <<< "${job}"
		printf '%s %s %s_%s\n' "${ver}" "${var}" "${soc}" "${board}"
	done
	exit 0
fi

echo "==========================================================================="
echo "  MT798x Batch Build (Shard ${SHARD_INDEX}/${SHARD_TOTAL})"
echo "  Total targets: ${TOTAL_JOBS} | Shard targets: ${#SHARD_JOBS[@]}"
echo "  VERSION=${VERSION} VARIANT=${VARIANT} SOC_FILTER=${SOC_FILTER} MODEL=${MODEL}"
echo "  FSTHEME=${FSTHEME} MULTI_LAYOUT=${MULTI_LAYOUT} FIXED_MTDPARTS=${FIXED_MTDPARTS}"
echo "  FIP_COMPRESS=${FIP_COMPRESS} COPY_BL2=${COPY_BL2} TELNETD=${TELNETD} NET_ABORT=${NET_ABORT} IPADDR=${IPADDR} SIMG=${SIMG}"
echo "==========================================================================="

if [ "${#SHARD_JOBS[@]}" -eq 0 ]; then
	echo "No targets assigned to shard ${SHARD_INDEX}/${SHARD_TOTAL}."
	exit 0
fi

mkdir -p "${OUTPUT_DIR}" "${LOG_DIR}"
chmod +x ./build.sh

embed_dir="uboot-mtk-20250711/failsafe/embedded"
if [ -f "${embed_dir}/package.json" ] && { [ ! -f "${embed_dir}/.npm-install-done" ] || [ ! -d "${embed_dir}/node_modules/terser" ]; }; then
	if [ -d "/opt/failsafe-embedded/node_modules/terser" ]; then
		echo "[SETUP] Using pre-cached failsafe JS dependencies from /opt/failsafe-embedded..."
		rm -rf "${embed_dir}/node_modules"
		cp -a /opt/failsafe-embedded/node_modules "${embed_dir}/node_modules"
		touch "${embed_dir}/.npm-install-done"
	else
		echo "[SETUP] Installing failsafe JS build dependencies..."
		(cd "${embed_dir}" && npm install --no-audit --no-fund)
		touch "${embed_dir}/.npm-install-done"
	fi
fi

if [ "${SHARD_TOTAL}" -gt 1 ]; then
	MODEL_LIST_FILE="model_list_shard_${SHARD_INDEX}.txt"
else
	MODEL_LIST_FILE="model_list.txt"
fi
: > "${MODEL_LIST_FILE}"

success_count=0
fail_count=0
shard_total_jobs="${#SHARD_JOBS[@]}"
shard_start_ts=$(date +%s)
SUMMARY_ROWS=()

idx=0
for job in "${SHARD_JOBS[@]}"; do
	idx=$((idx + 1))
	IFS='|' read -r ver var soc board <<< "${job}"

	eff_multi="${MULTI_LAYOUT}"
	eff_fixed="${FIXED_MTDPARTS}"
	if [ "${var}" = "ubootmod" ] || [ "${var}" = "openwrt" ]; then
		eff_multi=0
		eff_fixed=0
	fi

	log_file="${LOG_DIR}/build-${ver}-${var}-${soc}_${board}.log"
	t0=$(date +%s)

	if env -u MAKEFLAGS -u MAKELEVEL -u MFLAGS \
		SOC="${soc}" BOARD="${board}" VERSION="${ver}" VARIANT="${var}" \
		FSTHEME="${FSTHEME}" MULTI_LAYOUT="${eff_multi}" FIXED_MTDPARTS="${eff_fixed}" \
		SIMG="${SIMG}" UBIMNG="${UBIMNG}" TELNETD="${TELNETD}" NET_ABORT="${NET_ABORT}" IPADDR="${IPADDR}" NAND_RAW="${NAND_RAW}" \
		COPY_BL2="${COPY_BL2}" FIP_COMPRESS="${FIP_COMPRESS}" SILENT="Y" \
		./build.sh > "${log_file}" 2>&1; then
		rc=0
	else
		rc=$?
	fi

	t1=$(date +%s)
	elapsed=$((t1 - t0))

	if [ "${rc}" -eq 0 ]; then
		success_count=$((success_count + 1))
		printf '[%d/%d] PASS %s/%s %s_%s (%ds)\n' "${idx}" "${shard_total_jobs}" "${ver}" "${var}" "${soc}" "${board}" "${elapsed}"
		printf '%s_%s (%s/%s)\n' "${soc}" "${board}" "${ver}" "${var}" >> "${MODEL_LIST_FILE}"
		SUMMARY_ROWS+=("| ${ver} | ${var} | \`${soc}_${board}\` | PASS | ${elapsed}s |")
	else
		fail_count=$((fail_count + 1))
		printf '[%d/%d] FAIL %s/%s %s_%s (rc=%d, %ds)\n' "${idx}" "${shard_total_jobs}" "${ver}" "${var}" "${soc}" "${board}" "${rc}" "${elapsed}" >&2
		echo "--- Last 40 lines of ${log_file} ---" >&2
		tail -n 40 "${log_file}" >&2 || true
		echo "-----------------------------------" >&2
		SUMMARY_ROWS+=("| ${ver} | ${var} | \`${soc}_${board}\` | FAIL (rc=${rc}) | ${elapsed}s |")
	fi
done

if [ "${OUTPUT_DIR}" != "output" ] && [ -d "output" ]; then
	shopt -s nullglob
	for f in output/*; do
		cp -f "$f" "${OUTPUT_DIR}/"
	done
	shopt -u nullglob
fi

if [ "${SHARD_TOTAL}" -eq 1 ]; then
	if compgen -G "${OUTPUT_DIR}/*.bin" > /dev/null || compgen -G "${OUTPUT_DIR}/*.img" > /dev/null; then
		(
			cd "${OUTPUT_DIR}"
			md5sum *.bin *.img 2>/dev/null | sort -k2 > MD5SUMS.txt || true
			sha256sum *.bin *.img 2>/dev/null | sort -k2 > SHA256SUMS.txt || true
		)
	fi
fi

shard_end_ts=$(date +%s)
total_elapsed=$((shard_end_ts - shard_start_ts))

echo "==========================================================================="
echo "  Shard ${SHARD_INDEX}/${SHARD_TOTAL} summary: total=${shard_total_jobs}, passed=${success_count}, failed=${fail_count}, duration=${total_elapsed}s"
echo "==========================================================================="

render_summary() {
	echo "### Shard ${SHARD_INDEX}/${SHARD_TOTAL} Build Summary"
	echo ""
	echo "- **Total**: ${shard_total_jobs} | **Passed**: ${success_count} | **Failed**: ${fail_count} | **Duration**: ${total_elapsed}s"
	echo ""
	echo "| Version | Variant | Board | Status | Duration |"
	echo "| --- | --- | --- | --- | --- |"
	local row
	for row in "${SUMMARY_ROWS[@]}"; do
		echo "${row}"
	done
	echo ""
}

if [ -n "${SUMMARY_FILE}" ]; then
	render_summary > "${SUMMARY_FILE}"
fi

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
	render_summary >> "${GITHUB_STEP_SUMMARY}"
fi

if [ "${fail_count}" -gt 0 ]; then
	exit 1
fi
