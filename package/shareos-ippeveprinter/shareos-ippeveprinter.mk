################################################################################
#
# shareos-ippeveprinter – the printer program of CUPS, system app "pdfprinter"
#
################################################################################

# the same version as buildroot's package "cups" (not used: it builds the whole
# server and its library)
SHAREOS_IPPEVEPRINTER_VERSION = 2.4.20
SHAREOS_IPPEVEPRINTER_SOURCE = cups-$(SHAREOS_IPPEVEPRINTER_VERSION)-source.tar.gz
SHAREOS_IPPEVEPRINTER_SITE = https://github.com/OpenPrinting/cups/releases/download/v$(SHAREOS_IPPEVEPRINTER_VERSION)
SHAREOS_IPPEVEPRINTER_LICENSE = Apache-2.0 with GPL-2.0/LGPL-2.0 exception, GPL-2.0+ (print2pdf)
SHAREOS_IPPEVEPRINTER_LICENSE_FILES = LICENSE NOTICE
SHAREOS_IPPEVEPRINTER_DEPENDENCIES = host-pkgconf zlib

# libcups goes into the program (static), nothing else is built
SHAREOS_IPPEVEPRINTER_CONF_OPTS = \
	--disable-shared \
	--disable-gssapi \
	--disable-pam \
	--disable-dbus \
	--disable-libusb \
	--disable-libpaper \
	--without-rcdir \
	--with-tls=no \
	--with-dnssd=no

define SHAREOS_IPPEVEPRINTER_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D)/cups libcups.a
	$(TARGET_MAKE_ENV) $(MAKE) -C $(@D)/tools ippeveprinter
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) -o $(@D)/print2pdf $(SHAREOS_IPPEVEPRINTER_PKGDIR)/src/print2pdf.c -lz
endef

define SHAREOS_IPPEVEPRINTER_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/tools/ippeveprinter $(TARGET_DIR)/usr/bin/ippeveprinter
	$(INSTALL) -D -m 0755 $(@D)/print2pdf $(TARGET_DIR)/usr/bin/print2pdf
endef

$(eval $(autotools-package))
