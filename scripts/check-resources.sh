#!/usr/bin/env bash
set -Eeuo pipefail

# Enforce the resource conventions from docs/resource-requests-limits.md:
#   - limits.memory equals requests.memory (no memory overcommit, no limit-less memory)
#   - limits.cpu is never set (omit the key; `cpu: null` only overrides a chart default)
#
# Files listed in scripts/resources-allowlist are the documented "bursty
# workloads" exception: the memory-equality rule is waived for them, the
# no-cpu-limit rule is not.
#
# yq converts each file to a JSON stream; jq does the whole scan and every
# comparison. No filtering happens in yq on purpose: this yq build's select()
# does not evaluate comparisons reliably and passed false positives through.
#
# The scan is structural rather than kind-specific, so it also covers Helm values
# files, CRD specs and vendored manifests, not just Deployment/StatefulSet specs.
# Volume claims (`requests.storage`) are ignored: that is a size, not a CPU/memory
# request. Encrypted `*.sops.yaml` files are skipped because their values are opaque.
#
# Usage: check-resources.sh [file ...]
# With no arguments, every kubernetes/**.yaml mentioning requests/limits is
# scanned; pre-commit passes the staged files (paths relative to the repo root).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

cd "${ROOT_DIR}"

# yq and jq are pinned in .mise.toml; fall back to running them through mise
# when the shim is not on PATH (pre-commit hooks and other CI-less environments).
if command -v yq >/dev/null 2>&1; then YQ=(yq); else YQ=(mise x -- yq); fi
if command -v jq >/dev/null 2>&1; then JQ=(jq); else JQ=(mise x -- jq); fi

# One output line per violating resources block. A block violates when limits.cpu
# is set (an explicit null is fine: it overrides a chart default) or when
# requests.memory differs from limits.memory, including when one side is missing.
# The comparison is literal, so equal quantities must be spelled identically.
# enforce_eq=false (an allowlisted bursty file) drops the memory-equality clause
# only; the limits.cpu rule always applies. It must be a JSON boolean, not 0/1:
# in jq only false and null are falsy, so a numeric 0 would stay truthy.
# $enforce_eq is jq's, not the shell's: it arrives via --argjson below.
# shellcheck disable=SC2016
JQ_FILTER='
    .. | objects
    | select(has("requests") or has("limits"))
    | {rm: (.requests.memory? // null),
       lm: (.limits.memory? // null),
       lc: (.limits.cpu? // null)}
    | select((.lc != null) or ($enforce_eq and (.rm != .lm)))
    | "requests.memory: \(.rm // "none"), limits.memory: \(.lm // "none"), limits.cpu: \(.lc // "none")"
'

# Path-B exceptions (docs/resource-requests-limits.md, "Bursty workloads"):
# repo-relative paths of files allowed to run with limits.memory above
# requests.memory. Matching is exact against the path given on the command
# line (pre-commit passes repo-relative paths); anything else is linted in
# full, so a mis-spelled entry fails closed.
ALLOWLIST_FILE="${SCRIPT_DIR}/resources-allowlist"

is_allowlisted() {
    local file="$1" entry
    [[ -f "${ALLOWLIST_FILE}" ]] || return 1
    # "|| [[ -n ... ]]" also processes a final line without a trailing newline.
    while IFS= read -r entry || [[ -n "${entry}" ]]; do
        entry="${entry%%"#"*}"
        entry="${entry#"${entry%%[![:space:]]*}"}"
        entry="${entry%"${entry##*[![:space:]]}"}"
        if [[ -n "${entry}" && "${file}" == "${entry}" ]]; then
            return 0
        fi
    done <"${ALLOWLIST_FILE}"
    return 1
}

if [[ $# -gt 0 ]]; then
    files=("$@")
else
    # Files that could plausibly carry a resources block; keeps the full scan fast.
    mapfile -d '' -t files < <(grep -rlZ -E '^[[:space:]]*(requests|limits):' \
        --include='*.yaml' --include='*.yml' kubernetes || true)
fi

violations=0
for file in "${files[@]}"; do
    case "${file}" in
    *.sops.yaml | *.sops.yml) continue ;;
    esac

    enforce_eq=true
    if is_allowlisted "${file}"; then
        enforce_eq=false
    fi

    if ! report="$(
        {
            "${YQ[@]}" -o=json -I0 '.' "${file}" | "${JQ[@]}" -r --argjson enforce_eq "${enforce_eq}" "${JQ_FILTER}"
        } 2>&1
    )"; then
        log error "could not scan ${file}" "detail=${report}"
    fi

    while IFS= read -r line; do
        [[ -n "${line}" ]] || continue
        violations=$((violations + 1))
        log warn "${file}" "${line}"
    done <<<"${report}"
done

if ((violations == 0)); then
    log info "resource conventions ok" "files=${#files[@]}"
else
    log error "resource conventions violated: memory request must equal the memory limit, and no cpu limit may be set" \
        "violations=${violations}" "docs=docs/resource-requests-limits.md"
fi
