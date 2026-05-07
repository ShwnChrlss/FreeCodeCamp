#!/usr/bin/env bash
# =============================================================
#  karis-git.sh — KARIS Git Workflow Manager
#  Place in: ~/KARIS/
#  Make executable: chmod +x karis-git.sh
#  Run with: ./karis-git.sh
#
#  CONCEPT: Shell scripting — automating repetitive tasks
#  This script wraps git commands into a menu-driven interface.
#  It handles the mechanical parts so you focus on the work.
#
#  COVERS:
#  Daily   → status, diff, save, push, pull
#  Undo    → reset soft/mixed/hard, amend, revert, discard
#  Stash   → save, list, restore, drop
#  Branch  → create, merge, delete
#  Release → version tagging, dev → main promotion
#  Setup   → init repo, connect GitHub, gitignore
# =============================================================

# CONCEPT: set -e
# Makes the script exit immediately if any command returns
# a non-zero exit code (non-zero = failure in Unix).
# We selectively disable this with || true for git commands
# that return non-zero in non-error situations (e.g. nothing to push).
set -e

# ── Colours ──────────────────────────────────────────────────
# ANSI escape codes for terminal colours.
# \033[ starts the escape sequence. 0m resets all formatting.
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BLUE='\033[0;34m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m' # No colour — resets to terminal default

# ── Output helpers ────────────────────────────────────────────
# CONCEPT: Functions as reusable named commands in bash
# These wrap echo with colour formatting.
# Usage: info "message" — cleaner than writing the full echo each time
info()    { echo -e "${CYAN}ℹ  $1${NC}"; }
success() { echo -e "${GREEN}✓  $1${NC}"; }
warn()    { echo -e "${YELLOW}⚠  $1${NC}"; }
error()   { echo -e "${RED}✗  $1${NC}"; exit 1; }
header()  {
  echo ""
  echo -e "${BOLD}${BLUE}$1${NC}"
  # printf repeats a character N times — here it draws a divider line
  echo -e "${DIM}$(printf '─%.0s' {1..50})${NC}"
}

# ── Confirm prompt ────────────────────────────────────────────
# CONCEPT: read -rp prompts the user for input
# -r: don't interpret backslashes
# -p: show prompt string
# [[ "$ans" =~ ^[Yy]$ ]] → regex match: only y or Y passes
confirm() {
  read -rp "$(echo -e "${YELLOW}?  $1 [y/N]: ${NC}")" ans
  [[ "$ans" =~ ^[Yy]$ ]]
}

# ── Get current branch ────────────────────────────────────────
# CONCEPT: On a brand-new repo, HEAD exists but has no target yet.
# rev-parse returns "HEAD" literally in that edge case.
# We detect this and read the branch name from .git/HEAD directly.
current_branch() {
  local branch
  branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
  if [[ -z "$branch" || "$branch" == "HEAD" ]]; then
    branch=$(cat "$(git rev-parse --git-dir)/HEAD" 2>/dev/null \
             | sed 's|ref: refs/heads/||')
  fi
  echo "${branch:-main}"
}

# ── Check if repo has any commits ────────────────────────────
# git rev-parse HEAD returns 0 if commits exist, non-zero if not
has_commits() {
  git rev-parse HEAD &>/dev/null
}

# =============================================================
#  SECTION 1 — STATUS AND INFO
# =============================================================

# ── Show repo status ──────────────────────────────────────────
show_status() {
  header "📊 Repository Status"
  echo -e "${BOLD}Branch:${NC}  $(current_branch)"
  echo -e "${BOLD}Remote:${NC}  $(git remote get-url origin 2>/dev/null || echo 'not connected')"
  echo ""

  # CONCEPT: git status --short
  # Shows changed files in compact format:
  # M  = modified, A = added, D = deleted, ?? = untracked
  git status --short

  echo ""
  info "Last 7 commits:"
  # CONCEPT: git log formatting
  # --oneline:  one line per commit (hash + message)
  # --graph:    ASCII art branch structure
  # --decorate: shows branch/tag labels
  # --all:      includes all branches not just current
  git log --oneline --graph --decorate --all -7 2>/dev/null \
    || echo "  No commits yet."
  echo ""
}

# ── View diff — what changed ──────────────────────────────────
# CONCEPT: git diff shows line-by-line changes
# Without --staged: shows unstaged changes (working dir vs last commit)
# With --staged:    shows staged changes (what will be committed)
view_diff() {
  header "🔍 View Changes"

  echo -e "${BOLD}What to diff?${NC}"
  echo "  1) Unstaged changes (working dir vs last commit)"
  echo "  2) Staged changes (what will be in the next commit)"
  echo "  3) All changes (staged + unstaged)"
  echo "  4) Changes in last commit"
  echo "  5) Diff between two branches"
  read -rp "$(echo -e "${YELLOW}?  Choice [1]: ${NC}")" dchoice

  case ${dchoice:-1} in
    1) git diff ;;
    2) git diff --staged ;;
    3) git diff HEAD ;;
    4)
      if ! has_commits; then
        warn "No commits yet."
        return
      fi
      # HEAD~1 = one commit before current HEAD
      git diff HEAD~1 HEAD 2>/dev/null || git show HEAD
      ;;
    5)
      read -rp "$(echo -e "${YELLOW}?  Branch 1: ${NC}")" b1
      read -rp "$(echo -e "${YELLOW}?  Branch 2: ${NC}")" b2
      git diff "$b1".."$b2"
      ;;
    *) git diff ;;
  esac
}

# =============================================================
#  SECTION 2 — SAVING WORK
# =============================================================

# ── Build a conventional commit message ──────────────────────
# CONCEPT: Conventional Commits — a standard format for commit messages
# Format: type(scope): description
# Makes history readable and enables changelog generation
build_commit_message() {
  echo ""
  echo -e "${BOLD}Commit type:${NC}"
  echo "  1) feat     — new feature or functionality"
  echo "  2) fix      — bug fix"
  echo "  3) refactor — code restructure, no behaviour change"
  echo "  4) style    — CSS, formatting, no logic change"
  echo "  5) docs     — documentation, comments, README"
  echo "  6) chore    — config, dependencies, build tools"
  echo "  7) test     — adding or updating tests"
  echo "  8) perf     — performance improvement"
  read -rp "$(echo -e "${YELLOW}?  Type [1]: ${NC}")" type_choice

  case ${type_choice:-1} in
    1) commit_type="feat" ;;
    2) commit_type="fix" ;;
    3) commit_type="refactor" ;;
    4) commit_type="style" ;;
    5) commit_type="docs" ;;
    6) commit_type="chore" ;;
    7) commit_type="test" ;;
    8) commit_type="perf" ;;
    *) commit_type="feat" ;;
  esac

  echo ""
  read -rp "$(echo -e "${YELLOW}?  Short description (e.g. 'add trade form validation'): ${NC}")" short_msg
  if [[ -z "$short_msg" ]]; then
    error "Commit message cannot be empty."
  fi

  read -rp "$(echo -e "${YELLOW}?  Longer explanation? (Enter to skip): ${NC}")" long_msg

  # Build the full message
  COMMIT_MSG="${commit_type}: ${short_msg}"
  if [[ -n "$long_msg" ]]; then
    COMMIT_MSG="${COMMIT_MSG}

${long_msg}"
  fi

  echo ""
  info "Commit message preview:"
  echo -e "${DIM}${COMMIT_MSG}${NC}"
}

# ── Save current work (add + commit) ─────────────────────────
save_work() {
  header "💾 Save Current Work"

  # First commit — guided flow
  if ! has_commits; then
    warn "No commits yet — this will be your FIRST commit."
    echo ""
    echo -e "  ${BOLD}What happens:${NC}"
    echo "  1. All files are staged and committed to main"
    echo "  2. If a remote is set, both branches are pushed"
    echo ""
    confirm "Proceed with first commit?" || { warn "Cancelled."; return; }

    ensure_gitignore

    git add .

    # Prompt for first commit message — don't hardcode it
    echo ""
    read -rp "$(echo -e "${YELLOW}?  First commit description: ${NC}")" first_msg
    first_msg="${first_msg:-initial commit}"
    git commit -m "feat: ${first_msg}"

    # Push if remote exists
    if git remote get-url origin &>/dev/null; then
      git push -u origin main 2>/dev/null || true
      success "First commit pushed to GitHub."
    else
      success "First commit made. Connect GitHub via option 9 to push."
    fi
    return
  fi

  # Show current changes
  echo -e "${BOLD}Changed files:${NC}"
  git status --short
  echo ""

  if [[ -z "$(git status --porcelain)" ]]; then
    warn "No changes to save. Working tree is clean."
    return
  fi

  # Choose what to stage
  echo -e "${BOLD}What to include?${NC}"
  echo "  1) Everything (git add .)"
  echo "  2) Specific files (you type them)"
  echo "  3) Interactive — choose hunks line by line (git add -p)"
  read -rp "$(echo -e "${YELLOW}?  Choice [1]: ${NC}")" stage_choice

  case ${stage_choice:-1} in
    1) git add . ;;
    2)
      read -rp "$(echo -e "${YELLOW}?  Files (space-separated): ${NC}")" files
      # CONCEPT: $files without quotes allows word splitting (intentional here)
      git add $files
      ;;
    3)
      # CONCEPT: git add -p — interactive staging
      # Shows each changed "hunk" (block of changes) and asks y/n
      # Lets you commit only part of a file's changes
      git add -p
      ;;
    *) git add . ;;
  esac

  # Build commit message
  build_commit_message

  confirm "Commit with this message?" || {
    # Unstage everything if they cancel
    git reset HEAD . 2>/dev/null || true
    warn "Cancelled. Changes unstaged."
    return
  }

  git commit -m "$COMMIT_MSG"
  success "Committed: ${COMMIT_MSG%%$'\n'*}"
  # %% removes everything after the first newline — shows just the first line
}

# =============================================================
#  SECTION 3 — UNDO OPERATIONS
# CONCEPT: Git history is a chain of commits. "Undo" means
# moving backward in that chain — but HOW you move matters.
# soft  → move HEAD back, keep files staged
# mixed → move HEAD back, unstage files, keep file changes
# hard  → move HEAD back, discard all file changes (DESTRUCTIVE)
# =============================================================
undo_operations() {
  header "↩  Undo Operations"

  echo -e "${BOLD}What do you want to undo?${NC}"
  echo ""
  echo -e "  ${BOLD}Last commit (not pushed):${NC}"
  echo "  1) Undo commit — keep changes staged (--soft)"
  echo "     Use when: wrong commit message, want to re-commit differently"
  echo ""
  echo "  2) Undo commit — unstage changes, keep files (--mixed)"
  echo "     Use when: committed too much, want to re-select what to commit"
  echo ""
  echo "  3) Undo commit — discard all changes (--hard) ⚠ DESTRUCTIVE"
  echo "     Use when: the whole commit was a mistake, don't need the code"
  echo ""
  echo -e "  ${BOLD}Amend (fix without undoing):${NC}"
  echo "  4) Amend last commit message"
  echo "     Use when: typo in the commit message"
  echo ""
  echo "  5) Add forgotten files to last commit"
  echo "     Use when: forgot to git add a file before committing"
  echo ""
  echo -e "  ${BOLD}Pushed commits (safe undo):${NC}"
  echo "  6) Revert last commit (creates a new undo commit)"
  echo "     Use when: commit is already pushed — safe for shared repos"
  echo ""
  echo -e "  ${BOLD}File-level undo:${NC}"
  echo "  7) Discard changes to a specific file"
  echo "  8) Unstage a specific file (keep changes)"
  echo "  9) Restore a deleted file"
  echo ""
  echo "  0) Back to main menu"
  echo ""
  read -rp "$(echo -e "${YELLOW}?  Choice: ${NC}")" uchoice

  case $uchoice in

    # ── Soft reset ───────────────────────────────────────────
    1)
      if ! has_commits; then warn "No commits to undo."; return; fi
      warn "This will undo your last commit but keep changes staged."
      confirm "Proceed?" || return
      git reset --soft HEAD~1
      success "Last commit undone. Changes are still staged — ready to recommit."
      ;;

    # ── Mixed reset (default) ────────────────────────────────
    2)
      if ! has_commits; then warn "No commits to undo."; return; fi
      warn "This will undo your last commit and unstage the changes."
      warn "Your file changes are preserved."
      confirm "Proceed?" || return
      git reset --mixed HEAD~1
      success "Last commit undone. Files changed but not staged."
      ;;

    # ── Hard reset ───────────────────────────────────────────
    3)
      if ! has_commits; then warn "No commits to undo."; return; fi
      echo ""
      warn "⚠  DESTRUCTIVE: This will permanently delete all changes"
      warn "   from your last commit. This CANNOT be undone."
      echo ""
      confirm "I understand this is permanent. Proceed?" || { warn "Cancelled."; return; }
      git reset --hard HEAD~1
      success "Last commit and all its changes permanently removed."
      ;;

    # ── Amend commit message ─────────────────────────────────
    4)
      if ! has_commits; then warn "No commits to amend."; return; fi
      # CONCEPT: git commit --amend
      # Replaces the last commit with a new one.
      # The commit hash changes — do NOT amend pushed commits.
      warn "Do NOT amend commits that have already been pushed."
      echo ""
      # Show current message
      info "Current message: $(git log -1 --format='%s')"
      echo ""
      read -rp "$(echo -e "${YELLOW}?  New commit message: ${NC}")" new_msg
      if [[ -z "$new_msg" ]]; then
        warn "Message cannot be empty. Cancelled."
        return
      fi
      git commit --amend -m "$new_msg"
      success "Commit message updated: $new_msg"
      ;;

    # ── Add forgotten files to last commit ───────────────────
    5)
      if ! has_commits; then warn "No commits to amend."; return; fi
      warn "Do NOT amend commits that have already been pushed."
      echo ""
      echo -e "${BOLD}Unstaged/untracked files:${NC}"
      git status --short
      echo ""
      read -rp "$(echo -e "${YELLOW}?  Files to add (space-separated, or . for all): ${NC}")" extra_files
      if [[ -z "$extra_files" ]]; then
        warn "No files specified. Cancelled."
        return
      fi
      git add $extra_files
      # --no-edit keeps the existing commit message unchanged
      git commit --amend --no-edit
      success "Files added to last commit."
      ;;

    # ── Safe revert (for pushed commits) ─────────────────────
    6)
      if ! has_commits; then warn "No commits to revert."; return; fi
      echo ""
      info "Last commit: $(git log -1 --format='%h %s')"
      echo ""
      warn "This creates a NEW commit that reverses the last one."
      warn "Safe for pushed code — does not rewrite history."
      confirm "Create revert commit?" || return
      # --no-edit skips the editor for the revert commit message
      git revert HEAD --no-edit
      success "Revert commit created. Push it to update GitHub."
      ;;

    # ── Discard changes to a specific file ───────────────────
    7)
      echo -e "${BOLD}Changed files:${NC}"
      git status --short
      echo ""
      read -rp "$(echo -e "${YELLOW}?  File to discard changes for: ${NC}")" target_file
      if [[ -z "$target_file" ]]; then warn "No file specified."; return; fi
      warn "This permanently discards changes to: $target_file"
      confirm "Proceed?" || return
      # CONCEPT: git restore restores a file to its last committed state
      git restore "$target_file"
      success "Changes to $target_file discarded."
      ;;

    # ── Unstage a specific file ───────────────────────────────
    8)
      echo -e "${BOLD}Staged files:${NC}"
      git diff --staged --name-only
      echo ""
      read -rp "$(echo -e "${YELLOW}?  File to unstage: ${NC}")" target_file
      if [[ -z "$target_file" ]]; then warn "No file specified."; return; fi
      git restore --staged "$target_file"
      success "$target_file unstaged. Changes preserved in working directory."
      ;;

    # ── Restore a deleted file ────────────────────────────────
    9)
      read -rp "$(echo -e "${YELLOW}?  Path of deleted file to restore: ${NC}")" deleted_file
      if [[ -z "$deleted_file" ]]; then warn "No file specified."; return; fi
      git restore "$deleted_file" 2>/dev/null || {
        warn "Could not restore from HEAD. Trying last commit..."
        git checkout HEAD -- "$deleted_file"
      }
      success "Restored: $deleted_file"
      ;;

    0) return ;;
    *) warn "Invalid choice." ;;
  esac
}

# =============================================================
#  SECTION 4 — STASH MANAGEMENT
#  CONCEPT: git stash
#  Stash is a temporary holding area for unfinished work.
#  Use it when you need to switch context quickly without committing.
#  Think of it as a clipboard for your working directory.
#
#  Common scenario:
#    You are mid-way through a feature. An urgent bug comes in.
#    You stash your work, fix the bug, then restore (pop) your work.
# =============================================================
stash_operations() {
  header "📦 Stash Management"

  echo -e "${BOLD}Stash options:${NC}"
  echo "  1) Save current changes to stash"
  echo "  2) List all stashed items"
  echo "  3) Restore latest stash (pop)"
  echo "  4) Restore a specific stash"
  echo "  5) Delete a specific stash"
  echo "  6) Delete ALL stashes ⚠"
  echo "  0) Back"
  echo ""
  read -rp "$(echo -e "${YELLOW}?  Choice: ${NC}")" schoice

  case $schoice in
    1)
      read -rp "$(echo -e "${YELLOW}?  Label for this stash (e.g. 'half-done trade form'): ${NC}")" slabel
      slabel="${slabel:-work in progress}"
      git stash push -m "$slabel"
      success "Stashed: $slabel"
      info "Your working directory is now clean."
      info "To restore: choose option 3 or 4 from this menu."
      ;;

    2)
      echo ""
      echo -e "${BOLD}All stashed items:${NC}"
      # CONCEPT: git stash list shows stash@{0} (newest) to stash@{N} (oldest)
      git stash list 2>/dev/null || echo "  No stashes saved."
      ;;

    3)
      echo -e "${BOLD}Current stashes:${NC}"
      git stash list 2>/dev/null || { warn "No stashes to restore."; return; }
      echo ""
      warn "This restores AND removes the latest stash (stash@{0})."
      confirm "Restore latest stash?" || return
      git stash pop
      success "Latest stash restored."
      ;;

    4)
      echo -e "${BOLD}Available stashes:${NC}"
      git stash list 2>/dev/null || { warn "No stashes."; return; }
      echo ""
      read -rp "$(echo -e "${YELLOW}?  Stash number to restore (e.g. 0 for stash@{0}): ${NC}")" snum
      # apply restores without removing from the stash list (safer than pop)
      git stash apply "stash@{${snum}}"
      success "stash@{${snum}} restored. It is still in the stash list."
      info "Delete it with option 5 when you no longer need it."
      ;;

    5)
      echo -e "${BOLD}Available stashes:${NC}"
      git stash list 2>/dev/null || { warn "No stashes."; return; }
      echo ""
      read -rp "$(echo -e "${YELLOW}?  Stash number to delete (e.g. 0 for stash@{0}): ${NC}")" snum
      confirm "Delete stash@{${snum}}? This cannot be undone." || return
      git stash drop "stash@{${snum}}"
      success "stash@{${snum}} deleted."
      ;;

    6)
      warn "This permanently deletes ALL stashed items."
      confirm "Delete all stashes?" || return
      git stash clear
      success "All stashes deleted."
      ;;

    0) return ;;
    *) warn "Invalid choice." ;;
  esac
}

# =============================================================
#  SECTION 5 — PUSH AND PULL
# =============================================================

push_changes() {
  header "🚀 Push to GitHub"
  branch=$(current_branch)
  info "Pushing branch: ${branch}"

  if ! has_commits; then
    warn "No commits to push. Save work first (option 2)."
    return
  fi

  # Set upstream if not set
  if ! git rev-parse --abbrev-ref "@{upstream}" &>/dev/null; then
    warn "No upstream set. Setting to origin/${branch}."
    git push --set-upstream origin "$branch"
  else
    git push origin "$branch"
  fi

  success "Pushed to origin/${branch}"
  echo ""
  info "GitHub: $(git remote get-url origin 2>/dev/null | sed 's/\.git$//')/tree/${branch}"
}

pull_latest() {
  header "⬇  Pull Latest from GitHub"
  branch=$(current_branch)
  info "Pulling origin/${branch}..."

  # CONCEPT: git pull = git fetch + git merge
  # fetch: downloads changes from remote
  # merge: integrates them into your current branch
  # If you have local commits not on remote, this may create a merge commit.
  # Use --rebase to keep a linear history (advanced — learn this later).
  git pull origin "$branch"
  success "Up to date with origin/${branch}"
}

# =============================================================
#  SECTION 6 — BRANCH OPERATIONS
# =============================================================

new_feature() {
  header "🌿 New Feature Branch"

  echo -e "${BOLD}Branch type:${NC}"
  echo "  1) feature    — new functionality"
  echo "  2) fix        — bug fix"
  echo "  3) refactor   — code cleanup"
  echo "  4) experiment — trying something out"
  read -rp "$(echo -e "${YELLOW}?  Type [1]: ${NC}")" btype

  case ${btype:-1} in
    1) prefix="feature" ;;
    2) prefix="fix" ;;
    3) prefix="refactor" ;;
    4) prefix="experiment" ;;
    *) prefix="feature" ;;
  esac

  read -rp "$(echo -e "${YELLOW}?  Branch name (e.g. trade-form): ${NC}")" fname
  if [[ -z "$fname" ]]; then error "Branch name cannot be empty."; fi

  # Sanitise: lowercase, spaces to hyphens
  fname=$(echo "$fname" | tr '[:upper:]' '[:lower:]' | tr ' ' '-')
  branch_name="${prefix}/${fname}"

  if ! has_commits; then
    warn "Need at least one commit before branching. Save work first."
    return
  fi

  # Stash uncommitted work automatically
  if [[ -n "$(git status --porcelain)" ]]; then
    warn "Uncommitted changes detected. Stashing them..."
    git stash push -m "auto-stash before ${branch_name}"
    info "Run 'Restore latest stash' from the Stash menu after switching."
  fi

  info "Creating: ${branch_name} from $(current_branch)"
  confirm "Proceed?" || return

  git checkout -b "$branch_name"
  success "Now on: ${branch_name}"
  info "When done, use 'Merge feature into main/dev' from the menu."
}

merge_to_dev() {
  header "🔀 Merge Feature into Dev"

  current=$(current_branch)
  if [[ "$current" == "main" || "$current" == "dev" ]]; then
    warn "Switch to your feature branch first."
    return
  fi

  if [[ -n "$(git status --porcelain)" ]]; then
    warn "Uncommitted changes. Save them first."
    return
  fi

  info "Merging: ${current} → dev"
  confirm "Proceed?" || return

  git checkout dev
  git pull origin dev 2>/dev/null || true

  # CONCEPT: --no-ff (no fast forward)
  # Without --no-ff: if dev hasn't changed, Git just moves the pointer.
  # With --no-ff:    always creates a merge commit, preserving branch history.
  # For portfolio code, --no-ff makes the branch structure visible on GitHub.
  git merge "$current" --no-ff -m "merge: ${current} into dev"
  git push origin dev

  success "Merged ${current} into dev and pushed."

  if confirm "Delete feature branch ${current}?"; then
    git branch -d "$current"
    git push origin --delete "$current" 2>/dev/null || true
    success "Branch ${current} deleted."
  fi
}

delete_branches() {
  header "🗑  Delete Merged Branches"

  if ! has_commits; then warn "No commits yet."; return; fi

  current=$(current_branch)
  mapfile -t branches < <(
    git branch --format='%(refname:short)' \
    | grep -vE '^(main|dev)$' \
    | grep -v "^${current}$"
  )

  if [[ ${#branches[@]} -eq 0 ]]; then
    warn "No branches to delete (only main/dev and current exist)."
    return
  fi

  echo -e "${BOLD}Branches (main and dev protected):${NC}"
  echo ""
  for i in "${!branches[@]}"; do
    local b="${branches[$i]}"
    if git branch --merged dev 2>/dev/null | grep -q "^\s*${b}$"; then
      echo -e "  $((i+1))) ${b} ${GREEN}[merged ✓]${NC}"
    else
      echo -e "  $((i+1))) ${b} ${YELLOW}[NOT merged — deleting loses work]${NC}"
    fi
  done
  echo ""
  echo "  a) Delete all merged branches"
  echo "  0) Cancel"
  echo ""
  read -rp "$(echo -e "${YELLOW}?  Choice (number, 'a', or 0): ${NC}")" choice

  case "$choice" in
    0) warn "Cancelled."; return ;;
    a)
      local merged=()
      for b in "${branches[@]}"; do
        git branch --merged dev 2>/dev/null | grep -q "^\s*${b}$" && merged+=("$b")
      done
      if [[ ${#merged[@]} -eq 0 ]]; then warn "No merged branches."; return; fi
      echo ""
      for b in "${merged[@]}"; do echo "  • $b"; done
      echo ""
      confirm "Delete all of the above?" || return
      for b in "${merged[@]}"; do
        git branch -d "$b" 2>/dev/null || git branch -D "$b"
        git push origin --delete "$b" 2>/dev/null || true
        success "Deleted: $b"
      done
      ;;
    *)
      IFS=', ' read -ra selections <<< "$choice"
      for sel in "${selections[@]}"; do
        if ! [[ "$sel" =~ ^[0-9]+$ ]] || \
           [[ "$sel" -lt 1 ]] || [[ "$sel" -gt ${#branches[@]} ]]; then
          warn "Invalid: $sel — skipping"; continue
        fi
        local b="${branches[$((sel-1))]}"
        if ! git branch --merged dev 2>/dev/null | grep -q "^\s*${b}$"; then
          warn "${b} is NOT merged. Deleting loses its commits."
          confirm "Delete anyway?" || { warn "Skipped: $b"; continue; }
        fi
        git branch -D "$b"
        git push origin --delete "$b" 2>/dev/null \
          && success "Deleted: $b (local + remote)" \
          || success "Deleted: $b (local only)"
      done
      ;;
  esac

  echo ""
  info "Remaining branches:"
  git branch -a
}

# =============================================================
#  SECTION 7 — RELEASE
# =============================================================

release() {
  header "🏷  Release — Tag and Promote to Main"

  current=$(current_branch)
  if [[ "$current" != "dev" && "$current" != "main" ]]; then
    warn "Switch to 'dev' or 'main' before releasing."
    return
  fi

  last_tag=$(git describe --tags --abbrev=0 2>/dev/null || echo "v0.0.0")
  info "Last release: ${last_tag}"

  echo ""
  echo -e "${BOLD}Version bump:${NC}"
  echo "  1) patch  — bug fixes only      (${last_tag} → bump patch)"
  echo "  2) minor  — new features        (${last_tag} → bump minor)"
  echo "  3) major  — breaking changes    (${last_tag} → bump major)"
  read -rp "$(echo -e "${YELLOW}?  Type [1]: ${NC}")" bump

  IFS='.' read -r maj min pat <<< "${last_tag#v}"
  case ${bump:-1} in
    1) pat=$((pat + 1)) ;;
    2) min=$((min + 1)); pat=0 ;;
    3) maj=$((maj + 1)); min=0; pat=0 ;;
  esac
  new_tag="v${maj}.${min}.${pat}"

  read -rp "$(echo -e "${YELLOW}?  Release notes (what is in this version?): ${NC}")" notes
  if [[ -z "$notes" ]]; then error "Release notes cannot be empty."; fi

  info "Releasing ${new_tag}: ${notes}"
  confirm "Merge dev → main and tag ${new_tag}?" || { warn "Cancelled."; return; }

  git checkout main
  git pull origin main 2>/dev/null || true
  git merge dev --no-ff -m "release: ${new_tag} — ${notes}"

  # CONCEPT: git tag -a creates an annotated tag
  # Annotated tags store: tagger, date, message — shown on GitHub releases
  # Lightweight tags (git tag v1.0) are just a pointer — no metadata
  git tag -a "$new_tag" -m "$notes"
  git push origin main
  git push origin --tags   # tags are not pushed by default — must be explicit

  git checkout dev
  success "Released ${new_tag} to main."
  info "Releases: $(git remote get-url origin 2>/dev/null | sed 's/\.git$//')/releases"
}

# =============================================================
#  SECTION 8 — HISTORY
# =============================================================

view_log() {
  header "📜 Commit History"

  if ! has_commits; then
    warn "No commits yet."
    return
  fi

  echo -e "${BOLD}View mode:${NC}"
  echo "  1) Last 20 commits (compact)"
  echo "  2) Full log with dates and authors"
  echo "  3) Log for a specific file"
  echo "  4) Log for a specific branch"
  echo "  5) Search commits by keyword"
  read -rp "$(echo -e "${YELLOW}?  Choice [1]: ${NC}")" lchoice

  case ${lchoice:-1} in
    1) git log --oneline --graph --decorate --all -20 ;;
    2) git log --pretty=format:"%C(yellow)%h%Creset %C(cyan)%ad%Creset %s %C(green)[%an]%Creset" \
              --date=short -20 ;;
    3)
      read -rp "$(echo -e "${YELLOW}?  File path: ${NC}")" fpath
      git log --oneline --follow "$fpath"
      ;;
    4)
      read -rp "$(echo -e "${YELLOW}?  Branch name: ${NC}")" bname
      git log --oneline --graph "$bname" -15
      ;;
    5)
      read -rp "$(echo -e "${YELLOW}?  Search keyword: ${NC}")" keyword
      # CONCEPT: git log --grep searches commit messages
      git log --oneline --grep="$keyword" -20
      ;;
    *) git log --oneline --graph --decorate --all -20 ;;
  esac
}

# =============================================================
#  SECTION 9 — SETUP
# =============================================================

ensure_gitignore() {
  local gitignore
  gitignore="$(git rev-parse --show-toplevel)/.gitignore"

  if [[ -f "$gitignore" ]]; then return; fi

  info "Creating .gitignore for Electron/Node.js project..."
  cat > "$gitignore" << 'EOF'
# ── Dependencies ─────────────────────────────────────────────
# Reinstalled with npm install — never commit these
node_modules/

# ── Build output ──────────────────────────────────────────────
# Generated by npm run build — not source code
dist/
dist-electron/
.vite/

# ── Native module builds ──────────────────────────────────────
# Compiled by electron-rebuild — machine-specific
build/Release/
*.node

# ── Database ──────────────────────────────────────────────────
# Contains personal user data — NEVER commit
*.db
*.db-shm
*.db-wal

# ── Electron build artifacts ──────────────────────────────────
*.AppImage
*.deb
*.rpm
*.snap
release/
.electron-builder-cache/

# ── Environment and secrets ───────────────────────────────────
# If you ever add API keys — never commit these
.env
.env.local
.env.production
*.pem
*.key

# ── Logs ──────────────────────────────────────────────────────
*.log
logs/
npm-debug.log*

# ── OS files ──────────────────────────────────────────────────
.DS_Store
Thumbs.db
desktop.ini

# ── IDE ───────────────────────────────────────────────────────
.vscode/settings.json
.idea/
*.swp
*.swo

# ── Test coverage ─────────────────────────────────────────────
coverage/
.nyc_output/
EOF

  git add .gitignore
  success ".gitignore created for Electron/Node.js project."
}

setup_github() {
  header "⚙  Setup GitHub Connection"

  if git remote get-url origin &>/dev/null; then
    info "Remote already set: $(git remote get-url origin)"
    confirm "Replace it?" || return
    git remote remove origin
  fi

  echo ""
  echo "Steps to get your GitHub URL:"
  echo "  1. github.com → New repository"
  echo "  2. Name: KARIS → Create (no README/gitignore — we have ours)"
  echo "  3. Copy the HTTPS URL shown"
  echo ""
  read -rp "$(echo -e "${YELLOW}?  Paste your GitHub repo URL: ${NC}")" repo_url

  if [[ -z "$repo_url" ]]; then error "URL cannot be empty."; fi

  git remote add origin "$repo_url"
  success "Remote set: ${repo_url}"

  if ! has_commits; then
    echo ""
    info "No commits yet. Use option 2 (Save Work) to make your first commit."
    info "It will push to GitHub automatically."
    return
  fi

  info "Pushing to GitHub..."
  git push -u origin main 2>/dev/null || git push -u origin "$(current_branch)"
  success "Connected and pushed."
}

# =============================================================
#  MAIN MENU
# =============================================================

main_menu() {
  while true; do
    echo ""
    echo -e "${BOLD}${BLUE}╔══════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${BLUE}║         KARIS Git Manager            ║${NC}"
    echo -e "${BOLD}${BLUE}╚══════════════════════════════════════╝${NC}"
    echo -e "  Branch: ${GREEN}$(current_branch)${NC}  |  $(git log -1 --format='%s' 2>/dev/null | cut -c1-40 || echo 'no commits')"
    echo ""
    echo -e "  ${BOLD}Daily workflow${NC}"
    echo "  1)  Status — see what changed"
    echo "  2)  Diff — see line-by-line changes"
    echo "  3)  Save work (add + commit)"
    echo "  4)  Push to GitHub"
    echo "  5)  Pull from GitHub"
    echo ""
    echo -e "  ${BOLD}Undo${NC}"
    echo "  6)  Undo / fix / revert operations"
    echo "  7)  Stash — save and restore unfinished work"
    echo ""
    echo -e "  ${BOLD}Branches${NC}"
    echo "  8)  Start new feature branch"
    echo "  9)  Merge feature into dev"
    echo "  10) Release dev → main (version tag)"
    echo "  11) Delete merged branches"
    echo ""
    echo -e "  ${BOLD}Info & Setup${NC}"
    echo "  12) View commit history"
    echo "  13) Setup GitHub connection"
    echo ""
    echo "  0)  Exit"
    echo ""
    read -rp "$(echo -e "${YELLOW}?  Choose [0-13]: ${NC}")" choice

    case $choice in
      1)  show_status ;;
      2)  view_diff ;;
      3)  save_work ;;
      4)  push_changes ;;
      5)  pull_latest ;;
      6)  undo_operations ;;
      7)  stash_operations ;;
      8)  new_feature ;;
      9)  merge_to_dev ;;
      10) release ;;
      11) delete_branches ;;
      12) view_log ;;
      13) setup_github ;;
      0)  echo -e "${GREEN}Goodbye.${NC}"; exit 0 ;;
      *)  warn "Invalid choice. Enter 0-13." ;;
    esac
  done
}

# =============================================================
#  ENTRY POINT
# =============================================================
# Must be run from inside a git repository
if ! git rev-parse --git-dir &>/dev/null; then
  error "Not a git repository. Run from inside your KARIS project folder."
fi

ensure_gitignore
main_menu
