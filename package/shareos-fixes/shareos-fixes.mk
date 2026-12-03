################################################################################
#
# shareos-fixes – small adjustments to buildroot packages
#
################################################################################

# buildroot gives libcurl a default CA bundle only for OpenSSL and wolfSSL.
# With mbedTLS curl trusts no certificate at all ("not correctly signed by the
# trusted CA"), so the updater could not reach GitHub.
ifeq ($(BR2_PACKAGE_LIBCURL_MBEDTLS),y)
LIBCURL_CONF_OPTS += \
	--with-ca-bundle=/etc/ssl/certs/ca-certificates.crt \
	--with-ca-path=/etc/ssl/certs
endif

# libgpiod 2.3 (buildroot 2026.08) builds its GLib bindings whenever GLib is
# there; they need GIO/GObject, which the firmware leaves out (post-build.sh).
# ShareOS uses the C library only.
LIBGPIOD2_CONF_OPTS += -Dbindings-glib=disabled

# pkg-stats: util-linux 2.41.5 already contains the fix for the libblkid
# use-after-free (upstream c0186f14fbdb, "fix use-after-free in nested
# partition probing"); NVD lists every version before 2.42.2.
UTIL_LINUX_IGNORE_CVES += CVE-2026-13595
