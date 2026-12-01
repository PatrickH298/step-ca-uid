# step-ca exactly as upstream publishes it, except that its binary carries no
# file capability (README.md, "Why").
#
# Upstream gives /usr/local/bin/step-ca the file capability
# cap_net_bind_service, to listen on ports below 1024 without root. The kernel
# refuses to run a binary whose file capabilities the process cannot have, so
# with every capability dropped (cap_drop: [ALL]) upstream's image stops at
# "exec /usr/local/bin/step-ca: operation not permitted". A copy of the file
# carries no capability; it then runs as any uid, with none.
#
# Renovate proposes new versions here; CI publishes the image under the
# version on this line (README.md, "Image").
FROM smallstep/step-ca:0.30.2
USER root
RUN cp /usr/local/bin/step-ca /tmp/s && mv -f /tmp/s /usr/local/bin/step-ca \
 && chmod 0755 /usr/local/bin/step-ca
USER step
