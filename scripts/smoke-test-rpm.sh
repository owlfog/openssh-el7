#!/usr/bin/env bash
set -euo pipefail

cd /tmp
version=$(awk '/^Version:/ { print $2 }' /work/packaging/SPECS/ssh10.spec.in)
rpms=(/work/dist/rpms/ssh10{,-server}-"$version-$OPENSSH_RELEASE.el7.rhcustom.x86_64.rpm")
rpm -q openssh openssh-clients openssh-server openssl-libs
sha256sum /usr/bin/ssh /usr/sbin/sshd /etc/ssh/{ssh,sshd}_config /etc/pam.d/sshd \
  /usr/lib/systemd/system/sshd.service /usr/lib64/libcrypto.so.10 > stock.sha256
rpm -K "${rpms[@]}"
rpm -Uvh "${rpms[@]}"
sha256sum -c stock.sha256
rpm -V ssh10 ssh10-server
test ! -e /etc/systemd/system/multi-user.target.wants/sshd10.service
test ! -e /etc/ssh10/ssh_host_mldsa44_ed25519_key
export PATH=/opt/ssh10/bin:$PATH
daemon=/opt/ssh10/sbin/sshd
ssh -V
"$daemon" -V
for file in /opt/ssh10/{bin,sbin,libexec}/*; do
  libs=$(ldd "$file")
  if grep -Eq 'libcrypto\.so|libssl\.so|not found' <<< "$libs"; then
    echo "$file: $libs" >&2
    exit 1
  fi
done
ssh -G -T localhost > client.conf
grep -Fx 'kexalgorithms mlkem768x25519-sha256' client.conf
grep -Fx 'hostkeyalgorithms ssh-mldsa44-ed25519' client.conf
user_algorithms=ssh-mldsa44-ed25519,rsa-sha2-512,ssh-ed25519,ecdsa-sha2-nistp256,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521
grep -Fx "pubkeyacceptedalgorithms $user_algorithms" client.conf

hostkey=/etc/ssh10/ssh_host_mldsa44_ed25519_key
rsa_hostkey=/etc/ssh10/ssh_host_rsa_key
test ! -e "$rsa_hostkey"
ssh-keygen -q -t mldsa44-ed25519 -N '' -f "$hostkey"
ssh-keygen -q -t rsa -b 4096 -N '' -f "$rsa_hostkey"
"$daemon" -t
"$daemon" -T > server.conf
test "$(awk 'tolower($1) == "port" {print $2}' server.conf)" = 2222
for setting in 'listenaddress 0.0.0.0:2222' 'usepam yes' \
    'permitrootlogin no' 'passwordauthentication no' 'kbdinteractiveauthentication no' \
    'authenticationmethods publickey' 'requiredrsasize 2048' \
    'authorizedkeysfile .ssh/authorized_keys' "pubkeyacceptedalgorithms $user_algorithms" \
    'macs hmac-sha2-512-etm@openssh.com,hmac-sha2-256-etm@openssh.com' \
    'hostkeyalgorithms ssh-mldsa44-ed25519,rsa-sha2-512' \
    'ciphers chacha20-poly1305@openssh.com,aes256-gcm@openssh.com' \
    'kexalgorithms mlkem768x25519-sha256,sntrup761x25519-sha512@openssh.com'; do
  grep -Fix "$setting" server.conf
done

# Обе службы должны запускаться одновременно.
/usr/bin/ssh-keygen -A
/usr/sbin/sshd -E /tmp/stock.log

useradd -m tester
ssh-keygen -q -t mldsa44-ed25519 -N '' -f /tmp/client
ssh-keygen -q -t ed25519 -N '' -f /tmp/classic
ssh-keygen -q -t rsa -b 2048 -N '' -f /tmp/rsa2048
ssh-keygen -q -t rsa -b 4096 -N '' -f /tmp/rsa4096
install -d -m700 -o tester -g tester /home/tester/.ssh
cat client.pub classic.pub rsa2048.pub rsa4096.pub > keys
install -m600 -o tester -g tester keys /home/tester/.ssh/authorized_keys
echo "[127.0.0.1]:2222 $(cat "$hostkey.pub")" > known_hosts
target=tester@127.0.0.1
opts=(-o Port=2222 -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes
      -o UserKnownHostsFile=/tmp/known_hosts -o ConnectTimeout=5)
trap 'cat server.log client.log >&2' ERR
start_daemon() {
  "$daemon" -D -e "$@" 2>server.log &
  pid=$!
  for i in {1..50}; do
    if grep -Fq 'Server listening on 0.0.0.0 port 2222.' server.log; then return; fi
    sleep 0.1
  done
  return 1
}
start_daemon
trap 'kill "$pid" 2>/dev/null || true' EXIT
grep -F 'Server listening on 0.0.0.0 port 22.' stock.log
ssh -vv "${opts[@]}" -i /tmp/client "$target" 'id -un' > result 2>client.log
grep -Fx tester result
grep -F 'kex: algorithm: mlkem768x25519-sha256' client.log
grep -F 'kex: host key algorithm: ssh-mldsa44-ed25519' client.log
grep -E 'Accepted publickey for tester .* MLDSA44-ED25519 ' server.log
echo 'ssh10 sftp' > sent
printf 'put sent incoming\nget incoming received\n' | sftp -b - "${opts[@]}" -i /tmp/client "$target"
cmp sent received

ssh "${opts[@]}" -i /tmp/classic "$target" 'id -un' > result
grep -Fx tester result
grep -E 'Accepted publickey for tester .* ED25519 ' server.log

# Each negative test changes just one part of a working connection.
reject() {
  local error=$1
  shift
  if ssh "${opts[@]}" "$@" "$target" true 2>failure.log; then
    echo "Unexpected login: $*" >&2
    exit 1
  fi
  grep -Fi "$error" failure.log
}
reject 'no matching key exchange method' -i /tmp/client -o KexAlgorithms=curve25519-sha256
reject 'no matching host key type' -i /tmp/client -o HostKeyAlgorithms=ssh-ed25519
kill "$pid"
wait "$pid" || :
trap - EXIT

# Пример из README после ротации. Проверяем на тех же authorized_keys.
sed -e 's/^RequiredRSASize .*/RequiredRSASize 3072/' \
    -e 's/^PubkeyAcceptedAlgorithms .*/PubkeyAcceptedAlgorithms ssh-mldsa44-ed25519,rsa-sha2-512/' \
    /etc/ssh10/sshd_config > /tmp/after-rotation.conf
"$daemon" -t -f /tmp/after-rotation.conf
start_daemon -f /tmp/after-rotation.conf
trap 'kill "$pid" 2>/dev/null || true' EXIT
for key in client rsa4096; do
  ssh "${opts[@]}" -i "/tmp/$key" "$target" 'id -un' > result
  grep -Fx tester result
done
reject 'permission denied' -i /tmp/rsa2048
reject 'permission denied' -i /tmp/classic
kill "$pid"
wait "$pid" || :
trap - EXIT ERR

# Preserve locally managed keys and configuration across a package reinstall.
echo '# local edit' >> /etc/ssh10/sshd_config
sha256sum "$hostkey" "$rsa_hostkey" /etc/ssh10/{ssh,sshd}_config > saved.sha256
rpm -Uvh --replacepkgs "${rpms[@]}"
sha256sum -c saved.sha256
"$daemon" -t
rpm -e ssh10-server ssh10
sha256sum -c stock.sha256
test -s "$hostkey"
test -s "$rsa_hostkey"
echo 'OpenSSH EL7 smoke passed'
