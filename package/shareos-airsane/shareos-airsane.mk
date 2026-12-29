################################################################################
#
# shareos-airsane – eSCL server for SANE scanners, system app "scanner"
#
################################################################################

SHAREOS_AIRSANE_VERSION = 0.4.9
SHAREOS_AIRSANE_SITE = $(call github,SimulPiscator,AirSane,v$(SHAREOS_AIRSANE_VERSION))
SHAREOS_AIRSANE_LICENSE = GPL-3.0+
SHAREOS_AIRSANE_LICENSE_FILES = LICENSE
SHAREOS_AIRSANE_DEPENDENCIES = sane-backends jpeg libpng libusb

# Each request runs in a thread, a scan as well. musl gives a thread 128 KB of
# stack; one function of the driver canon_lide70 alone takes 316 KB, and the
# server died at the first scan from the network (#335). musl takes the default
# from the program's header; the memory is only used when it is needed.
SHAREOS_AIRSANE_CONF_OPTS = \
	-DCMAKE_EXE_LINKER_FLAGS="$(TARGET_LDFLAGS) -Wl,-z,stack-size=2097152"

# only the program: its own install rules want systemd and look into the
# host's /etc
define SHAREOS_AIRSANE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(SHAREOS_AIRSANE_BUILDDIR)/airsaned $(TARGET_DIR)/usr/sbin/airsaned
endef

# The configuration of SANE for the box, with only the drivers for USB. "test"
# is the virtual scanner of the tests: in the package, but not in dll.conf.
define SHAREOS_AIRSANE_INSTALL_CONF
	rm -rf $(TARGET_DIR)/usr/share/shareos-scanner/sane.d
	mkdir -p $(TARGET_DIR)/usr/share/shareos-scanner/sane.d
	for b in $(SHAREOS_SANE_BACKENDS); do \
		if [ -f $(TARGET_DIR)/etc/sane.d/$$b.conf ]; then \
			cp $(TARGET_DIR)/etc/sane.d/$$b.conf $(TARGET_DIR)/usr/share/shareos-scanner/sane.d/ || exit 1; \
		fi; \
	done
	cp $(SHAREOS_AIRSANE_PKGDIR)/sane.d/*.conf $(TARGET_DIR)/usr/share/shareos-scanner/sane.d/
	printf '%s\n' $(filter-out test,$(SHAREOS_SANE_BACKENDS)) > $(TARGET_DIR)/usr/share/shareos-scanner/sane.d/dll.conf
endef
SHAREOS_AIRSANE_POST_INSTALL_TARGET_HOOKS += SHAREOS_AIRSANE_INSTALL_CONF

$(eval $(cmake-package))
