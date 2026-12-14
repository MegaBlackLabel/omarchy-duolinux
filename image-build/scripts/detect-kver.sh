#!/usr/bin/env bash
# detect-kver.sh <modules-dir>
#
# Print the duolinux kernel version directory name found under
# <modules-dir> (e.g. usr/lib/modules). Preference: newest *nf* dir
# (upstream duolinux kernels: 7.2.11-nf, 7.3.8-nf-va48, ...), else the
# newest dir at all. Exit 1 with no output when there is none.
#
# Lets build-alarm-duolite.sh consume newer duolinux ref images
# (v0.2.0+) without hardcoding the kernel release string.
set -u

dir="${1:-}"
if [[ -z "$dir" || ! -d "$dir" ]]; then
    exit 1
fi

shopt -s nullglob
entries=("$dir"/*/)
if [[ ${#entries[@]} -eq 0 ]]; then
    exit 1
fi

names=()
for e in "${entries[@]}"; do
    names+=("$(basename -- "$e")")
done

nf=()
for n in "${names[@]}"; do
    [[ "$n" == *nf* ]] && nf+=("$n")
done

pool=("${nf[@]}")
[[ ${#pool[@]} -eq 0 ]] && pool=("${names[@]}")

printf '%s\n' "${pool[@]}" | sort -V | tail -n 1
