#!/usr/bin/env bash

# DOTFILES_DIR and HOME can be overridden via environment variables (used by tests).
DOTFILES_DIR="${DOTFILES_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"

# Derive the $HOME target path for a given *.symlink item.
# Input:  full path like /path/to/dotfiles/topic/name.symlink
# Output: $HOME/.name
derive_target() {
    local item="$1"
    local base
    base=$(basename "$item")
    local name="${base%.symlink}"
    echo "$HOME/.$name"
}

# Find all *.symlink items at exactly depth 2 (topic/*.symlink).
# Does NOT use -L; does not follow symlinks during traversal.
find_symlink_items() {
    find "$DOTFILES_DIR" -mindepth 2 -maxdepth 2 -name "*.symlink"
}

# Find Claude Code config items under claude/ that map to ~/.claude/<same path>:
# top-level files, plus each entry directly under claude/skills and claude/agents.
find_claude_items() {
    local root="$DOTFILES_DIR/claude"
    [[ -d "$root" ]] || return 0
    find "$root" -mindepth 1 -maxdepth 1 -type f -not -name '.*'
    local sub
    for sub in skills agents; do
        [[ -d "$root/$sub" ]] && find "$root/$sub" -mindepth 1 -maxdepth 1 -not -name '.*'
    done
    return 0
}

# Target in ~/.claude for a claude/ item.
derive_claude_target() {
    echo "$HOME/.claude${1#"$DOTFILES_DIR/claude"}"
}

# Back up $1 to $1.backup.
# Returns 0 on success, 1 if backup already exists (prints warning).
backup_path() {
    local path="$1"
    local backup="${path}.backup"
    if [[ -e "$backup" || -L "$backup" ]]; then
        echo "WARNING: $backup already exists, skipping $path" >&2
        return 1
    fi
    mv "$path" "$backup"
}

# Install a single item. Target defaults to derive_target (*.symlink items).
# Returns 0 on success, 1 on error.
install_item() {
    local item="$1"
    local target="${2:-$(derive_target "$item")}"

    # Idempotency: already correctly linked
    if [[ -L "$target" ]] && [[ "$(readlink "$target")" == "$item" ]]; then
        echo "  skipping $target (already linked)"
        return 0
    fi

    # Target exists but is wrong: back it up
    if [[ -e "$target" || -L "$target" ]]; then
        if ! backup_path "$target"; then
            return 1
        fi
        echo "  backed up $target -> ${target}.backup"
    fi

    if ln -s "$item" "$target"; then
        echo "  linked $target -> $item"
        return 0
    else
        echo "ERROR: failed to create symlink $target -> $item" >&2
        return 1
    fi
}

do_install() {
    local errors=0

    # Step 1: create ~/.dotfiles -> $DOTFILES_DIR
    local dotfiles_link="$HOME/.dotfiles"
    if [[ -L "$dotfiles_link" ]] && [[ "$(readlink "$dotfiles_link")" == "$DOTFILES_DIR" ]]; then
        echo "  skipping $dotfiles_link (already linked)"
    elif [[ -e "$dotfiles_link" || -L "$dotfiles_link" ]]; then
        if backup_path "$dotfiles_link"; then
            echo "  backed up $dotfiles_link -> ${dotfiles_link}.backup"
            ln -s "$DOTFILES_DIR" "$dotfiles_link" && echo "  linked $dotfiles_link -> $DOTFILES_DIR" || ((errors++))
        else
            ((errors++))
        fi
    else
        ln -s "$DOTFILES_DIR" "$dotfiles_link" && echo "  linked $dotfiles_link -> $DOTFILES_DIR" || ((errors++))
    fi

    # Step 2: install each *.symlink item
    while IFS= read -r item; do
        install_item "$item" || ((errors++))
    done < <(find_symlink_items)

    # Step 3: install Claude Code config into ~/.claude
    while IFS= read -r item; do
        local target
        target=$(derive_claude_target "$item")
        if ! mkdir -p "$(dirname "$target")"; then
            echo "ERROR: failed to create $(dirname "$target")" >&2
            ((errors++))
            continue
        fi
        # Guard: if the target's parent dir is itself a link into the repo,
        # the target resolves to the item; linking would clobber the repo.
        if [[ "$(cd "$(dirname "$target")" && pwd -P)" == "$(cd "$(dirname "$item")" && pwd -P)" ]]; then
            echo "  skipping $target (parent directory resolves into the repo)"
            continue
        fi
        install_item "$item" "$target" || ((errors++))
    done < <(find_claude_items)

    return $errors
}

# Remove the symlink $2 if it points at $1, restoring any backup.
# Returns 0 on success or skip, 1 on error.
uninstall_item() {
    local item="$1" target="$2"

    # Only act on symlinks we own
    if [[ ! -L "$target" ]]; then
        echo "  skipping $target (not a symlink)"
        return 0
    fi
    if [[ "$(readlink "$target")" != "$item" ]]; then
        echo "  skipping $target (not owned by this installer)"
        return 0
    fi

    if ! rm "$target"; then
        echo "ERROR: failed to remove $target" >&2
        return 1
    fi
    echo "  removed $target"

    # Restore backup if one exists
    local backup="${target}.backup"
    if [[ -e "$backup" || -L "$backup" ]]; then
        if mv "$backup" "$target"; then
            echo "  restored ${backup} -> $target"
        else
            echo "ERROR: failed to restore $backup" >&2
            return 1
        fi
    fi
    return 0
}

do_uninstall() {
    local errors=0

    # Step 1: uninstall each *.symlink item
    while IFS= read -r item; do
        uninstall_item "$item" "$(derive_target "$item")" || ((errors++))
    done < <(find_symlink_items)

    # Step 1b: uninstall Claude Code config items
    while IFS= read -r item; do
        uninstall_item "$item" "$(derive_claude_target "$item")" || ((errors++))
    done < <(find_claude_items)

    # Step 2: remove ~/.dotfiles symlink (done last)
    local dotfiles_link="$HOME/.dotfiles"
    if [[ -L "$dotfiles_link" ]] && [[ "$(readlink "$dotfiles_link")" == "$DOTFILES_DIR" ]]; then
        if rm "$dotfiles_link"; then
            echo "  removed $dotfiles_link"
            local dotfiles_backup="${dotfiles_link}.backup"
            if [[ -e "$dotfiles_backup" || -L "$dotfiles_backup" ]]; then
                if mv "$dotfiles_backup" "$dotfiles_link"; then
                    echo "  restored $dotfiles_backup -> $dotfiles_link"
                else
                    echo "ERROR: failed to restore $dotfiles_backup" >&2
                    ((errors++))
                fi
            fi
        else
            echo "ERROR: failed to remove $dotfiles_link" >&2
            ((errors++))
        fi
    fi

    return $errors
}

# --- Subcommand dispatch ---

cmd="${1:-}"

case "$cmd" in
    install)
        do_install
        exit $?
        ;;
    uninstall)
        do_uninstall
        exit $?
        ;;
    _test_derive_target)
        derive_target "$2"
        ;;
    *)
        echo "Usage: install.sh [install|uninstall]" >&2
        exit 1
        ;;
esac
