#!/usr/bin/env bash
# Install Hyde gallery themes in batches (no fzf required).
# Requires: hyde-shell, jq, git

set -euo pipefail

BATCH_SIZE=5
SKIP_CLONE=false
SKIP_INSTALLED=false

GALLERY_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/hyde/gallery-database"
GALLERY_URL="https://github.com/HyDE-Project/hyde-gallery.git"
JSON="${GALLERY_DIR}/hyde-themes.json"
THEMES_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/hyde/themes"

usage() {
	cat <<EOF
Usage: $(basename "$0") [options]

Install all themes from the Hyde gallery catalog in batches.

Options:
  -b, --batch-size N    Themes per batch (default: 5, 0 = all at once)
      --skip-clone      Use existing gallery index (skip git clone)
      --skip-installed  Skip themes already in ~/.config/hyde/themes
  -h, --help            Show this help

Examples:
  $(basename "$0")                          # 5 themes per batch
  $(basename "$0") -b 10 --skip-installed  # resume install
  $(basename "$0") --skip-clone -b 0        # all remaining, one batch

Disk: plan ~8-12 GB total if keeping clone caches; ~5 GB if you delete
      ~/.cache/hyde/themepatcher after install.

Requires: hyde-shell, jq, git
EOF
}

is_installed() {
	[[ -d "${THEMES_DIR}/$1" ]]
}

ensure_gallery_index() {
	if $SKIP_CLONE && [[ ! -f "$JSON" ]]; then
		echo "Error: --skip-clone set but $JSON not found." >&2
		echo "Run without --skip-clone first, or:" >&2
		echo "  git clone --depth 1 $GALLERY_URL $GALLERY_DIR" >&2
		exit 1
	fi

	if [[ -f "$JSON" ]]; then
		echo "Using gallery index: $JSON"
		return
	fi

	echo "Cloning gallery index (~324 MB, one-time)..."
	git clone --depth 1 --progress "$GALLERY_URL" "$GALLERY_DIR"
}

main() {
	while [[ $# -gt 0 ]]; do
		case "$1" in
		-b | --batch-size)
			BATCH_SIZE="${2:?missing value for $1}"
			shift 2
			;;
		--skip-clone)
			SKIP_CLONE=true
			shift
			;;
		--skip-installed)
			SKIP_INSTALLED=true
			shift
			;;
		-h | --help)
			usage
			exit 0
			;;
		*)
			echo "Unknown option: $1" >&2
			usage >&2
			exit 1
			;;
		esac
	done

	for cmd in hyde-shell jq git; do
		command -v "$cmd" >/dev/null || {
			echo "Error: '$cmd' not found in PATH" >&2
			exit 1
		}
	done

	ensure_gallery_index

	mapfile -t ALL_THEMES < <(jq -r '.[].THEME' "$JSON" | sort)
	SELECTED=()

	for theme in "${ALL_THEMES[@]}"; do
		if $SKIP_INSTALLED && is_installed "$theme"; then
			continue
		fi
		SELECTED+=("$theme")
	done

	total=${#SELECTED[@]}
	if ((total == 0)); then
		echo "All gallery themes are already installed."
		exit 0
	fi

	effective_batch=$BATCH_SIZE
	if ((effective_batch <= 0)); then
		effective_batch=$total
	fi
	total_batches=$(((total + effective_batch - 1) / effective_batch))

	echo ""
	echo "Installing $total theme(s) in $total_batches batch(es) of up to $effective_batch..."
	echo ""

	ok=0
	fail=0
	failed_names=()

	for ((i = 0; i < total; i += effective_batch)); do
		batch_num=$(((i / effective_batch) + 1))
		batch=("${SELECTED[@]:i:effective_batch}")

		echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
		echo "Batch $batch_num/$total_batches (${#batch[@]} theme(s))"
		echo "──────────────────────────────────────────────────"

		for theme in "${batch[@]}"; do
			url=$(jq -r --arg t "$theme" '.[] | select(.THEME == $t) | .LINK' "$JSON")
			echo ""
			echo "📦 $theme"
			if hyde-shell theme.patch "$theme" "$url" --skipcaching; then
				((ok++)) || true
			else
				echo "❌ Failed: $theme"
				failed_names+=("$theme")
				((fail++)) || true
			fi
		done
	done

	echo ""
	echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
	echo "Done: $ok succeeded, $fail failed"
	if ((${#failed_names[@]} > 0)); then
		echo "Failed themes:"
		printf '  • %s\n' "${failed_names[@]}"
	fi
	echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
	echo ""
	echo "Reloading HyDE..."
	hyde-shell reload

	if ((${#failed_names[@]} > 0)); then
		exit 1
	fi
}

main "$@"
