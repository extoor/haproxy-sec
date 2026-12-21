#!/bin/sh
# Collects HAProxy and what it needs at run time into a root directory for an image FROM scratch (run in the official
# Alpine image, as root): the binary, every shared library it is linked against (ldd, symlinks resolved), CA
# certificates, passwd / group with the user haproxy (99:99), the config and state directories. Then runs
# `haproxy -vv` inside that root (chroot) to prove nothing is missing.
set -eu

out=${1:?usage: collect.sh <output root>}
bin=/usr/local/sbin/haproxy

copy() { # copy a file to the same path under $out, following symlinks
    install -D -m "$2" "$1" "$out$1"
}

copy "$bin" 0755

# ldd lines: "libssl.so.3 => /usr/lib/libssl.so.3 (0x…)" and "/lib/ld-musl-x86_64.so.1 (0x…)"
ldd "$bin" | awk '$2 == "=>" && $3 ~ /^\// { print $3; next } $1 ~ /^\// { print $1 }' | sort -u > /tmp/libs
test -s /tmp/libs
while read -r lib; do
    copy "$lib" 0755
done < /tmp/libs

copy /etc/ssl/certs/ca-certificates.crt 0644

mkdir -p "$out/etc" "$out/usr/local/etc/haproxy" "$out/var/lib/haproxy"
printf 'root:x:0:0:root:/:/sbin/nologin\nhaproxy:x:99:99:haproxy:/var/lib/haproxy:/sbin/nologin\n' > "$out/etc/passwd"
printf 'root:x:0:\nhaproxy:x:99:\n' > "$out/etc/group"
chown 99:99 "$out/var/lib/haproxy"

# no pipe into head: its early close would hide a failing haproxy
chroot "$out" "$bin" -vv > /tmp/vv
head -n 3 /tmp/vv
echo "collected: $(wc -l < /tmp/libs) libraries"
