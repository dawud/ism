# Build the proof tools and the pinned C dependencies separately.
ARG PULSE_IMAGE=localhost/verified-dns-server:pulse-candidate
ARG TRANSPORT_IMAGE=localhost/verified-dns-server:lowstar
FROM ${TRANSPORT_IMAGE} AS transport
FROM ${PULSE_IMAGE}
ARG USER_NAME=ism

ENV EVERPARSE_HOME=/opt/everparse
ENV MSQUIC_HOME=/opt/msquic
ENV PATH="/opt/everparse:${PATH}"
ENV ISM_BACKEND=pulse
ENV BUILD_LANE=pulse-v2026.09.13
COPY --from=transport --chown=${USER_NAME}:${USER_NAME} /opt/everparse /opt/everparse
COPY --from=transport /opt/msquic /opt/msquic
USER root
RUN chmod a+r /opt/ism/toolchain.lock
USER ${USER_NAME}
COPY --chown=${USER_NAME}:${USER_NAME} . /workspace
RUN python3 -c 'from pathlib import Path; import sys; sys.exit(Path("/opt/ism/toolchain.lock").read_bytes() != Path("migration/toolchain.lock").read_bytes())' \
    && test -x /opt/everparse/everparse.sh \
    && /opt/everparse/bin/fstar.exe --version | grep -Fx 'commit=7c23ae87427d49f73626f3bd045d7980f00b2685' \
    && /opt/everparse/bin/krml -version | grep -Fx 'KaRaMeL version: 02eb50d9c842fc1d8a741f5a6f35c1b903d6064e' \
    && test -f /opt/msquic/lib/libmsquic.so \
    && echo 'c9abfdd02c45910649dd335d6bd82718e4ddd2fdb35fe550567c78f032551e0c  /opt/msquic/include/msquic.h' | sha256sum -c - \
    && echo 'b285fa66b9c9bdc886c30ef92910da472692b25f5c6192416fb40f08f64e22ec  /opt/msquic/include/msquic_posix.h' | sha256sum -c - \
    && echo '9b13328d9aec8807a754b2bc391b31b5d09b1c5f6cec064012051683ed169055  /opt/msquic/include/quic_sal_stub.h' | sha256sum -c - \
    && python3 migration/check_toolchain.py --fstar-home "${FSTAR_HOME}"
CMD ["make", "verify"]
