# An image with commands and code that vscode planted. See scripts/check-s6-root.sh.
ARG IMAGE
FROM ${IMAGE}
USER root
COPY plant.sh /tmp/plant.sh
RUN sh /tmp/plant.sh && /bin/rm /tmp/plant.sh
