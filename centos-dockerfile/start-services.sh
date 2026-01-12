#!/bin/bash

# 啟動 NetworkManager
systemctl start NetworkManager

# 啟動 SSH 服務
systemctl start sshd

# 保持容器運行
exec /usr/sbin/init