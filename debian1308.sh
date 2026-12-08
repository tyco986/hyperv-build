#!/bin/bash
# Debian 虚拟机初始化：开发工具、远程桌面、组网（root 执行）
set -euo pipefail
export PATH="/usr/sbin:/usr/bin:/sbin:/bin:${PATH}"
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a

# ---------- 0. 前置检查 ----------
if [ "$(id -u)" -ne 0 ]; then
  echo "run as root"
  exit 1
fi

DEV_USER=dev
XRDP_GROUP=xrdpusers
SESMAN_INI=/etc/xrdp/sesman.ini

# ---------- 1. 基础包与 SSH ----------
apt update
apt install -y ca-certificates curl gpg wget openssh-server jq timeshift xrdp xorgxrdp
systemctl enable --now ssh
install -m 0755 -d /etc/apt/keyrings

# ---------- 2. APT 源：Cursor ----------
curl -fsSL https://downloads.cursor.com/keys/anysphere.asc \
  | gpg --dearmor \
  | tee /etc/apt/keyrings/cursor.gpg > /dev/null
echo "deb [arch=amd64,arm64 signed-by=/etc/apt/keyrings/cursor.gpg] https://downloads.cursor.com/aptrepo stable main" \
  > /etc/apt/sources.list.d/cursor.list

# ---------- 3. APT 源：Chrome ----------
wget -qO- https://dl.google.com/linux/linux_signing_key.pub \
  | gpg --dearmor -o /usr/share/keyrings/google-chrome.gpg
echo "deb [arch=amd64 signed-by=/usr/share/keyrings/google-chrome.gpg] http://dl.google.com/linux/chrome/deb/ stable main" \
  > /etc/apt/sources.list.d/google-chrome.list

# ---------- 4. APT 源：Docker ----------
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  > /etc/apt/sources.list.d/docker.list

# ---------- 5. APT 源：NVIDIA Container Toolkit ----------
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
  | gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
  | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
  > /etc/apt/sources.list.d/nvidia-container-toolkit.list

# ---------- 6. 安装 Cursor / Chrome / Docker / NVIDIA toolkit ----------
apt update
apt install -y cursor google-chrome-stable \
  docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
  nvidia-container-toolkit
systemctl enable --now docker
nvidia-ctk runtime configure --runtime=docker
systemctl restart docker

# ---------- 7. ZeroTier ----------
curl -s https://install.zerotier.com | bash
systemctl enable --now zerotier-one

# ---------- 8. Tailscale ----------
curl -fsSL https://tailscale.com/install.sh | sh
systemctl enable --now tailscaled

# ---------- 9. 用户组：docker ----------
id "${DEV_USER}" >/dev/null
getent group docker >/dev/null
/usr/sbin/usermod -aG docker "${DEV_USER}"

# ---------- 10. xrdp：证书组与登录白名单 ----------
/usr/sbin/usermod -aG ssl-cert xrdp
getent group "${XRDP_GROUP}" >/dev/null || /usr/sbin/groupadd "${XRDP_GROUP}"
/usr/sbin/usermod -aG "${XRDP_GROUP}" "${DEV_USER}"
while IFS='=' read -r key value; do
  if grep -qE "^;?${key}=" "${SESMAN_INI}"; then
    sed -i -E "s|^;?${key}=.*|${key}=${value}|" "${SESMAN_INI}"
  else
    printf '%s=%s\n' "${key}" "${value}" >> "${SESMAN_INI}"
  fi
done <<EOF
AllowRootLogin=false
TerminalServerUsers=${XRDP_GROUP}
AlwaysGroupCheck=true
EOF
systemctl enable --now xrdp
systemctl restart xrdp

# ---------- 11. GNOME 扩展：Extension Manager / Dash to Panel ----------
apt install -y gnome-shell-extension-manager gnome-shell-extension-dash-to-panel
runuser -u "${DEV_USER}" -- dbus-run-session gnome-extensions enable dash-to-panel@jderose9.github.com

# ---------- 12. fcitx5 为用户默认输入法 ----------
runuser -u "${DEV_USER}" -- im-config -n fcitx5

# ---------- 13. 收尾 ----------
echo "done: ${DEV_USER} in docker and ${XRDP_GROUP}; relogin ${DEV_USER} for docker group"
echo "then: tailscale up ; zerotier-cli join <NetworkID>"
