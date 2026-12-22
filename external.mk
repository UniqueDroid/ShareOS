# Go programs of the system apps: on the OCTEON boxes (no FPU) without
# floating-point instructions (else the kernel emulates each one) – Buildroot
# sets GOARM, but nothing for MIPS64. Every shareos-* Go package appends this
# to its _GO_ENV.
SHAREOS_GO_ARCH_ENV = $(if $(BR2_MIPS_SOFT_FLOAT),GOMIPS64=softfloat)

include $(sort $(wildcard $(BR2_EXTERNAL_SHAREOS_PATH)/package/*/*.mk))

# libwebsockets is only there for ttyd (System -> Terminal):
# - no HTTP/2: over HTTPS the browser would speak h2, which has no Host header,
#   and ttyd's origin check (-O) then refuses the terminal's WebSocket
# - no secure streams / connection monitor (and no HTML parser, which pulls
#   secure streams in): they ask
#   connectivitycheck.android.com in the background (captive portal check)
LIBWEBSOCKETS_CONF_OPTS += -DLWS_WITH_HTTP2=OFF -DLWS_WITH_SECURE_STREAMS=OFF -DLWS_WITH_CONMON=OFF \
	-DLWS_WITH_LHP=OFF

# TLS of ttyd through mbedtls, like curl and uhttpd – ttyd selects OpenSSL,
# whose 4.5 MB of libraries post-build.sh then removes (nothing else uses them)
LIBWEBSOCKETS_DEPENDENCIES += mbedtls
LIBWEBSOCKETS_CONF_OPTS += -DLWS_WITH_SSL=ON -DLWS_WITH_MBEDTLS=ON
# libevent (libevent_core for NFS' fsidd) without its OpenSSL part
LIBEVENT_CONF_OPTS += --disable-openssl

# rsync (snapshots) without OpenSSL: the libraries are removed from the target
# (post-build.sh); rsync only uses them for faster checksums
RSYNC_CONF_OPTS += --disable-openssl
RSYNC_DEPENDENCIES := $(filter-out openssl,$(RSYNC_DEPENDENCIES))

# Network UPS Tools (system app "nut") without OpenSSL: upsd only talks to
# upsmon on the box and plain NUT clients – 4.4 MB of libraries less
NUT_CONF_OPTS += --without-ssl
NUT_DEPENDENCIES := $(filter-out openssl,$(NUT_DEPENDENCIES))

# SANE (system app "scanner"): only drivers of USB scanners, not all 80 – and
# "test", the virtual scanner of the tests (tests/test-scanner.sh)
SHAREOS_SANE_BACKENDS = canon630u canon_lide70 epson2 genesys hp3500 hp3900 hp5400 \
	mustek_usb mustek_usb2 pixma plustek u12 umax1220u test
SANE_BACKENDS_CONF_ENV += BACKENDS="$(SHAREOS_SANE_BACKENDS)"
SANE_BACKENDS_CONF_OPTS += --disable-locking
# scanimage writes PNG when it finds libpng, which Buildroot does not order
SANE_BACKENDS_DEPENDENCIES += $(if $(BR2_PACKAGE_LIBPNG),libpng)

# Cavium OCTEON boxes (DNS-1200-05): the system is a squashfs in a bank of the
# flash (rootfs.squashfs); the kernel only carries a small initramfs that
# mounts it. buildroot builds the kernel's initramfs from rootfs.cpio, so that
# file is replaced by the small one (board/dlink/octeon/mk-initramfs.sh)
# before linux-rebuild-with-initramfs takes it.
ifeq ($(call qstrip,$(BR2_LINUX_KERNEL_DEFCONFIG)),cavium_octeon)
define SHAREOS_OCTEON_SMALL_INITRAMFS
	$(BR2_EXTERNAL_SHAREOS_PATH)/board/dlink/octeon/mk-initramfs.sh \
		$(BASE_TARGET_DIR) $(BINARIES_DIR) $(HOST_DIR) $(BR2_EXTERNAL_SHAREOS_PATH)/board/dlink/octeon
endef
ROOTFS_CPIO_POST_GEN_HOOKS += SHAREOS_OCTEON_SMALL_INITRAMFS
endif
