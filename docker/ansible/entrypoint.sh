#!/bin/bash
# entrypoint.sh - Secrets management with local dev fallback

# Exit on error, affects variables and unmasked errors.
set -euo pipefail

# ==============================================================================
# CONFIGURATION
# ==============================================================================

readonly INITIAL_SSH_PRIVATE_KEY_PATH="/root/.ssh/id_initial"
readonly ANSIBLE_SSH_PRIVATE_KEY_PATH="/root/.ssh/id_ansible"
readonly SSH_DIR="/root/.ssh"
readonly LOG_PREFIX="[ENTRYPOINT]"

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
# KNOWN HOSTS SETUP
# ==============================================================================

setup_known_hosts() {
    local known_hosts=""
    local source="unknown"
    
    # Priority 1: Environment Variable (CI/CD or Local Dev)
    if [ -n "${SSH_KNOWN_HOSTS:-}" ]; then
        known_hosts="${SSH_KNOWN_HOSTS}"
        source="Environment Variable"
    fi
    
    if [ -n "${known_hosts}" ]; then
        log_info "Installing known hosts from: ${source}"
        echo "${known_hosts}" > "${SSH_DIR}/known_hosts"
        chmod 600 "${SSH_DIR}/known_hosts"
        log_success "Known hosts installed successfully from: ${source}"
    else
        # Disable strict host key checking if no known_hosts provided
        log_warn "No known hosts provided - disabling strict host key checking"
        export ANSIBLE_HOST_KEY_CHECKING=False
    fi
}

# ==============================================================================
# SSH KEY SETUP
# ==============================================================================

setup_ssh_key() {
    local initial_ssh_private_key=""

    # Priority 1: Environment Variable (CI/CD or Local Dev)
    if [ -z "${initial_ssh_private_key}" ] && [ -n "${INITIAL_SSH_PRIVATE_KEY:-}" ]; then
        _setup_ssh_key_from_env_vars "${INITIAL_SSH_PRIVATE_KEY:-}" "${INITIAL_SSH_PRIVATE_KEY_PATH}"
        _setup_ssh_key_from_env_vars "${ANSIBLE_SSH_PRIVATE_KEY:-}" "${ANSIBLE_SSH_PRIVATE_KEY_PATH}"
    else
    # Temporary warning while there is only one source
        log_warn "No SSH key provided - SSH authentication will not be available"
        return 1
    fi

    # Priority 2: HashiCorp Vault - Coming soon...

}

_setup_ssh_key_from_env_vars() {
    local ssh_private_key="$1"
    local key_dst="$2"
    local source="Environment Variable"

    if [ -z "${ssh_private_key}" ]; then
        log_warn "No SSH key provided - SSH authentication will not be available"
        return 1
    fi

    log_info "Installing SSH key from: ${source}"
    
    # Create SSH directory with correct permissions
    mkdir -p "${SSH_DIR}"
    chmod 700 "${SSH_DIR}"
    
    # Write SSH key
    echo "${ssh_private_key}" > "${key_dst}"
    chmod 600 "${key_dst}"
    
    # Validate SSH key format
    if ! ssh-keygen -l -f "${key_dst}" >/dev/null 2>&1; then
        fatal_error "Invalid SSH key format from ${source}"
    fi
    
    log_success "SSH key ${key_dst} installed successfully from ${source}"
    return 0
    
}

# ==============================================================================
# HEALTHCHECK & VALIDATION
# ==============================================================================

validate_environment() {
    log_info "Validating environment..."
    
    # Check Ansible installation
    if ! command -v ansible-playbook >/dev/null 2>&1; then
        fatal_error "ansible-playbook not found in PATH"
    fi
    
    # Check working directory
    if [ ! -d "/hakam/ansible" ]; then
        log_warn "Working directory /hakam/ansible not found"
    fi
    
    log_success "Environment validation passed"
}

# ==============================================================================
# MAIN
# ==============================================================================

main() {
    log_info "Starting Ansible container entrypoint..."
    log_info "Environment: ${ENVIRONMENT:-dev}"
    
    # Validate environment
    validate_environment
    
    # Setup SSH authentication
    setup_ssh_key || true  # Don't fail if no SSH key (might not be needed)
    
    # Setup known hosts
    setup_known_hosts
    
    log_success "Initialization complete"
    log_info "Executing: $*"
    
    # Execute the command in argument
    exec "$@"
}

# ==============================================================================
# EXECUTE
# ==============================================================================

main "$@"