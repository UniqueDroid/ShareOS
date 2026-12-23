/*
 * For tests/test-scanner.sh with qemu-user on a big-endian target (MIPS64):
 * getifaddrs() that knows only 127.0.0.1, loaded with LD_PRELOAD.
 *
 * qemu-user 8.2 passes netlink attributes it does not know (IFLA_DEVLINK_PORT,
 * 32833) on without swapping their bytes; the getifaddrs() of musl then never
 * comes back. On the real box the kernel answers in the right byte order.
 */
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>

static struct sockaddr_in addr, mask;
static struct ifaddrs lo;

int getifaddrs(struct ifaddrs **p)
{
	addr.sin_family = mask.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	mask.sin_addr.s_addr = htonl(0xff000000);
	lo.ifa_name = "lo";
	lo.ifa_flags = IFF_UP | IFF_LOOPBACK | IFF_RUNNING;
	lo.ifa_addr = (struct sockaddr *)&addr;
	lo.ifa_netmask = (struct sockaddr *)&mask;
	*p = &lo;
	return 0;
}

void freeifaddrs(struct ifaddrs *p) { (void)p; }
