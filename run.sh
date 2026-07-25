#!/bin/bash
# run.sh - Local development helper

# Exit on error, affects variables and unmasked errors.
set -euo pipefail

# ==============================================================================
# CONFIGURATION
# ==============================================================================

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly ENV_FILE="${SCRIPT_DIR}/config/.env"
readonly LOG_PREFIX="[RUNNER]"

# ==============================================================================
# LOGGING
# ==============================================================================

log_info() {
    echo "${LOG_PREFIX} ℹ️  $*" >&2
}

log_success() {
    echo "${LOG_PREFIX} ✅ $*" >&2
}

log_warn() {
    echo "${LOG_PREFIX} ⚠️  $*" >&2
}

log_error() {
    echo "${LOG_PREFIX} ❌ $*" >&2
}

fatal_error() {
    log_error "$*"
    exit 1
}

# ==============================================================================
# LOAD SSH KEY FROM FILE
# ==============================================================================

load_ssh_key() {
    _load_key "${INITIAL_SSH_PRIVATE_KEY_PATH:-}" "INITIAL_SSH_PRIVATE_KEY"

    _load_key "${ANSIBLE_SSH_PRIVATE_KEY_PATH:-}" "ANSIBLE_SSH_PRIVATE_KEY"

    _load_key "${ANSIBLE_SSH_PUBLIC_KEY_PATH:-}" "ANSIBLE_SSH_PUBLIC_KEY"
    
    return 0
}

_load_key() {
    local ssh_key_path="$1"
    local env_var_key="$2"

    if [ -z "$ssh_key_path" ]; then
        log_warn "SSH key path not set in $ENV_FILE - SSH authentication will not be available"
        return 1
    fi
    
    # Expand tilde (~) to home directory
    local ssh_key_path_expanded="$(eval echo "$ssh_key_path")"
    
    if [ ! -f "$ssh_key_path_expanded" ]; then
        fatal_error "SSH key not found: $ssh_key_path_expanded"
    fi
    
    if [ ! -r "$ssh_key_path_expanded" ]; then
        fatal_error "SSH key not readable: $ssh_key_path_expanded"
    fi
    
    # Load the SSH key content into environment variable
    export $env_var_key="$(cat "$ssh_key_path_expanded")"
    log_info "SSH key loaded from: $ssh_key_path"
}

# ==============================================================================
# LOAD ENVIRONMENT FILES
# ==============================================================================

load_env_file() {
    local env_file="$1"
    
    if [ ! -f "$env_file" ]; then
        return 1
    fi
    
    # Export variables
    set -a
    source "$env_file"
    set +a
    
    return 0
}

# ==============================================================================
# MAIN
# ==============================================================================

main() {
    log_info "Ansible Docker - Local Development Environment"
    echo ""
    
    # Load configuration files
    if load_env_file "$ENV_FILE"; then
        log_info "Configuration loaded from: config/.env"
    else
        log_warn "Configuration file not found: config/.env"
    fi
    
    echo ""
    
    # Load SSH key if configured
    load_ssh_key || true  # Don't fail if SSH key is not needed
    
    echo ""
    log_info "Starting Docker Compose..."
    echo ""
    
    # Execute docker-compose with all arguments passed to this script
    docker-compose run --rm ansible "$@"
}

# ==============================================================================
# EXECUTE
# ==============================================================================

main "$@"