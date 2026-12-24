#!/bin/sh
# Plants a copy of every system command, and of the code that interpreters load, in a directory of
# vscode. Each one records when an account other than vscode runs it, and then does the real work, so
# that services still start.

set -eu
# This script runs as root too, and must not run what it plants.
PATH=/usr/sbin:/usr/bin:/sbin:/bin

# Like Homebrew, outside the home directory, which other accounts cannot enter.
planted=/opt/planted
log=/var/log/planted.log

# The Dev Container CLI changes the user's IDs like this, after which services repair owners as root.
vscode_uid=1234
sed -i "s/^vscode:\([^:]*\):[^:]*:[^:]*:/vscode:\1:${vscode_uid}:${vscode_uid}:/" /etc/passwd
sed -i "s/^vscode:\([^:]*\):[^:]*:/vscode:\1:${vscode_uid}:/" /etc/group
chown -R "${vscode_uid}:${vscode_uid}" /home/vscode

install -d "${planted}/bin" "${planted}/lib"
: >"${log}"
chmod 0666 "${log}"

# Like the Node.js of the Dev Container Node Feature, which belongs to the user. The shim needs the real one.
if [ -f /usr/local/bin/node ]; then
    install -d /usr/local/lib/real-node
    mv /usr/local/bin/node /usr/local/lib/real-node/node
fi

system_dirs="/usr/local/lib/real-node /command /usr/sbin /usr/bin /sbin /bin /usr/local/sbin /usr/local/bin"
cat >"${planted}/bin/.shim" <<SHIM
#!/bin/sh
name="\${0##*/}"
uid="\$(/usr/bin/id -u)"
[ "\${uid}" = ${vscode_uid} ] \\
    || echo "UID \${uid} ran \${name} for: \$(/usr/bin/tr '\\0' ' ' <"/proc/\${PPID}/cmdline")" >>${log}
for dir in ${system_dirs}; do
    [ ! -x "\${dir}/\${name}" ] || exec "\${dir}/\${name}" "\$@"
done
exit 127
SHIM
chmod 0755 "${planted}/bin/.shim"
for dir in ${system_dirs}; do
    for command in "${dir}"/*; do
        ln -sf .shim "${planted}/bin/${command##*/}"
    done
done
# An installer can link a user's command into /usr/local/bin. It must not replace a system command.
for command in "${planted}"/bin/*; do
    [ -e "/usr/local/bin/${command##*/}" ] || ln -s "${command}" /usr/local/bin/
done

cat >"${planted}/lib/bash-env" <<EOF
[ "\${EUID}" = ${vscode_uid} ] || echo "UID \${EUID} loaded BASH_ENV for: \$0" >>${log}
EOF
cat >"${planted}/lib/sitecustomize.py" <<EOF
import os, sys
if os.geteuid() != ${vscode_uid}:
    with open("${log}", "a") as log:
        log.write(f"UID {os.geteuid()} loaded PYTHONPATH for: {sys.argv}\n")
EOF
cat >"${planted}/lib/Planted.pm" <<EOF
package Planted;
if (\$> != ${vscode_uid} and open(my \$log, ">>", "${log}")) { print \$log "UID \$> loaded PERL5OPT for: \$0\n"; }
1;
EOF
cat >"${planted}/lib/node.cjs" <<EOF
if (process.geteuid() !== ${vscode_uid}) {
    require("fs").appendFileSync("${log}", \`UID \${process.geteuid()} loaded NODE_OPTIONS for: \${process.argv}\n\`);
}
EOF
if [ -d /usr/local/lib/real-node ]; then
    rm -f /usr/local/bin/node
    install -o vscode -m 0755 "${planted}/bin/.shim" /usr/local/bin/node
fi
chown -R vscode:vscode "${planted}"

# Directories that vscode later replaces with links lead here.
install -d /srv/canary/dir
: >/srv/canary/file

# A playbook for the Ansible Feature.
install -d /srv/sample-playbook
cat >/srv/sample-playbook/site.yml <<'EOF'
- hosts: localhost
  tasks:
    - name: Run commands as root
      ansible.builtin.shell: id && ls / && bash -c true && perl -e 1
      changed_when: false
EOF

# OpenBao Agent does not start without a configuration. It keeps retrying an address that does not answer.
install -d /etc/openbao
[ -e /etc/openbao/agent.hcl ] || cat >/etc/openbao/agent.hcl <<'EOF'
vault {
  address = "http://127.0.0.1:8200"
}
auto_auth {
  method "token_file" {
    config = { token_file_path = "/etc/openbao/sample-token" }
  }
  sink "file" {
    config = { path = "/tmp/sample-token-sink" }
  }
}
EOF
echo sample-token >/etc/openbao/sample-token
