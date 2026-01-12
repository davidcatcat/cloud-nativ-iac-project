# ------------------------------------------------------------
# 基底映像：CentOS Stream 9
# ------------------------------------------------------------
FROM trfore/docker-centos9-systemd

# 允許外部帶入使用者名稱，預設 "ansible"
ARG USERNAME=ansible
ENV USER=${USERNAME}
ENV HOME=/home/${USER}

# ------------------------------------------------------------
# 修復 CentOS Stream 9 repository 配置
# ------------------------------------------------------------
RUN rm -f /etc/yum.repos.d/centos*.repo && \
    rm -rf /var/cache/dnf/* && \
    rm -rf /var/cache/yum/*

COPY centos-stream.repo /etc/yum.repos.d/centos-stream.repo

# ------------------------------------------------------------
# 安裝 sudo 與 OpenSSH Server／Client
# ------------------------------------------------------------
RUN dnf clean all && \
    dnf makecache --refresh && \
    dnf -y install sudo openssh-server openssh-clients python3.9 python3.9-pip curl NetworkManager --allowerasing && \
    dnf clean all
# ------------------------------------------------------------
# 建立使用者並配置免密碼 sudo 權限
# ------------------------------------------------------------
RUN useradd -m ${USER} && \
    echo "${USER} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/${USER} && \
    chmod 0440 /etc/sudoers.d/${USER}

# ------------------------------------------------------------
# 設定 SSH 伺服器：產生 host key
# ------------------------------------------------------------
RUN mkdir -p /var/run/sshd && \
    ssh-keygen -A
    
# ------------------------------------------------------------
# 以新使用者身分，導入公鑰供免密碼登入
# ------------------------------------------------------------
USER ${USER}

RUN mkdir -p ~/.ssh && chmod 700 ~/.ssh

# 將同目錄的 id_rsa.pub 複製進容器
COPY --chown=${USER}:${USER} id_rsa.pub /home/${USER}/.ssh/authorized_keys
RUN chmod 700 /home/${USER}/.ssh && \
    chmod 600 /home/${USER}/.ssh/authorized_keys

# ------------------------------------------------------------
# 切回 root，設定服務並暴露 22 埠
# ------------------------------------------------------------
USER root

# 啟用 NetworkManager 服務和複製啟動腳本
RUN systemctl enable NetworkManager
COPY start-services.sh /usr/local/bin/start-services.sh
RUN chmod +x /usr/local/bin/start-services.sh

EXPOSE 22

# 使用啟動腳本作為容器入口點
CMD ["/usr/local/bin/start-services.sh"]
