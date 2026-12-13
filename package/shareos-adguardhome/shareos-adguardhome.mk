################################################################################
#
# shareos-adguardhome – AdGuard Home (DNS filter) for the system app
# "dnsfilter": the official static build for the box's processor (ARMv5, or
# MIPS64 big endian without FPU on the OCTEON boxes), not compiled here
#
################################################################################

SHAREOS_ADGUARDHOME_VERSION = 0.107.80
SHAREOS_ADGUARDHOME_SITE = https://github.com/AdguardTeam/AdGuardHome/releases/download/v$(SHAREOS_ADGUARDHOME_VERSION)
ifeq ($(BR2_mips64),y)
SHAREOS_ADGUARDHOME_SOURCE = AdGuardHome_linux_mips64_softfloat.tar.gz
else
SHAREOS_ADGUARDHOME_SOURCE = AdGuardHome_linux_armv5.tar.gz
endif
# the archive starts with "./AdGuardHome/"
SHAREOS_ADGUARDHOME_STRIP_COMPONENTS = 2
SHAREOS_ADGUARDHOME_LICENSE = GPL-3.0
SHAREOS_ADGUARDHOME_LICENSE_FILES = LICENSE.txt

define SHAREOS_ADGUARDHOME_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/AdGuardHome $(TARGET_DIR)/usr/bin/AdGuardHome
endef

$(eval $(generic-package))
