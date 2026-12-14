#!/bin/sh
set -eu

SFTP_USER="${SFTP_USER:-backup}"
SFTP_UID="${SFTP_UID:-1000}"
SFTP_GID="${SFTP_GID:-1000}"

if ! printf '%s' "${SFTP_USER}" | grep -Eq '^[a-z_][a-z0-9_-]*$'; then
    echo "ERROR: Invalid SFTP_USER '${SFTP_USER}'. Must match ^[a-z_][a-z0-9_-]*$" >&2
    exit 1
fi

if [ "${SFTP_USER}" = "root" ]; then
    echo "ERROR: SFTP_USER cannot be 'root'." >&2
    exit 1
fi

if ! printf '%s' "${SFTP_UID}" | grep -Eq '^[0-9]+$' || ! printf '%s' "${SFTP_GID}" | grep -Eq '^[0-9]+$'; then
    echo "ERROR: SFTP_UID and SFTP_GID must be numeric." >&2
    exit 1
fi

if [ "${SFTP_UID}" -eq 0 ] || [ "${SFTP_GID}" -eq 0 ]; then
    echo "ERROR: SFTP_UID and SFTP_GID cannot be 0." >&2
    exit 1
fi

if ! getent group sftpusers >/dev/null 2>&1; then
    addgroup -S sftpusers
fi

if PRIMARY_GROUP_ENTRY="$(getent group "${SFTP_GID}" 2>/dev/null)"; then
    PRIMARY_GROUP="$(printf '%s' "${PRIMARY_GROUP_ENTRY}" | cut -d: -f1)"
else
    PRIMARY_GROUP="${SFTP_USER}"
    addgroup -g "${SFTP_GID}" "${PRIMARY_GROUP}"
fi

if ! id -u "${SFTP_USER}" >/dev/null 2>&1; then
    adduser -D -H -h "/home/${SFTP_USER}" -s /sbin/nologin -u "${SFTP_UID}" -G "${PRIMARY_GROUP}" "${SFTP_USER}"
fi

if ! id -nG "${SFTP_USER}" | tr ' ' '\n' | grep -qx 'sftpusers'; then
    addgroup "${SFTP_USER}" sftpusers
fi

# Unlock account for public-key auth on Alpine (adduser -D sets '!' in /etc/shadow).
sed -i "s/^${SFTP_USER}:!:/${SFTP_USER}:*:/" /etc/shadow

mkdir -p "/home/${SFTP_USER}/backups"
chown root:root "/home/${SFTP_USER}"
chmod 755 "/home/${SFTP_USER}"
chown "${SFTP_UID}:${SFTP_GID}" "/home/${SFTP_USER}/backups"
chmod 750 "/home/${SFTP_USER}/backups"

mkdir -p /etc/ssh/host_keys
if [ ! -f /etc/ssh/host_keys/ssh_host_ed25519_key ]; then
    ssh-keygen -t ed25519 -f /etc/ssh/host_keys/ssh_host_ed25519_key -N ""
fi
chown root:root /etc/ssh/host_keys /etc/ssh/host_keys/ssh_host_ed25519_key /etc/ssh/host_keys/ssh_host_ed25519_key.pub
chmod 700 /etc/ssh/host_keys
chmod 600 /etc/ssh/host_keys/ssh_host_ed25519_key
chmod 644 /etc/ssh/host_keys/ssh_host_ed25519_key.pub

mkdir -p /etc/ssh/authorized_keys
AUTH_KEYS_DEST="/etc/ssh/authorized_keys/${SFTP_USER}"

if [ ! -f /etc/ssh/authorized_keys.source ]; then
    echo "ERROR: /etc/ssh/authorized_keys.source not found. Mount your authorized_keys file to /etc/ssh/authorized_keys.source." >&2
    exit 1
fi

if ! grep -Eq '^[^#[:space:]]' /etc/ssh/authorized_keys.source; then
    echo "ERROR: /etc/ssh/authorized_keys.source contains no SSH public keys." >&2
    exit 1
fi

cp /etc/ssh/authorized_keys.source "${AUTH_KEYS_DEST}"

chown root:root /etc/ssh/authorized_keys "${AUTH_KEYS_DEST}"
chmod 755 /etc/ssh/authorized_keys
chmod 644 "${AUTH_KEYS_DEST}"

/usr/sbin/sshd -t
exec /usr/sbin/sshd -D -e
