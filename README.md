# Homelab SFTP Backup Server

Minimal, chrooted, key-only OpenSSH SFTP server running on Alpine Linux for Docker Compose and Dokploy.

## 1. Generate a backup SSH key (on your Linux desktop)

```bash
ssh-keygen -t ed25519 -f ~/.ssh/homelab_sftp_ed25519 -C "desktop-backup"
cat ~/.ssh/homelab_sftp_ed25519.pub
```

## 2. Local Docker Compose setup

```bash
mkdir -p config
# Add one SSH public key per line (e.g. desktop + laptop)
cat ~/.ssh/homelab_sftp_ed25519.pub >> config/authorized_keys

cp .env.example .env
# Edit .env if you want to change BACKUP_DATA_DIR (e.g. /mnt/backups/sftp) or SFTP_PORT
docker compose up -d --build
```

## 3. Dokploy deployment

1. Create a **Compose** service pointing to this repository.
2. Do **not** attach an HTTP domain or reverse proxy (SFTP uses raw TCP on port `2222`).
3. Prepare the host directories and `authorized_keys` file on the mini PC (`host-keys` and `backups` must be **directories**, while `authorized_keys` is a **file**):

```bash
mkdir -p /backup/data /backup/ssh/host-keys
chmod 700 /backup/ssh/host-keys

# Create the authorized_keys file and add one public key per line
touch /backup/ssh/authorized_keys
chmod 644 /backup/ssh/authorized_keys
```

4. Set environment variables in Dokploy:
   - `SFTP_USER=backup`
   - `SFTP_UID=1000` (match your host backup directory owner if needed)
   - `SFTP_GID=1000`
   - `SFTP_PORT=2222`
   - `BACKUP_DATA_DIR=/backup/data` (dedicated disk/mount on the mini PC)
   - `HOST_KEYS_DIR=/backup/ssh/host-keys` (persists SSH host key across container recreations)
   - `AUTHORIZED_KEYS_FILE=/backup/ssh/authorized_keys`
5. Deploy the stack.

## 4. Verify SFTP access and shell isolation

Test SFTP login (lands directly in `/backups` inside the chroot):

```bash
sftp -i ~/.ssh/homelab_sftp_ed25519 -P 2222 backup@<mini-pc-ip>
```

Verify interactive shell and command execution are blocked:

```bash
ssh -i ~/.ssh/homelab_sftp_ed25519 -p 2222 backup@<mini-pc-ip> id
```

This should fail with `This service allows sftp connections only.` or a closed connection.

## 5. Using with Restic (recommended)

Restic works natively over SFTP:

```bash
restic -r sftp:backup@<mini-pc-ip>:/backups/desktop -o sftp.args="-i ~/.ssh/homelab_sftp_ed25519 -p 2222" init
```

> **Note on BorgBackup:** Restic speaks standard SFTP natively, so it works out of the box with this container. BorgBackup requires `borg serve` over SSH rather than SFTP-only, so it is not supported by an SFTP-only container.
