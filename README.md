# Hakam

Hakam is a homelab automation project. It install and configures a VPN, a NAS and a server to deploy application on a Debian based server. It uses Ansible running inside a Docker container. The goal is a reproducible, portable, and secure infrastructure managed entirely through code.



## Architecture


### Component interactions
---

```
run.sh
  │  Loads config/.env
  │  Loads SSH key → INITIAL_SSH_PRIVATE_KEY env var
  │
  └─► docker-compose run ansible <command>
        │
        └─► Dockerfile   
            │
            └─► entrypoint.sh (container startup)
                  │  Sets up SSH key from INITIAL_SSH_PRIVATE_KEY
                  │  Sets up known_hosts
                  │  Validates environment
                  │
                  └─► <command> example : ansible-playbook <args>
                        │  Reads ansible/ansible.cfg
                        │  Decrypts vault with /run/secrets/vault_password_*
                        │
                        └─► Target server (SSH)
```



## Quick start

Quick start permits to run the project in development mode.

### Prerequisites
---

- Docker (tested with version 26.1.1)
- A Debian-based target server with SSH access
- An SSH key pair for Ansible (e.g. `~/.ssh/id_rsa_ansible`)


### Configuration
---

**1. Clone the repository**

```sh
git clone <repository-url>
cd hakam
```

**2. Create your environment file**

```sh
cp config/.env.example config/.env
```

Edit `config/.env` and set your values (see [Hakam Configuration](#hakam-configuration)).

**TODO : add a point on vars configuration.**

**3. Create vault password files**

```sh
echo "your-dev-vault-password" > config/.vault_password.dev
echo "your-prod-vault-password" > config/.vault_password.prod
```

These files are listed in `.gitignore` and must never be committed.

**4. Build the Docker image**

```sh
docker-compose build
```

### Command reference
---

**Run a playbook**

```sh
./run.sh ansible-playbook ansible/playbooks/test-connection.yml
```

**Encrypt a vault file**

```sh
./run.sh ansible-vault encrypt ansible/inventories/dev/group_vars/all/vault.yml --encrypt-vault-id dev
```

**Decrypt a vault file**

```sh
./run.sh ansible-vault decrypt ansible/inventories/dev/group_vars/all/vault.yml
```

**Debug: open a shell inside the container**

```sh
./run.sh bash
```

**Debug: run a playbook with full verbosity**

```sh
./run.sh ansible-playbook ansible/playbooks/test-connection.yml -vvv
```

**Debug: dry-run a playbook (no changes applied)**

```sh
./run.sh ansible-playbook ansible/playbooks/test-connection.yml --check --diff
```



## Playbooks


### `test-connection.yml`

Verifies that Ansible can reach the target host. Runs a `ping` and retrieves the current date on the target. Useful to validate SSH connectivity, vault decryption, and inventory configuration before running anything else.

```sh
./run.sh ansible-playbook ansible/playbooks/test-connection.yml
```

---


### `00_bootstrap_init.yml`

Coming soon...

```sh
./run.sh ansible-playbook ansible/playbooks/00_bootstrap_init.yml
```



## Technical choices and configurations


### Ansible
---

Configuration management tools like Ansible fill a gap that neither Docker nor Terraform covers alone. Docker manages application packaging and runtime; Terraform provisions cloud infrastructure. Ansible sits in between: it configures the OS itself — users, SSH hardening, firewall rules, packages, services — on any server reachable via SSH, without requiring an agent.

Ansible was chosen specifically for its agentless architecture (SSH only), its human-readable YAML playbooks, and its large ecosystem of built-in modules. For a homelab managing a handful of Debian servers, it is the right level of complexity: powerful enough to enforce consistent state, simple enough to understand months later without re-reading documentation.

#### Configuration — `ansible/ansible.cfg`:

```ini
[defaults]
inventory = inventories/dev/hosts.yml
vault_identity_list = dev@/run/secrets/vault_password_dev,prod@/run/secrets/vault_password_prod
private_key_file=/root/.ssh/id_ansible
```

`inventory` declares the default inventory file to use.

`vault_identity_list` declares the mapping between vault IDs and their password files. Ansible reads the ID embedded in each encrypted file (`$ANSIBLE_VAULT;1.2;AES256;dev`) and automatically uses the matching password. No `--vault-id` flag is needed at runtime.

`private_key_file` declares the default ssh private key to use to connect to nodes.

#### Variables:

**`ansible/inventories/dev/group_vars/all/vars.yml`** and **`ansible/inventories/prod/group_vars/all/vars.yml`** — plain variable definitions referring in particular to vault variables:

```yaml
ansible_user: "{{ vault_ansible_user }}"
ansible_host: "{{ vault_ansible_host }}"
ansible_port: "{{ vault_ansible_port }}"

initial_user: "{{ vault_initial_user }}"
initial_port: "{{ vault_initial_port }}"
initial_ssh_private_key_file: "/root/.ssh/id_initial"
ssh_public_key: "{{ lookup('env', 'ANSIBLE_SSH_PUBLIC_KEY') }}"
```

**`ansible/inventories/dev/group_vars/all/vault.yml`** and **`ansible/inventories/prod/group_vars/all/vault.yml`** — encrypted with `ansible-vault`. Contains the actual values for `vault_ansible_user`, `vault_ansible_host`, `vault_ansible_port`, `vault_initial_user` and `vault_initial_port`.


### Docker
---

The Ansible control node runs inside a Docker container so that no Python, Ansible, or dependency installation is required on the developer's machine. The environment is identical regardless of the host OS (Linux or Windows), and the exact Ansible version is pinned in `docker-compose.yml`.

Docker Compose is used to declare the container configuration (volumes, secrets, environment variables) as code, rather than passing long `docker run` flags manually each time.

#### Dockerfile — `docker/ansible/Dockerfile`:

Builds from `python:3.13-slim`. Installs system dependencies (`openssh-client`, `git`, `rsync`) and Python packages (`ansible`, `ansible-lint`, `jinja2`, `netaddr`) at the pinned version passed via `ANSIBLE_VERSION` build arg.

#### `entrypoint.sh`:

Runs every time the container starts, before the actual command. Its responsibilities:
- Writes the SSH private key from the `INITIAL_SSH_PRIVATE_KEY` environment variable to `/root/.ssh/id_rsa` with correct permissions (`600`)
- Configures `known_hosts` from `SSH_KNOWN_HOSTS`, or disables strict host key checking if none is provided
- Validates that `ansible-playbook` is available in the container

This separation keeps the Dockerfile clean (build-time concerns) and makes runtime secrets injection explicit and auditable (entrypoint concerns).

#### Docker Compose secrets:

```yaml
secrets:
  vault_password_dev:
    file: ./config/.vault_password.dev
  vault_password_prod:
    file: ./config/.vault_password.prod
```

Docker mounts these files at `/run/secrets/` inside the container. This avoids passing vault passwords as environment variables, which would expose them in `docker inspect` output and process listings.


### Hakam Configuration
---

**`config/.env`** — loaded by `run.sh` before starting the container.

| Variable | Description | Default |
|---|---|---|
| `VERSION` | Docker image tag | `0.1.0` |
| `ANSIBLE_VERSION` | Ansible pip package version | `9.1.0` |
| `ENVIRONMENT` | Runtime environment label | `production` |
| `ANSIBLE_HOST_KEY_CHECKING` | Enable SSH host key verification | `False` |
| `INITIAL_SSH_PRIVATE_KEY_PATH` | Path to your local initial SSH private key file | `~/.ssh/id_rsa` |
| `ANSIBLE_SSH_PRIVATE_KEY_PATH` | Path to your local Ansible SSH private key file | `~/.ssh/id_ed25519_ansible` |
| `ANSIBLE_SSH_PUBLIC_KEY_PATH` | Path to your local Ansible SSH public key file | `~/.ssh/id_ed25519_ansible.pub` |


### Security
---

#### SSH key:

The private key is passed into the container through the `INITIAL_SSH_PRIVATE_KEY` environment variable, which is loaded from your local key file by `run.sh`. The key is never written to the Docker image.

#### Ansible Vault:

It encrypts secrets at rest. The convention used here is to prefix all vault variables with `vault_` and reference them from a plain `vars.yml`.

Vault password files (`config/.vault_password.*`) are never committed. They are listed in `.gitignore` and mounted into the container via Docker secrets.

#### Improvements:
- `ANSIBLE_HOST_KEY_CHECKING=False` is currently the default. In production, provide explicit `SSH_KNOWN_HOSTS` to re-enable host verification.
- Consider a secrets manager (Vault by HashiCorp, or similar) to replace file-based vault passwords mounted in Docker secrets in a multi-user setup.
- The SSH key is currently passed as an environment variable to make a pipeline integration easier. It exposed in `docker inspect` output and process listings.


### FAQ
---

#### How do I configure Hakam for production environment?
(Work in progress....)
- In `config/.env`, set `ENVIRONMENT=production` and your `INITIAL_SSH_PRIVATE_KEY_PATH`.
- In `ansible.cfg`, set `inventory=inventories/prod/hosts.yml`.
- Create `config/.vault_password.prod`, complete your vault files and encrypt them.

## Backlog

- Bootstrap playbook : create Ansible user, configures Debian server.
- Refactoring SSH keys providing.
- VPN setup playbook.
- NAS setup playbook.
- Homelab role.
- CI/CD pipeline integration.



</br>

---

</br>

**Version**: 0.2.0-SNAPSHOT</br>
**Format**: November 2025</br>
**Maintainer**: Louis-Marie M.