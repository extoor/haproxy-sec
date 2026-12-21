#!/bin/sh
# Collects HAProxy and what it needs at run time into a root directory for an image FROM scratch (run in the official
# Alpine image, as root): the binary, every shared library it is linked against (ldd, symlinks resolved), CA
# certificates, passwd / group with the user haproxy (99:99), the config and state directories, and for scanners
# (trivy) the Alpine release plus the apk records of exactly the packages whose files were copied: the libraries are
# then checked against the Alpine advisories, and nothing is reported for packages that are not there. Then runs
# `haproxy -vv` inside that root (chroot) to prove nothing is missing.
set -eu

out=${1:?usage: collect.sh <output root>}
bin=/usr/local/sbin/haproxy

files=/tmp/files # every path copied, and the file it resolves to (apk records name either)
: > "$files"
copy() { # copy a file to the same path under $out, following symlinks
    install -D -m "$2" "$1" "$out$1"
    printf '%s\n%s\n' "$1" "$(readlink -f "$1")" >> "$files"
}

copy "$bin" 0755

# ldd lines: "libssl.so.3 => /usr/lib/libssl.so.3 (0x…)" and "/lib/ld-musl-x86_64.so.1 (0x…)"
ldd "$bin" | awk '$2 == "=>" && $3 ~ /^\// { print $3; next } $1 ~ /^\// { print $1 }' | sort -u > /tmp/libs
test -s /tmp/libs
while read -r lib; do
    copy "$lib" 0755
done < /tmp/libs

copy /etc/ssl/certs/ca-certificates.crt 0644

copy /etc/os-release 0644
copy /etc/alpine-release 0644

# apk database: the records (blank-line separated, F: directory, R: file in it) owning any copied file
mkdir -p "$out/lib/apk/db"
awk -v list="$files" '
    BEGIN { while ((getline l < list) > 0) { sub(/^\//, "", l); want[l] = 1 } }
    /^$/ { if (keep) printf "%s\n", rec; rec = ""; keep = 0; dir = ""; next }
    { rec = rec $0 "\n" }
    /^F:/ { dir = substr($0, 3) }
    /^R:/ { if ((dir "/" substr($0, 3)) in want) keep = 1 }
    END { if (keep) printf "%s\n", rec }
' /lib/apk/db/installed > "$out/lib/apk/db/installed"
grep '^P:' "$out/lib/apk/db/installed" | cut -c3- | sort > /tmp/pkgs
grep -qx musl /tmp/pkgs # the C library at least, else the match is broken

mkdir -p "$out/etc" "$out/usr/local/etc/haproxy" "$out/var/lib/haproxy"
printf 'root:x:0:0:root:/:/sbin/nologin\nhaproxy:x:99:99:haproxy:/var/lib/haproxy:/sbin/nologin\n' > "$out/etc/passwd"
printf 'root:x:0:\nhaproxy:x:99:\n' > "$out/etc/group"
chown 99:99 "$out/var/lib/haproxy"

# no pipe into head: its early close would hide a failing haproxy
chroot "$out" "$bin" -vv > /tmp/vv
head -n 3 /tmp/vv
echo "collected: $(wc -l < /tmp/libs) libraries; apk records: $(tr '\n' ' ' < /tmp/pkgs)"
