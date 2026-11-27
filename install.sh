#!/bin/bash
# install.sh - Installation script for stopwords.bash
set -euo pipefail
shopt -s inherit_errexit shift_verbose extglob nullglob
# The caller's PATH is kept only to report where they will find the installed
# script; every command here runs under the system PATH (this script may sudo)
declare -r USER_PATH=${PATH:-}
declare -rx PATH=/usr/local/bin:/usr/bin:/bin

# Script metadata
readonly VERSION='1.0.1'
readonly SCRIPT_NAME='install.sh'
readonly PROJECT_NAME='stopwords'

# Get script directory (error() is not defined yet, so the failure message is inline)
declare -- SCRIPT_DIR
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) \
  || { >&2 echo "$SCRIPT_NAME: cannot resolve script directory"; exit 1; }
readonly SCRIPT_DIR

# Installation configuration
declare -- PREFIX="${PREFIX:-/usr/local}"
declare -- BIN_DIR="$PREFIX/bin"
declare -- DOC_DIR="$PREFIX/share/doc/$PROJECT_NAME"
declare -- DATA_DIR="$PREFIX/share/$PROJECT_NAME"
readonly PREFIX BIN_DIR DOC_DIR DATA_DIR
# Where earlier versions put the bundled data, whatever PREFIX was
readonly LEGACY_DATA_DIR=/usr/share/stopwords

# Where the installed stopwords script looks for its data, in its own search
# order (_stopwords_find_data in stopwords; keep the two in step): the first
# directory that exists wins. The NLTK locations come first, then DATA_DIR,
# which the installed script finds beside itself, then the system locations.
# A relative NLTK_DATA gets ./ so find cannot read it as an option
declare -a NLTK_SEARCH_PATHS=()
if [[ -n ${NLTK_DATA:-} ]]; then
  if [[ $NLTK_DATA == /* ]]; then
    NLTK_SEARCH_PATHS+=("$NLTK_DATA/corpora/stopwords")
  else
    NLTK_SEARCH_PATHS+=("./$NLTK_DATA/corpora/stopwords")
  fi
fi
NLTK_SEARCH_PATHS+=(/usr/share/nltk_data/corpora/stopwords)
readonly -a NLTK_SEARCH_PATHS
readonly -a DATA_SEARCH_PATHS=("${NLTK_SEARCH_PATHS[@]}" "$DATA_DIR" \
  /usr/local/share/stopwords "$LEGACY_DATA_DIR")

# Fewest language files (README excluded) that count as a usable data set
declare -ri MIN_DATA_FILES=30

# Source files
readonly SOURCE_SCRIPT="$SCRIPT_DIR/stopwords"
readonly SOURCE_DATA="$SCRIPT_DIR/stopwords_data"
readonly SOURCE_README="$SCRIPT_DIR/README.md"
readonly SOURCE_LICENSE="$SCRIPT_DIR/LICENSE"

# Color output (if terminal supports it); all messages go to stderr
declare -i USE_COLOR=0
if [[ -t 2 ]]; then
  USE_COLOR=1
fi

# Output functions: status text goes to stderr, keeping stdout for data
msg() {
  >&2 printf '%s\n' "$*"
}

info() {
  if ((USE_COLOR)); then
    >&2 printf '\033[1;34m◉\033[0m %s\n' "$*"
  else
    >&2 printf '◉ %s\n' "$*"
  fi
}

success() {
  if ((USE_COLOR)); then
    >&2 printf '\033[1;32m✓\033[0m %s\n' "$*"
  else
    >&2 printf '✓ %s\n' "$*"
  fi
}

warning() {
  if ((USE_COLOR)); then
    >&2 printf '\033[1;33m▲\033[0m %s\n' "$*"
  else
    >&2 printf '▲ %s\n' "$*"
  fi
}

error() {
  if ((USE_COLOR)); then
    >&2 printf '\033[1;31m✗\033[0m %s\n' "$*"
  else
    >&2 printf '✗ %s\n' "$*"
  fi
}

# Execute command with sudo if target_dir is not writable; report a failure
# with the command line
run_install() {
  local -- target_dir=$1
  shift
  local -i rc=0

  # A directory not yet created is writable when its nearest existing
  # ancestor is, so a user-local PREFIX needs no sudo for new directories
  while [[ ! -e $target_dir ]]; do
    target_dir=${target_dir%/*}
    target_dir=${target_dir:-/}
  done

  if [[ ! -w $target_dir ]]; then
    if ((EUID)); then
      info "Requesting sudo privileges for installation to $target_dir"
      sudo -- "$@" || rc=$?
    else
      "$@" || rc=$?
    fi
  else
    "$@" || rc=$?
  fi

  ((rc == 0)) || error "Failed (exit $rc): ${*@Q}"
  return "$rc"
}

# Print the first executable NAME on the caller's PATH, as `command -v` would
find_in_user_path() {
  local -- name=$1 dir
  local -a dirs
  IFS=: read -ra dirs <<< "$USER_PATH"
  for dir in "${dirs[@]}"; do
    # An empty element means the current directory; never report that
    [[ -n $dir ]] || continue
    if [[ -f $dir/$name && -x $dir/$name ]]; then
      echo "$dir/$name"
      return 0
    fi
  done
  return 1
}

# Count the language files in a stopwords data directory (README excluded).
# Every caller passes a DATA_SEARCH_PATHS entry, which cannot begin with '-'
count_data_files() {
  find "$1" -maxdepth 1 -type f ! -name README | wc -l
}

# Print the data directory the stopwords script will use: the first that exists
data_dir_in_use() {
  first_dir "${DATA_SEARCH_PATHS[@]}"
}

# Print the first of the given directories that exists
first_dir() {
  local -- dir
  for dir in "$@"; do
    if [[ -d $dir ]]; then
      echo "$dir"
      return 0
    fi
  done
  return 1
}

# Print the NLTK stopwords directory the script will use, if it is complete;
# only then can the bundled data be skipped
detect_nltk_stopwords() {
  local -- path
  local -i count
  path=$(first_dir "${NLTK_SEARCH_PATHS[@]}") || return 1
  count=$(count_data_files "$path" 2>/dev/null) || return 1
  ((count >= MIN_DATA_FILES)) || return 1
  echo "$path"
}

# Show usage
usage() {
  cat <<EOT
$SCRIPT_NAME $VERSION - Installation script for $PROJECT_NAME

Usage: $SCRIPT_NAME [COMMAND] [OPTIONS]

Commands:
  install     Install $PROJECT_NAME (default command)
  uninstall   Remove $PROJECT_NAME installation
  check       Verify installation status

Environment Variables:
  PREFIX      Installation prefix, an absolute path (default: /usr/local)
              For user install: PREFIX=\$HOME/.local
  NLTK_DATA   If set, the script will check this location first for stopwords

Examples:
  # System-wide installation (requires sudo)
  sudo ./install.sh install

  # User-local installation (no sudo needed)
  PREFIX=\$HOME/.local ./install.sh install

  # Check installation status
  ./install.sh check

  # Uninstall
  sudo ./install.sh uninstall

Note:
  - If Python NLTK with stopwords is installed, data installation will be skipped
  - The script automatically detects and uses existing NLTK installations

Current Configuration:
  PREFIX:     $PREFIX
  BIN_DIR:    $BIN_DIR
  DOC_DIR:    $DOC_DIR
  DATA_DIR:   $DATA_DIR
EOT
}

# Verify source files exist
verify_sources() {
  local -i missing=0

  if [[ ! -f "$SOURCE_SCRIPT" ]]; then
    error "Source script not found: $SOURCE_SCRIPT"
    ((missing+=1))
  fi

  if [[ ! -d "$SOURCE_DATA" ]]; then
    error "Source data directory not found: $SOURCE_DATA"
    ((missing+=1))
  fi

  if [[ ! -f "$SOURCE_README" ]]; then
    warning "README.md not found (optional)"
  fi

  if [[ ! -f "$SOURCE_LICENSE" ]]; then
    warning "LICENSE not found (optional)"
  fi

  if ((missing)); then
    error "Missing required source files. Cannot proceed with installation."
    return 1
  fi

  return 0
}

# Install command
cmd_install() {
  info "Installing $PROJECT_NAME $VERSION"
  info "Installation prefix: $PREFIX"
  info "Stopwords data directory: $DATA_DIR"
  msg ""

  # Verify sources
  verify_sources || return 1

  # Check for existing NLTK installation
  local -- existing_nltk
  if existing_nltk=$(detect_nltk_stopwords); then
    info "Found existing NLTK stopwords: $existing_nltk"
    success "Skipping data installation - will use existing NLTK data"
    msg ""

    # Install only script and docs, skip data
    info "Installing script only..."

    # Create bin directory if needed
    if [[ ! -d "$BIN_DIR" ]]; then
      run_install "${BIN_DIR%/*}" mkdir -p -- "$BIN_DIR" || return 1
    fi

    run_install "$BIN_DIR" install -m 755 -- "$SOURCE_SCRIPT" "$BIN_DIR/$PROJECT_NAME" || return 1
    success "Script installed to $BIN_DIR/$PROJECT_NAME"

    # Install documentation
    if [[ -f "$SOURCE_README" ]]; then
      if [[ ! -d "$DOC_DIR" ]]; then
        run_install "${DOC_DIR%/*}" mkdir -p -- "$DOC_DIR" || return 1
      fi
      run_install "$DOC_DIR" cp -- "$SOURCE_README" "$DOC_DIR/" || return 1
      if [[ -f "$SOURCE_LICENSE" ]]; then
        run_install "$DOC_DIR" cp -- "$SOURCE_LICENSE" "$DOC_DIR/" || return 1
      fi
      success "Documentation installed to $DOC_DIR"
    fi

    msg ""
    success "Installation complete (using existing NLTK data at $existing_nltk)"
    msg ""

    # Quick verification
    info "Verifying installation..."
    cmd_check
    return $?
  fi

  info "NLTK stopwords not found - installing bundled data"
  msg ""

  # Create directories
  info "Creating installation directories..."

  if [[ ! -d "$BIN_DIR" ]]; then
    run_install "${BIN_DIR%/*}" mkdir -p -- "$BIN_DIR" || return 1
  fi

  if [[ ! -d "$DOC_DIR" ]]; then
    run_install "${DOC_DIR%/*}" mkdir -p -- "$DOC_DIR" || return 1
  fi

  if [[ ! -d "$DATA_DIR" ]]; then
    run_install "${DATA_DIR%/*}" mkdir -p -- "$DATA_DIR" || return 1
  fi

  # Install script
  info "Installing script to $BIN_DIR/$PROJECT_NAME..."
  run_install "$BIN_DIR" install -m 755 -- "$SOURCE_SCRIPT" "$BIN_DIR/$PROJECT_NAME" || return 1
  success "Script installed"

  # Install data files
  info "Installing stopwords data (32 languages, ~170KB)..."
  local -- file
  local -i count=0
  for file in "$SOURCE_DATA"/*; do
    [[ -f "$file" ]] || continue
    run_install "$DATA_DIR" cp -- "$file" "$DATA_DIR/" || return 1
    ((count+=1))
  done
  success "Installed $count data files to $DATA_DIR"

  # Install documentation
  if [[ -f "$SOURCE_README" ]]; then
    info "Installing documentation..."
    run_install "$DOC_DIR" cp -- "$SOURCE_README" "$DOC_DIR/" || return 1
    if [[ -f "$SOURCE_LICENSE" ]]; then
      run_install "$DOC_DIR" cp -- "$SOURCE_LICENSE" "$DOC_DIR/" || return 1
    fi
    success "Documentation installed to $DOC_DIR"
  fi

  msg ""
  success "Installation complete!"
  msg ""

  # Check if installed location is in PATH
  if [[ ":$USER_PATH:" != *":$BIN_DIR:"* ]]; then
    warning "Note: $BIN_DIR is not in your PATH"
    msg "    Add this to your ~/.bashrc or ~/.profile:"
    msg "    export PATH=\"$BIN_DIR:\$PATH\""
    msg ""
  fi

  # Quick verification (it also reports which data directory is in use)
  info "Verifying installation..."
  if cmd_check; then
    success "All checks passed!"
  else
    warning "Some verification checks failed. Please review the output above."
  fi

  return 0
}

# Uninstall command
cmd_uninstall() {
  info "Uninstalling $PROJECT_NAME"
  msg ""

  local -i removed=0

  # Remove script
  if [[ -f "$BIN_DIR/$PROJECT_NAME" ]]; then
    info "Removing script from $BIN_DIR..."
    run_install "$BIN_DIR" rm -f -- "$BIN_DIR/$PROJECT_NAME" || return 1
    success "Script removed"
    ((removed+=1))
  else
    info "Script not found at $BIN_DIR/$PROJECT_NAME (already removed)"
  fi

  # Remove documentation
  if [[ -d "$DOC_DIR" ]]; then
    info "Removing documentation from $DOC_DIR..."
    run_install "${DOC_DIR%/*}" rm -rf -- "$DOC_DIR" || return 1
    success "Documentation removed"
    ((removed+=1))
  else
    info "Documentation not found (already removed)"
  fi

  # Ask about data removal
  if [[ -d "$DATA_DIR" ]]; then
    msg ""
    warning "Stopwords data found at: $DATA_DIR"
    msg "    Remove data directory? [y/N] "
    local -- response
    # No answer (EOF on stdin) means no, rather than aborting under set -e
    read -r response || response=''
    if [[ "$response" =~ ^[Yy] ]]; then
      info "Removing stopwords data..."
      run_install "${DATA_DIR%/*}" rm -rf -- "$DATA_DIR" || return 1
      success "Data removed"
      ((removed+=1))
    else
      info "Data directory preserved"
    fi
  else
    info "Data directory not found (already removed)"
  fi

  # Earlier versions installed the data here regardless of PREFIX; point it
  # out rather than delete a system directory this run did not create
  if [[ $LEGACY_DATA_DIR != "$DATA_DIR" && -d $LEGACY_DATA_DIR ]]; then
    info "Data from an earlier install remains at $LEGACY_DATA_DIR"
    msg "    Remove it with: sudo rm -rf -- $LEGACY_DATA_DIR"
  fi

  msg ""
  if ((removed)); then
    success "Uninstallation complete"
  else
    info "Nothing to uninstall (already clean)"
  fi

  return 0
}

# Check command
cmd_check() {
  local -i errors=0

  info "Checking $PROJECT_NAME installation..."
  msg ""

  # Check script installation
  if [[ -x "$BIN_DIR/$PROJECT_NAME" ]]; then
    success "Script found: $BIN_DIR/$PROJECT_NAME"
  else
    error "Script not found or not executable: $BIN_DIR/$PROJECT_NAME"
    ((errors+=1))
  fi

  # Check if in the caller's PATH
  local -- found_path=''
  if found_path=$(find_in_user_path "$PROJECT_NAME"); then
    success "Script in PATH: $found_path"
  else
    warning "Script not found in PATH"
    if [[ -x "$BIN_DIR/$PROJECT_NAME" ]]; then
      msg "    Script exists but $BIN_DIR not in PATH"
    fi
  fi

  # Check the data directory the stopwords script will actually use
  local -- data_dir
  local -i file_count=0
  if ! data_dir=$(data_dir_in_use); then
    error "Stopwords data not found; searched: ${DATA_SEARCH_PATHS[*]}"
    ((errors+=1))
  elif ! file_count=$(count_data_files "$data_dir"); then
    error "Cannot read data directory: $data_dir"
    ((errors+=1))
  elif ((file_count >= MIN_DATA_FILES)); then
    success "Stopwords data in use: $data_dir ($file_count files)"
  else
    error "Data directory incomplete: $data_dir (expected $MIN_DATA_FILES+ files, found $file_count)"
    ((errors+=1))
  fi

  # An NLTK_DATA that points nowhere is skipped by the script; say so
  if [[ -n ${NLTK_DATA:-} && ! -d ${NLTK_SEARCH_PATHS[0]} ]]; then
    warning "NLTK_DATA is set, but ${NLTK_SEARCH_PATHS[0]} does not exist (ignored)"
  fi

  # Test functionality of the copy the caller will run
  if [[ -n $found_path ]]; then
    info "Testing basic functionality..."
    if "$found_path" 'the quick brown fox' >/dev/null 2>&1; then
      success "Basic test passed"
    else
      error "Basic test failed"
      ((errors+=1))
    fi
  fi

  # Check documentation
  if [[ -d "$DOC_DIR" ]]; then
    success "Documentation found: $DOC_DIR"
  else
    info "Documentation not installed"
  fi

  msg ""
  if ((errors)); then
    error "Found $errors error(s)"
    return 1
  else
    success "All checks passed"
    return 0
  fi
}

# Main
main() {
  local -- command="${1:-install}"

  # PREFIX comes from the environment and ends up in mkdir/cp/rm operands
  [[ $PREFIX == /* ]] || { error "PREFIX must be an absolute path: ${PREFIX@Q}"; return 22; }

  case "$command" in
    install)
      cmd_install
      ;;
    uninstall|remove)
      cmd_uninstall
      ;;
    check|verify|test)
      cmd_check
      ;;
    -h|--help|help)
      usage
      return 0
      ;;
    -V|--version|version)
      echo "$SCRIPT_NAME $VERSION"
      return 0
      ;;
    *)
      error "Unknown command: $command"
      msg ""
      >&2 usage
      return 1
      ;;
  esac
}

main "$@"
#fin
