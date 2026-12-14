#!/usr/bin/env bash
# Test harness for scripts/install.sh
# Uses temp directories to isolate tests from the real home directory.

# Counter file for cross-subshell pass/fail tracking
COUNTER_FILE=$(mktemp)
echo "0 0" > "$COUNTER_FILE"
FAILURES_FILE=$(mktemp)
trap 'rm -f "$COUNTER_FILE" "$FAILURES_FILE"' EXIT

_increment_pass() {
    local pass fail
    read -r pass fail < "$COUNTER_FILE"
    echo "$((pass + 1)) $fail" > "$COUNTER_FILE"
}

_increment_fail() {
    local msg="$1"
    local pass fail
    read -r pass fail < "$COUNTER_FILE"
    echo "$pass $((fail + 1))" > "$COUNTER_FILE"
    echo "  - $msg" >> "$FAILURES_FILE"
}

# --- Harness helpers ---

assert_equals() {
    local expected="$1" actual="$2" msg="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo "  PASS: $msg"
        _increment_pass
    else
        echo "  FAIL: $msg"
        echo "    expected: $(printf '%q' "$expected")"
        echo "    actual:   $(printf '%q' "$actual")"
        _increment_fail "$msg"
    fi
}

assert_symlink_target() {
    local expected_target="$1" link_path="$2" msg="$3"
    local actual
    actual=$(readlink "$link_path" 2>/dev/null)
    assert_equals "$expected_target" "$actual" "$msg"
}

assert_path_exists() {
    local path="$1" msg="$2"
    if [[ -e "$path" || -L "$path" ]]; then
        echo "  PASS: $msg"
        _increment_pass
    else
        echo "  FAIL: $msg (path does not exist: $path)"
        _increment_fail "$msg"
    fi
}

assert_path_not_exists() {
    local path="$1" msg="$2"
    if [[ ! -e "$path" && ! -L "$path" ]]; then
        echo "  PASS: $msg"
        _increment_pass
    else
        echo "  FAIL: $msg (path unexpectedly exists: $path)"
        _increment_fail "$msg"
    fi
}

run_test() {
    local name="$1"
    shift
    echo ""
    echo "TEST: $name"
    (
        local tmp_home tmp_dotfiles
        tmp_home=$(mktemp -d)
        tmp_dotfiles=$(mktemp -d)
        trap 'rm -rf "$tmp_home" "$tmp_dotfiles"' EXIT
        TMP_HOME="$tmp_home" TMP_DOTFILES="$tmp_dotfiles" "$@"
    )
}

run_installer() {
    local subcmd="$1"
    HOME="$TMP_HOME" DOTFILES_DIR="$TMP_DOTFILES" bash "$(dirname "$0")/install.sh" "$subcmd"
}

# --- Test runner ---

echo "Running dotfiles installer tests..."

# --- Name derivation tests ---

test_derive_target_from_file() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bash_profile.symlink"

    local output
    output=$(HOME="$TMP_HOME" DOTFILES_DIR="$TMP_DOTFILES" bash "$(dirname "$0")/install.sh" _test_derive_target "$TMP_DOTFILES/bash/bash_profile.symlink")
    assert_equals "$TMP_HOME/.bash_profile" "$output" "file: derives correct target path"
}

test_derive_target_from_directory() {
    mkdir -p "$TMP_DOTFILES/vim/vim.symlink"

    local output
    output=$(HOME="$TMP_HOME" DOTFILES_DIR="$TMP_DOTFILES" bash "$(dirname "$0")/install.sh" _test_derive_target "$TMP_DOTFILES/vim/vim.symlink")
    assert_equals "$TMP_HOME/.vim" "$output" "directory: derives correct target path"
}

run_test "derive target - file" test_derive_target_from_file
run_test "derive target - directory" test_derive_target_from_directory

# --- Install: happy path ---

test_install_creates_file_symlink() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"

    run_installer install

    assert_symlink_target "$TMP_DOTFILES/bash/bashrc.symlink" "$TMP_HOME/.bashrc" \
        "install: creates file symlink"
}

test_install_creates_directory_symlink() {
    mkdir -p "$TMP_DOTFILES/vim/vim.symlink"
    touch "$TMP_DOTFILES/vim/vim.symlink/vimrc"

    run_installer install

    assert_symlink_target "$TMP_DOTFILES/vim/vim.symlink" "$TMP_HOME/.vim" \
        "install: creates directory symlink"
}

test_install_creates_dotfiles_symlink() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"

    run_installer install

    assert_symlink_target "$TMP_DOTFILES" "$TMP_HOME/.dotfiles" \
        "install: creates ~/.dotfiles symlink"
}

test_install_idempotent() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"

    run_installer install
    run_installer install  # second run

    assert_symlink_target "$TMP_DOTFILES/bash/bashrc.symlink" "$TMP_HOME/.bashrc" \
        "install: idempotent — symlink unchanged after second install"
    assert_path_not_exists "$TMP_HOME/.bashrc.backup" \
        "install: idempotent — no spurious backup created"
}

run_test "install - creates file symlink" test_install_creates_file_symlink
run_test "install - creates directory symlink" test_install_creates_directory_symlink
run_test "install - creates ~/.dotfiles symlink" test_install_creates_dotfiles_symlink
run_test "install - idempotent" test_install_idempotent

# --- Install: conflict handling ---

test_install_backs_up_existing_file() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"
    echo "original content" > "$TMP_HOME/.bashrc"

    run_installer install

    assert_symlink_target "$TMP_DOTFILES/bash/bashrc.symlink" "$TMP_HOME/.bashrc" \
        "conflict: symlink created after backup"
    assert_path_exists "$TMP_HOME/.bashrc.backup" \
        "conflict: original file backed up"
    assert_equals "original content" "$(cat "$TMP_HOME/.bashrc.backup")" \
        "conflict: backup contains original content"
}

test_install_backs_up_existing_directory() {
    mkdir -p "$TMP_DOTFILES/vim/vim.symlink"
    mkdir -p "$TMP_HOME/.vim/autoload"

    run_installer install

    assert_symlink_target "$TMP_DOTFILES/vim/vim.symlink" "$TMP_HOME/.vim" \
        "conflict dir: symlink created after backup"
    assert_path_exists "$TMP_HOME/.vim.backup" \
        "conflict dir: original directory backed up"
    assert_path_exists "$TMP_HOME/.vim.backup/autoload" \
        "conflict dir: backup contains original directory contents"
}

test_install_skips_when_backup_already_exists() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"
    echo "original" > "$TMP_HOME/.bashrc"
    echo "prior backup" > "$TMP_HOME/.bashrc.backup"

    run_installer install 2>&1 > /dev/null

    assert_path_not_exists "$TMP_HOME/.bashrc.backup.backup" \
        "skip: no new backup created when backup exists"
    # The symlink should NOT have been created (item was skipped)
    local target_is_symlink=false
    [[ -L "$TMP_HOME/.bashrc" ]] && target_is_symlink=true
    assert_equals "false" "$target_is_symlink" \
        "skip: symlink not created when backup already exists"
    assert_equals "prior backup" "$(cat "$TMP_HOME/.bashrc.backup")" \
        "skip: existing backup not overwritten"
}

run_test "install - backs up existing file" test_install_backs_up_existing_file
run_test "install - backs up existing directory" test_install_backs_up_existing_directory
run_test "install - skips when backup already exists" test_install_skips_when_backup_already_exists

# --- Uninstall ---

test_uninstall_removes_owned_symlink() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"

    run_installer install
    run_installer uninstall

    assert_path_not_exists "$TMP_HOME/.bashrc" \
        "uninstall: removes owned symlink"
}

test_uninstall_restores_backup() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"
    echo "original" > "$TMP_HOME/.bashrc"

    run_installer install   # backs up .bashrc, creates symlink
    run_installer uninstall # removes symlink, restores backup

    assert_path_not_exists "$TMP_HOME/.bashrc.backup" \
        "uninstall: backup file removed after restore"
    local is_symlink=false
    [[ -L "$TMP_HOME/.bashrc" ]] && is_symlink=true
    assert_equals "false" "$is_symlink" \
        "uninstall: restored path is not a symlink"
    assert_equals "original" "$(cat "$TMP_HOME/.bashrc")" \
        "uninstall: restored file has original content"
}

test_uninstall_skips_non_owned_symlink() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"
    local other_target
    other_target=$(mktemp)
    ln -s "$other_target" "$TMP_HOME/.bashrc"

    run_installer uninstall

    assert_symlink_target "$other_target" "$TMP_HOME/.bashrc" \
        "uninstall: does not remove symlink pointing elsewhere"
    rm -f "$other_target"
}

test_uninstall_skips_plain_file() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"
    echo "not a symlink" > "$TMP_HOME/.bashrc"

    run_installer uninstall

    assert_path_exists "$TMP_HOME/.bashrc" \
        "uninstall: does not remove plain file"
    assert_equals "not a symlink" "$(cat "$TMP_HOME/.bashrc")" \
        "uninstall: plain file content unchanged"
}

test_uninstall_removes_dotfiles_symlink() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"

    run_installer install
    run_installer uninstall

    assert_path_not_exists "$TMP_HOME/.dotfiles" \
        "uninstall: removes ~/.dotfiles symlink"
}

test_uninstall_restores_dotfiles_backup() {
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"
    local prior_dotfiles
    prior_dotfiles=$(mktemp -d)
    ln -s "$prior_dotfiles" "$TMP_HOME/.dotfiles"

    run_installer install   # backs up existing ~/.dotfiles, creates new one
    run_installer uninstall # removes new ~/.dotfiles, restores backup

    assert_symlink_target "$prior_dotfiles" "$TMP_HOME/.dotfiles" \
        "uninstall: restores backed-up ~/.dotfiles symlink"
    rm -rf "$prior_dotfiles"
}

run_test "uninstall - removes owned symlink" test_uninstall_removes_owned_symlink
run_test "uninstall - restores backup" test_uninstall_restores_backup
run_test "uninstall - skips non-owned symlink" test_uninstall_skips_non_owned_symlink
run_test "uninstall - skips plain file" test_uninstall_skips_plain_file
run_test "uninstall - removes ~/.dotfiles symlink" test_uninstall_removes_dotfiles_symlink
run_test "uninstall - restores ~/.dotfiles backup" test_uninstall_restores_dotfiles_backup

# --- Integration: full round-trip ---

test_full_round_trip() {
    # Set up a dotfiles structure with multiple topics
    mkdir -p "$TMP_DOTFILES/bash"
    touch "$TMP_DOTFILES/bash/bashrc.symlink"
    touch "$TMP_DOTFILES/bash/bash_profile.symlink"
    mkdir -p "$TMP_DOTFILES/git"
    touch "$TMP_DOTFILES/git/gitconfig.symlink"
    mkdir -p "$TMP_DOTFILES/vim/vim.symlink"
    touch "$TMP_DOTFILES/vim/vim.symlink/vimrc"
    mkdir -p "$TMP_DOTFILES/aws"  # topic with no .symlink items

    # Pre-existing file that should be backed up
    echo "my gitconfig" > "$TMP_HOME/.gitconfig"

    # Install
    run_installer install

    assert_symlink_target "$TMP_DOTFILES/bash/bashrc.symlink"       "$TMP_HOME/.bashrc"       "round-trip: .bashrc linked"
    assert_symlink_target "$TMP_DOTFILES/bash/bash_profile.symlink" "$TMP_HOME/.bash_profile" "round-trip: .bash_profile linked"
    assert_symlink_target "$TMP_DOTFILES/git/gitconfig.symlink"     "$TMP_HOME/.gitconfig"    "round-trip: .gitconfig linked"
    assert_symlink_target "$TMP_DOTFILES/vim/vim.symlink"           "$TMP_HOME/.vim"          "round-trip: .vim dir linked"
    assert_symlink_target "$TMP_DOTFILES"                           "$TMP_HOME/.dotfiles"     "round-trip: .dotfiles linked"
    assert_path_exists "$TMP_HOME/.gitconfig.backup"                                          "round-trip: pre-existing .gitconfig backed up"
    assert_equals "my gitconfig" "$(cat "$TMP_HOME/.gitconfig.backup")"                      "round-trip: backup has correct content"

    # Uninstall
    run_installer uninstall

    assert_path_not_exists "$TMP_HOME/.bashrc"       "round-trip: .bashrc removed after uninstall"
    assert_path_not_exists "$TMP_HOME/.bash_profile" "round-trip: .bash_profile removed after uninstall"
    assert_path_not_exists "$TMP_HOME/.vim"          "round-trip: .vim removed after uninstall"
    assert_path_not_exists "$TMP_HOME/.dotfiles"     "round-trip: .dotfiles removed after uninstall"
    assert_path_not_exists "$TMP_HOME/.gitconfig.backup" "round-trip: .gitconfig.backup removed after restore"
    assert_equals "my gitconfig" "$(cat "$TMP_HOME/.gitconfig")"  "round-trip: .gitconfig restored with correct content"
}

run_test "full round-trip: install then uninstall" test_full_round_trip

# --- Claude Code config (claude/ -> ~/.claude/) ---

make_claude_fixture() {
    mkdir -p "$TMP_DOTFILES/claude/skills/myskill" "$TMP_DOTFILES/claude/agents"
    echo "rules" > "$TMP_DOTFILES/claude/CLAUDE.md"
    echo "sl" > "$TMP_DOTFILES/claude/statusline-command.sh"
    echo "skill" > "$TMP_DOTFILES/claude/skills/myskill/SKILL.md"
    echo "agent" > "$TMP_DOTFILES/claude/agents/guardian.md"
}

test_claude_file_link() {
    make_claude_fixture
    run_installer install >/dev/null
    assert_symlink_target "$TMP_DOTFILES/claude/CLAUDE.md" "$TMP_HOME/.claude/CLAUDE.md" \
        "claude: CLAUDE.md linked"
    assert_symlink_target "$TMP_DOTFILES/claude/statusline-command.sh" "$TMP_HOME/.claude/statusline-command.sh" \
        "claude: statusline linked"
}

test_claude_skill_dir_link() {
    make_claude_fixture
    run_installer install >/dev/null
    assert_symlink_target "$TMP_DOTFILES/claude/skills/myskill" "$TMP_HOME/.claude/skills/myskill" \
        "claude: skill directory linked as a whole"
}

test_claude_agent_link() {
    make_claude_fixture
    run_installer install >/dev/null
    assert_symlink_target "$TMP_DOTFILES/claude/agents/guardian.md" "$TMP_HOME/.claude/agents/guardian.md" \
        "claude: agent linked"
}

test_claude_creates_missing_dirs() {
    make_claude_fixture
    assert_path_not_exists "$TMP_HOME/.claude" "claude: ~/.claude absent before install"
    run_installer install >/dev/null
    assert_equals "yes" "$([[ -d $TMP_HOME/.claude/skills && ! -L $TMP_HOME/.claude/skills ]] && echo yes)" \
        "claude: missing ~/.claude/skills created as real directory"
    assert_equals "yes" "$([[ -d $TMP_HOME/.claude/agents && ! -L $TMP_HOME/.claude/agents ]] && echo yes)" \
        "claude: missing ~/.claude/agents created as real directory"
}

test_claude_backs_up_existing() {
    make_claude_fixture
    mkdir -p "$TMP_HOME/.claude/skills/myskill"
    echo "old" > "$TMP_HOME/.claude/CLAUDE.md"
    run_installer install >/dev/null
    assert_symlink_target "$TMP_DOTFILES/claude/CLAUDE.md" "$TMP_HOME/.claude/CLAUDE.md" \
        "claude backup: file linked"
    assert_equals "old" "$(cat "$TMP_HOME/.claude/CLAUDE.md.backup")" \
        "claude backup: existing CLAUDE.md backed up"
    assert_path_exists "$TMP_HOME/.claude/skills/myskill.backup" \
        "claude backup: existing skill directory backed up"
}

test_claude_skips_when_backup_exists() {
    make_claude_fixture
    mkdir -p "$TMP_HOME/.claude"
    echo "orig" > "$TMP_HOME/.claude/CLAUDE.md"
    echo "prior" > "$TMP_HOME/.claude/CLAUDE.md.backup"
    local rc=0
    run_installer install >/dev/null 2>&1 || rc=$?
    assert_equals "orig" "$(cat "$TMP_HOME/.claude/CLAUDE.md")" \
        "claude skip: original left in place"
    assert_equals "prior" "$(cat "$TMP_HOME/.claude/CLAUDE.md.backup")" \
        "claude skip: prior backup untouched"
    assert_equals "1" "$rc" "claude skip: install reports one error"
}

test_claude_idempotent() {
    make_claude_fixture
    run_installer install >/dev/null
    local out
    out=$(run_installer install 2>&1)
    assert_equals "0" "$(find "$TMP_HOME" -name '*.backup' | wc -l | tr -d ' ')" \
        "claude idempotent: no backups after second install"
    assert_equals "0" "$(echo "$out" | grep -c 'linked .*->' )" \
        "claude idempotent: second run links nothing new"
    assert_symlink_target "$TMP_DOTFILES/claude/skills/myskill" "$TMP_HOME/.claude/skills/myskill" \
        "claude idempotent: link unchanged"
}

test_claude_uninstall_restores_backup() {
    make_claude_fixture
    mkdir -p "$TMP_HOME/.claude"
    echo "old" > "$TMP_HOME/.claude/CLAUDE.md"
    run_installer install >/dev/null
    run_installer uninstall >/dev/null
    assert_equals "old" "$(cat "$TMP_HOME/.claude/CLAUDE.md")" \
        "claude uninstall: backup restored"
    assert_equals "0" "$(find "$TMP_HOME/.claude" -type l | wc -l | tr -d ' ')" \
        "claude uninstall: no symlinks remain"
}

test_claude_uninstall_skips_unowned() {
    make_claude_fixture
    mkdir -p "$TMP_HOME/.claude"
    echo "x" > "$TMP_HOME/other"
    ln -s "$TMP_HOME/other" "$TMP_HOME/.claude/CLAUDE.md"
    run_installer uninstall >/dev/null
    assert_symlink_target "$TMP_HOME/other" "$TMP_HOME/.claude/CLAUDE.md" \
        "claude uninstall: foreign symlink left alone"
}

test_claude_unmanaged_untouched() {
    make_claude_fixture
    mkdir -p "$TMP_HOME/.claude/projects" "$TMP_HOME/.claude/skills/synced" "$TMP_HOME/.claude/skills/new-web-app"
    echo keep > "$TMP_HOME/.claude/settings.json"
    echo keep > "$TMP_HOME/.claude/settings.local.json"
    echo keep > "$TMP_HOME/.claude/skills/synced/x"
    run_installer install >/dev/null
    run_installer uninstall >/dev/null
    assert_equals "keep" "$(cat "$TMP_HOME/.claude/settings.json")" "claude unmanaged: settings.json untouched"
    assert_equals "keep" "$(cat "$TMP_HOME/.claude/settings.local.json")" "claude unmanaged: settings.local.json untouched"
    assert_equals "keep" "$(cat "$TMP_HOME/.claude/skills/synced/x")" "claude unmanaged: skills/synced untouched"
    assert_path_exists "$TMP_HOME/.claude/projects" "claude unmanaged: projects/ untouched"
    assert_path_exists "$TMP_HOME/.claude/skills/new-web-app" "claude unmanaged: skills/new-web-app untouched"
}

test_claude_not_picked_by_symlink_pass() {
    make_claude_fixture
    run_installer install >/dev/null
    assert_path_not_exists "$TMP_HOME/.CLAUDE.md" "claude: no stray ~/.CLAUDE.md from first pass"
    assert_path_not_exists "$TMP_HOME/.claude.backup" "claude: ~/.claude itself not linked or backed up"
}

test_claude_ignores_extras() {
    make_claude_fixture
    touch "$TMP_DOTFILES/claude/skills/.DS_Store" "$TMP_DOTFILES/claude/agents/.gitkeep"
    mkdir -p "$TMP_DOTFILES/claude/other"; touch "$TMP_DOTFILES/claude/other/x"
    run_installer install >/dev/null
    assert_path_not_exists "$TMP_HOME/.claude/skills/.DS_Store" "claude extras: dotfile in skills ignored"
    assert_path_not_exists "$TMP_HOME/.claude/agents/.gitkeep" "claude extras: dotfile in agents ignored"
    assert_path_not_exists "$TMP_HOME/.claude/other" "claude extras: other subdirectories ignored"
    assert_equals "no" "$([[ -L $TMP_HOME/.claude/skills/myskill/SKILL.md ]] && echo yes || echo no)" \
        "claude extras: files inside a skill not linked individually"
    assert_equals "4" "$(find "$TMP_HOME/.claude" -type l | wc -l | tr -d ' ')" \
        "claude extras: exactly the 4 fixture items linked (plus none else)"
}

test_claude_skips_when_parent_links_into_repo() {
    make_claude_fixture
    mkdir -p "$TMP_HOME/.claude"
    ln -s "$TMP_DOTFILES/claude/skills" "$TMP_HOME/.claude/skills"
    run_installer install >/dev/null 2>&1
    assert_equals "skill" "$(cat "$TMP_DOTFILES/claude/skills/myskill/SKILL.md")" \
        "claude self-link: repo skill content intact"
    assert_path_not_exists "$TMP_DOTFILES/claude/skills/myskill.backup" \
        "claude self-link: repo item not moved to backup"
}

test_claude_uninstall_restores_dir_backup() {
    make_claude_fixture
    mkdir -p "$TMP_HOME/.claude/skills/myskill"
    echo old > "$TMP_HOME/.claude/skills/myskill/f"
    run_installer install >/dev/null
    run_installer uninstall >/dev/null
    assert_equals "old" "$(cat "$TMP_HOME/.claude/skills/myskill/f")" "claude uninstall: directory backup restored"
}

test_claude_uninstall_without_claude_dir() {
    mkdir -p "$TMP_DOTFILES/bash"; touch "$TMP_DOTFILES/bash/bashrc.symlink"
    run_installer install >/dev/null
    run_installer uninstall >/dev/null
    assert_equals "0" "$?" "claude: install/uninstall fine with no claude/ topic"
    assert_path_not_exists "$TMP_HOME/.claude" "claude: no ~/.claude created without claude/ topic"
}

run_test "claude - ignores dotfiles and extra paths" test_claude_ignores_extras
run_test "claude - parent symlinked into repo is skipped" test_claude_skips_when_parent_links_into_repo
run_test "claude - uninstall restores directory backup" test_claude_uninstall_restores_dir_backup
run_test "claude - no claude/ topic" test_claude_uninstall_without_claude_dir
run_test "claude - file link" test_claude_file_link
run_test "claude - skill dir link" test_claude_skill_dir_link
run_test "claude - agent link" test_claude_agent_link
run_test "claude - missing ~/.claude/skills created" test_claude_creates_missing_dirs
run_test "claude - backup of existing ~/.claude/CLAUDE.md" test_claude_backs_up_existing
run_test "claude - skip when backup exists" test_claude_skips_when_backup_exists
run_test "claude - idempotent second install" test_claude_idempotent
run_test "claude - uninstall restores backup" test_claude_uninstall_restores_backup
run_test "claude - uninstall skips unowned symlink" test_claude_uninstall_skips_unowned
run_test "claude - unmanaged ~/.claude entries untouched" test_claude_unmanaged_untouched
run_test "claude - not handled by symlink pass" test_claude_not_picked_by_symlink_pass

# --- Results ---

echo ""
read -r PASS FAIL < "$COUNTER_FILE"
echo "Results: $PASS passed, $FAIL failed"
if [[ $FAIL -gt 0 ]]; then
    echo "Failed tests:"
    cat "$FAILURES_FILE"
    exit 1
fi
exit 0
