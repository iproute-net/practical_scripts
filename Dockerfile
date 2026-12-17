FROM python:3.13-alpine

# ss comes from iproute2, netstat from net-tools
RUN apk add --no-cache iproute2 tcpdump net-tools

RUN pip install --no-cache-dir mcast-tools==0.2.2

# adds --port/-p (single, list or range) to mcast-send and mcast-receive
COPY mcast-tools-port.patch /tmp/mcast-tools-port.patch
RUN apk add --no-cache --virtual .patch-dep patch \
 && cd "$(python -c 'import os,mcast_tools;print(os.path.dirname(os.path.dirname(mcast_tools.__file__)))')" \
 && patch -p1 < /tmp/mcast-tools-port.patch \
 && rm /tmp/mcast-tools-port.patch \
 && apk del .patch-dep \
 && mcast-send --version
