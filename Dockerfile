FROM rockylinux/rockylinux:10
RUN dnf -y  update
RUN dnf -y install epel-release
RUN dnf config-manager --set-enabled crb
RUN dnf -y  update 
RUN dnf -y  upgrade
RUN curl https://rspamd.com/rpm-stable/centos-10/rspamd.repo > /etc/yum.repos.d/rspamd.repo 
RUN update-crypto-policies --set LEGACY
RUN rpm --import https://rspamd.com/rpm-stable/gpg.key
RUN dnf update -y
RUN dnf -y install git man sudo chrony crontabs logrotate bzip2 postfix-* htop procps-ng ca-certificates unbound valkey rspamd libffi-devel dovecot-pigeonhole python3 opendkim-tools opendkim bind-utils net-tools postfix cyrus-sasl cyrus-sasl-plain cyrus-sasl-md5 clamav clamd clamav-update clamav-devel clamav-scanner-systemd clamav-data clamav-server clamav-server-systemd dovecot supervisor httpd mod_ssl telnet rsyslog vi vim wget rsync glibc-gconv-extra 
# Restore Rocky Linux 10.2 modern DEFAULT crypto policy (enables TLS 1.3 Post-Quantum Hybrid X25519MLKEM768)
RUN update-crypto-policies --set DEFAULT
EXPOSE 25 143 465 587 993 995 4190
VOLUME ["/etc/postfix","/etc/dovecot/","/etc/letsencrypt","/home/vmail","/var/log","/etc/rspamd","/etc/opendkim","/var/lib/rspamd","/etc/dovecot/welcome_templates"]
RUN rm -rf /etc/logrotate.d/*
COPY rsyslog.conf /etc/rsyslog.conf
COPY listen.conf /etc/rsyslog.d/listen.conf
COPY postfix_config/ /etc/postfix/
COPY sysconfig/ /etc/sysconfig/
COPY dovecot/ /etc/dovecot/
COPY dovecot/conf.d/auth-passwdfile.conf.ext /usr/local/share/kafeiou-dovecot/auth-passwdfile.conf.ext
COPY opendkim/ /etc/opendkim/
COPY rspamd/  /etc/rspamd/
COPY rspamd_www/sbom.html /usr/share/rspamd/www/sbom.html
COPY rspamd/kafeiou.d/sbom_map.lua /usr/local/share/kafeiou-sbom/sbom_map.lua
COPY rspamd/kafeiou.d/quarantine_redirect.lua /usr/local/share/kafeiou-multidomain/quarantine_redirect.lua
COPY dovecot/sieve/global/autoreply_handler.sieve /usr/local/share/kafeiou-multidomain/autoreply_handler.sieve
COPY clamd/clamd.d/   /etc/clamd.d/
COPY setup.sh /setup.sh
COPY start_dovecot.sh /start_dovecot.sh
COPY logrotate.d/ /etc/logrotate.d/
COPY getOpenDKIM.sh /getOpenDKIM.sh
COPY make_fake_cert.sh /make_fake_cert.sh
COPY scripts/ /usr/lib/dovecot/sieve-pipe/
RUN cp /usr/lib/dovecot/sieve-pipe/postlogin.sh /usr/lib/dovecot/postlogin.sh && chmod 755 /usr/lib/dovecot/postlogin.sh
RUN cp /usr/lib/dovecot/sieve-pipe/localuser.sh /usr/local/bin/localuser && chmod 755 /usr/local/bin/localuser
RUN cp /usr/lib/dovecot/sieve-pipe/maildomain.sh /usr/local/bin/maildomain && chmod 755 /usr/local/bin/maildomain
RUN chmod 755 /usr/lib/dovecot/sieve-pipe/*.py /usr/lib/dovecot/sieve-pipe/*.sh
RUN /usr/sbin/unbound-anchor -a /var/lib/unbound/root.key -c /etc/unbound/icannbundle.pem
RUN unbound-control-setup
RUN chown -R _rspamd:_rspamd /etc/rspamd/maps.d
RUN chown -R _rspamd:_rspamd /etc/rspamd/kafeiou.d
RUN chown -R _rspamd:_rspamd /var/lib/rspamd
RUN usermod -aG clamscan _rspamd
RUN usermod -aG virusgroup _rspamd
RUN chmod +x /start_dovecot.sh;chmod +x /make_fake_cert.sh;chmod +x /setup.sh;
RUN chmod +x /getOpenDKIM.sh
RUN groupadd vmail -g 1001;useradd vmail -u 1001 -g 1001
RUN mkdir -p /etc/dovecot/sieve/global
RUN /usr/bin/sievec /etc/dovecot/sieve/global/autoreply_handler.sieve 2>/dev/null || true
COPY supervisord.conf /etc
CMD ["/setup.sh"]
