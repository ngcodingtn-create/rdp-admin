#!/bin/bash
# First-boot setup for the Ubuntu test server: web server with a simple test page.
# The user "tester" is created by Google's guest agent from the ssh-keys metadata (key login, sudo).
if [ ! -f /var/lib/test-server-ready ]; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq nginx
  cat > /var/www/html/index.html <<'HTML'
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Test server</title>
<style>body{font-family:system-ui,sans-serif;max-width:40rem;margin:4rem auto;padding:0 1rem;color:#17201b;background:#f3f5f2}
code{background:#fff;padding:.1rem .3rem;border-radius:4px}</style></head>
<body><h1>Test server is up</h1>
<p>Ubuntu 24.04 on Google Cloud (e2-medium). nginx serves this page from <code>/var/www/html</code>.</p>
<p>Sign in: <code>ssh tester@this-address</code></p></body></html>
HTML
  systemctl enable --now nginx
  touch /var/lib/test-server-ready
fi
