#!/bin/bash
# Standard AWS-style user data: install a web server from the OS package manager and start it.
dnf install -y nginx
echo "<h1>Hello from web instance $(hostname)</h1>" > /usr/share/nginx/html/index.html
# Real EC2 would use: systemctl enable --now nginx. Floci's Amazon Linux image has no systemd, so start nginx directly.
nginx
