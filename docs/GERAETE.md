# Unterstützte Geräte und Tester

*English version: [DEVICES.md](DEVICES.md)*

ShareOS wurde auf dem **D-Link DNS-320L rev A** entwickelt. Ab 0.2.0-beta.3
wird dasselbe System auch für die verwandten Kirkwood-Boxen gebaut. Sie haben
dieselbe Prozessorfamilie, dasselbe Flash-Layout und das Original-U-Boot; was
sich unterscheidet (Lüfter, Temperatursensor, Tasten, LEDs, Ausschalten), ist
je Modell in
[`/usr/lib/shareos/board.sh`](../board/dlink/dns320l/rootfs-overlay/usr/lib/shareos/board.sh)
beschrieben.

| Modell | Release-Dateien | RAM | Stand |
|---|---|---|---|
| DNS-320L rev A (A1–A3) | `ShareOS-<ver>-DNS-320L-rev-Ax.*` | 256 MB | **getestet** |
| DNS-320LW rev A (A2) | `ShareOS-<ver>-DNS-320L-rev-Ax.*` | 256 MB | **getestet** (0.2.0-beta.20) – die weiße DNS-320L: gleiche Platine und gleiches Flash-Layout, nimmt die Dateien der DNS-320L |
| DNS-320 rev B | `ShareOS-<ver>-DNS-320-rev-Bx.*` | 128 MB | gebaut, **Tester gesucht** |
| DNS-325 rev A | `ShareOS-<ver>-DNS-325-rev-Ax.*` | 256 MB | **teilweise getestet** (rev A1, siehe unten), weitere Tester gesucht |
| DNS-320 rev A | `ShareOS-<ver>-DNS-320-rev-Ax.*` | 128 MB | **teilweise getestet** (rev A1 mit 0.3.0-beta.9: installiert, Weboberfläche; Temperatur und Lüftersteuerung mit der Korrektur aus 0.3.0-beta.11, [#163](https://github.com/UniqueDroid/ShareOS/issues/163)), weitere Tester gesucht – bis 0.2.0-beta.16 startet sie nach dem Flashen immer wieder neu (Adresse des Initramfs, [#96](https://github.com/UniqueDroid/ShareOS/issues/96)); 0.2.0-beta.17 oder neuer nehmen |
| DNR-322L rev A | `ShareOS-<ver>-DNR-322L-rev-Ax-devtest.*` | 256 MB | **Devtest-Image** (root / shareos, Geräteinfo, siehe unten) aus dem Build des Pull Requests, **nicht auf Hardware probiert** ([#180](https://github.com/UniqueDroid/ShareOS/issues/180)) – die Platine des DNS-320 rev A als Videorekorder; Systempartition 70 MB, die NUUO-Partition bleibt unberührt. Vorderseite (D-Link-Handbuch): Ein/Aus-Taste, Power- und Festplatten-LEDs und ein USB-Anschluss für eine USV – **keine USB-Taste** – sobald es freigegeben ist, wird eine neue Box mit einem kurzen Druck (unter 5 s) auf die Reset-Taste hinten übernommen; das Devtest-Image braucht kein Übernehmen. Eine USB-LED gibt es nicht: Bei der Erstinstallation und im Rettungsmodus blinkt die **Power-LED** (schnell beim Installieren, langsam im Rettungsmodus). Es gibt eine zweite Version, den DNR-322L **rev B** (Gehäuse wie ein DNS-320L, vorne eine Lupen-Taste). Seine Platine ist noch nicht bekannt – vermutlich die des DNS-320L. Dieser Build ist nur für rev A (die Revision steht auf dem Aufkleber unten): **nicht auf einen rev B flashen**. Ein Boot-Log eines rev B (serielle Konsole oder `dmesg` unter Alt-F) würde zeigen, was er braucht. Ein erster Test braucht eine serielle Konsole in Reichweite (siehe unten) |
| DNS-1200-05 Rev. A | `ShareOS-<ver>-DNS-1200-05-rev-Ax.*` | 1 GB | **teilweise getestet** (Rev. A1 mit 0.3.0-beta.20: Installation über D-Links Weboberfläche, Beanspruchen, Einstellungen und SSH über Neustarts, USB, Tasten und Ausschalten, Rückweg zu D-Link). Das Update aus ShareOS in die andere Bank ist auf einer Box noch nicht ausprobiert – es entfernt D-Links Firmware. Siehe [unten](#cavium-octeon-d-link-dns-1200-05) |
| DNS-323 Rev. B1 | `ShareOS-<ver>-DNS-323-Lite.*` – noch nicht in den Releases (Artefakt `lite-dns323` des Builds) | 64 MB | **ShareOS Lite, in Entwicklung**: läuft auf einer Rev. B1 von ihrer Platte, über D-Links Weboberfläche installiert und einmal aus ShareOS aktualisiert. Siehe [unten](#shareos-lite-d-link-dns-323) |
| DNS-327L | – | 512 MB | geplant (eigener Kernel und eigenes Flash-Layout) |

Nicht unterstützt: DNS-321, DNS-343 (64 MB RAM, 8 MB Flash – ShareOS Lite wird nur für die DNS-323 gebaut).

## DNS-325 rev A1: was geprüft wurde

Erster Test auf echter Hardware mit serieller Konsole (0.2.0-beta.7 und ein
Build der Korrektur für 0.2.0-beta.9).

- **Funktioniert:** Start aus dem Flash (ab 0.2.0-beta.9; die `.bin` von
  beta.7 startet in einer Schleife neu, siehe [Changelog](../CHANGELOG.md)),
  Modell und RAM (256 MB), 1-Gbit/s-Ethernet, Temperatursensor, Uhr, USB, die
  6 Flash-Partitionen, die LEDs, die Lüfterstufen (leise, ausgewogen, kühl),
  die Tasten (Ein/Aus, Reset, USB; ab 0.2.0-beta.10 – vorher fand
  `shareos-buttons` auf dieser Box kein Eingabegerät), Einschalten nach einem
  Stromausfall, ein Update über System → Firmware.
- **Noch nicht geprüft:** eine vollständige Erstinstallation von einer frisch
  geflashten `.bin` mit dem korrigierten Abbild.
- Ein DNS-325, auf dem schon das beta.7-Abbild läuft und in einer Schleife
  neu startet, braucht zur Rettung eine serielle Konsole (die alte
  Initramfs liegt in seinem Flash).

## Unterschiede der Modelle

| | DNS-320L / 320 rev B | DNS-325 | DNS-320 rev A |
|---|---|---|---|
| Lüfter, Temperatur | Weltrend-MCU an ttyS1 (`dns320l-daemon`) | `gpio-fan`, Sensor `lm75` (Kernel) | `gpio-fan`; Temperatur von der MCU an ttyS1 |
| Ein/Aus-Taster | GPIO 29, abgefragt | gpio-keys | gpio-keys |
| Ausschalten, Einschalten nach Stromausfall | MCU | `gpio-poweroff`, GPIO 37 | `gpio-poweroff`, GPIO 37 |
| Uhr (RTC) | MCU | Kernel (`/dev/rtc0`) | Kernel |
| LEDs | `dns320l:*` | `dns325:*` | `dns320:*` |
| D-Link-Signatur | `DNS320L` / `DNS320B` | `DNS-325` | `DNS323D1` |

Der DNR-322L rev A ist in jeder Zeile der DNS-320 rev A; seine Signatur ist
`DNR-322`, und sein Flash ist anders aufgeteilt (`image` 70 MB, dann
`nuuo package` 30 MB, `mini firmware`, `config`, `my-dlink` dort, wo sie der
DNS-320L hat).

**Ein Modell, das noch niemand gestartet hat:** Startet der Kernel, findet
aber sein Initramfs nicht (die Adresse, an die der Original-U-Boot es kopiert,
letzte Spalte von `MODELS` in `post-image.sh`), bleibt er mit einer Panic
stehen und startet in einer Schleife neu – U-Boot weicht nur dann auf das
D-Link-Rettungssystem aus, wenn das Kernel-*Image* beschädigt ist, nicht wenn
der Kernel später scheitert. So eine Schleife beendet man über eine serielle
Konsole (aus dem RAM starten, neu flashen). Der erste Test eines Modells
braucht deshalb eine serielle Konsole in Reichweite; so wurden der DNS-325 und
der DNS-320 rev A geklärt ([#96](https://github.com/UniqueDroid/ShareOS/issues/96)).
Was dort schiefgeht, ist inzwischen bekannt: Der entpackte ShareOS-Kernel ist
9,3 MB groß und reicht von 0x8000 bis über 0x800000 – die Adresse, an die
Alt-F sein Initramfs legt (dessen Kernel endet bei 0x4d9200). U-Boot der
3.4er-Reihe (DNS-325, DNS-320 rev A, DNR-322L) kopiert das Initramfs an die
Adresse in dessen Kopf, mit 0x800000 also mitten in den Kernel; diese Modelle
bekommen 0x1000000. Der Start aus dem RAM über TFTP geht denselben Weg wie
der Start vom Flash und prüft die Adresse, ohne etwas zu schreiben.

Ein Kernel für alle: post-image hängt den Device-Tree des Modells an den
Kernel (das Original-U-Boot übergibt keinen) und schreibt eine `.bin` mit der
Signatur des Modells. Initramfs und System sind gleich; die Box erkennt ihr
Modell beim Start am Device-Tree (`shareos-boardinfo`).

## Für Tester

**Du brauchst:** eine der Boxen oben mit Alt-F oder der D-Link-Firmware,
einen USB-Stick (FAT32/exFAT/ext4), ein Netzwerk mit DHCP. Kein Löten, keine
serielle Konsole.

1. Aus dem [neuesten Release](https://github.com/UniqueDroid/ShareOS/releases)
   die beiden Dateien mit **dem Namen deines Modells** laden:
   `ShareOS-<ver>-<Modell>.bin` und `ShareOS-<ver>-<Modell>.sysupgrade.tar`.
2. Die `.sysupgrade.tar` auf den USB-Stick kopieren und einstecken.
3. Die `.bin` auf der Firmware-Seite von Alt-F oder der D-Link-Oberfläche
   flashen (Dateien für ein anderes Modell lehnt die Box ab).
4. Die Box startet neu, installiert das System vom Stick (USB-LED blinkt
   schnell, einige Minuten) und startet noch einmal – jetzt mit ShareOS:
   `http://<IP-der-Box>/` öffnen, die **USB-Taste** vorne an der Box drücken
   (oder kurz die Reset-Taste, unter 5 s) und das Passwort für **root** festlegen (vor 0.3.0-beta.2: Passwort
   **shareos**).
5. Bitte prüfen und melden (GitHub-Issue, Titel „Test <Modell>“):
   - System → Über: Gerät und Firmware-Name richtig?
   - Übersicht: Temperatur angezeigt? Lüfter hörbar bei den Voreinstellungen
     unter System → Energie & Reset (leise / ausgewogen / kühl)?
   - Ein/Aus-Taster: Box fährt herunter und schaltet sich ganz aus?
   - Reset-Taste 5–10 s: Zugangs-Reset (USB-LED blinkt langsam, solange gedrückt)
   - USB-Taste: USB-Laufwerke werden sicher entfernt
   - LEDs: Status- und Platten-LEDs (System → Energie & Reset)
   - Nach einem Stromausfall: startet die Box von selbst?
   - System → Zeit: richtig nach einem Neustart ohne Netzwerk?
   - Speicher: Laufwerk anlegen, Freigabe, Dateien vom Rechner kopieren
   - Freier Speicher nach dem Start (System → Terminal: `free`), vor allem auf
     den 128-MB-Boxen
   - Hardware-Bericht: System → Terminal → `shareos-check`,
     `/tmp/shareos-check.txt` anhängen

**Der Weg zurück** bleibt immer offen: System → Firmware →
*Firmware-Datei installieren* mit der Alt-F-`.bin` (siehe
[UMSTIEG.md](UMSTIEG.md)). Startet die Box nicht in ShareOS, startet U-Boot
das D-Link-Rettungssystem („mini firmware“), über das Alt-F geflasht werden
kann. Die Daten auf den Platten werden nie angefasst.

## Ein Modell hinzufügen

1. Device-Tree: im Kernel (`BR2_LINUX_KERNEL_INTREE_DTS_NAME`) oder in
   `board/dlink/dns320l/dts/` (`BR2_LINUX_KERNEL_CUSTOM_DTS_PATH`).
2. Eine Zeile in `MODELS` von `board/dlink/dns320l/post-image.sh`
   (Firmware-Name, Device-Tree, D-Link-Signatur aus `legacy/alt-f/mkfw.sh`).
3. Ein Fall in `board_detect` von `board.sh` (Modelltext, LEDs, Steuerung,
   Tasten) und in `tests/test-boards.sh`.

### Devtest-Image: das erste Image für ein neues Modell

Ein Modell, das hinzukommt, wird bis zum Test als **Devtest-Image** gebaut:
Status `devtest` in seiner `MODELS`-Zeile (Dateien
`ShareOS-<version>-<name>-devtest.bin` / `.sysupgrade.tar`) und
`BOARD_DEVTEST=1` in seinem Fall von `board.sh`. Seine Tester bekommen die
Dateien aus einem Build (Actions → Artefakt `devtest-dns320l`, für die
OCTEON-Boxen `devtest-octeon`), nie aus einem Release: Der Build hält sie aus dem
Artefakt `shareos-dns320l` heraus, das der Release-Job nimmt, und der
Release-Job lehnt Devtest-Dateien zusätzlich ab. So ein Modell kann deshalb
schon vor dem Test nach `main`.

Auf so einer Box:

- root behält das Passwort **shareos** – kein Beanspruchen per Taste (die
  Tasten eines neuen Modells sind noch nicht bekannt). Weboberfläche und SSH:
  `root` / `shareos`. Nur im eigenen Netz benutzen.
- Übersicht und Nachrichten sagen, dass es ein Testimage ist, und verlinken die
  **Geräteinfo**: `http://<box>/deviceinfo` (für Admins auch auf jedem anderen
  Modell offen). Sie sammelt, was zum Hinzufügen des Modells gebraucht wird –
  Flash-Partitionen, CPU, Speicher, Device-Tree, LEDs, Sensoren, Tasten
  (Eingabegeräte), GPIOs, serielle Schnittstellen, I2C, USB, Netzwerk, die
  U-Boot-Umgebung (aus dem Flash gelesen, nie geschrieben) und das
  Kernel-Protokoll – und bietet sie als Textdatei an. MAC-Adressen und
  Seriennummern sind maskiert, solange *Show MAC addresses and serial numbers*
  nicht angehakt ist: die maskierte Datei ans Issue des Modells hängen.
- Im Rettungssystem (SSH nach einem TFTP- oder Rescue-Start) derselbe Bericht:
  `shareos-deviceinfo > /tmp/info.txt`, dann mit `scp` kopieren
  (`--full`: ohne Maskierung).

Wenn das Modell läuft: Status `release`, `BOARD_DEVTEST=0`, und es kommt mit
dem normalen Beanspruchen ins nächste Release.

## Cavium OCTEON: D-Link DNS-1200-05

Eine zweite Plattform neben den Kirkwood-Boxen: `make octeon`
(`configs/shareos_octeon_defconfig`, `board/dlink/octeon/`). Über D-Links
eigene Weboberfläche installiert, läuft sie wie D-Links Firmware aus dem
Flash: Kernel, vier Kerne, 1 GB, beide SATA-Controller mit allen fünf
Schächten, der erste LAN-Port, USB, die Sensoren, das Display, der Lüfter, die
Tasten und alle Dienste; ihre Einstellungen bleiben über einen Neustart
erhalten, und sie aktualisiert sich aus den Releases.
`board/dlink/octeon/patches/linux/` enthält, was der Kernel für diese Box
braucht: ihre Verdrahtung und einen Treiber für ihren Flash.

> **Vor dem ersten Update aus ShareOS lesen.** Die Box hat zwei Bänke. Die
> Installation über D-Links Weboberfläche legt ShareOS in eine davon und
> behält D-Links Firmware in der anderen: Bis dahin holt `shareos-bank switch`
> (siehe unten) D-Link zurück. **Das erste Update aus ShareOS schreibt die
> andere Bank – D-Links Firmware ist danach nicht mehr im Flash.** Zurück geht
> es dann nur noch mit D-Links Firmware-Datei über die Konsole. Spätere
> ShareOS-Updates wechseln zwischen zwei ShareOS-Versionen, wie D-Links eigene
> Updates.

| | |
|---|---|
| CPU | Cavium OCTEON Plus CN5230, 4 Kerne, MIPS64 Big Endian, keine FPU |
| RAM | 1 GB (ein DDR2-DIMM) |
| Platten | 5 Schächte: 2× SiI3132 an PCIe (`sata_sil24`), ein Port über einen SiI5723 |
| Netzwerk | 2× Gigabit (Marvell 88E1112, SGMII) |
| Flash | NAND 256 MiB (ST/Numonyx, 2-KiB-Seiten) mit zwei Bänken der D-Link-Firmware; gelesen mit einem eigenen Treiber von ShareOS, Mainline-Linux hat keinen |
| Mikrocontroller | an ttyS1: OLED-Display, Lüfter, Tasten und Ausschalten steuert ShareOS; Uhr und Zeitplan noch nicht |
| Serielle Konsole | Stiftleiste JP3, 115200 8N1, 3,3 V |
| Revision | H/W Ver A1 (P/N ENS120005M…A1G), auf dem Typenschild unten |
| MAC-Adressen | zwei aufeinanderfolgende (eth0, eth1) auf dem kleinen Aufkleber unter dem Typenschild; D-Link speichert sie in seinen Einstellungen im Flash |

![Typenschild der DNS-1200-05 (Seriennummer und MAC-Adressen unkenntlich gemacht)](images/hw-dns1200-label.jpg)

**So startet sie.** Das U-Boot 1.1.1 der Box (Cavium-SDK) liest den Kernel aus
dem Flash (eine Datei in einem JFFS2 oder eine rohe Partition mit `nand read`)
und startet ihn mit `bootoctlinux`; aus dem Netzwerk, von USB oder über die
serielle Leitung kann es nicht laden. Strg+C direkt nach
`NAND:  256 MiB` hält es am Prompt `Octeon ebh5200#` an. Es übergibt keinen
Device-Tree: Der Bootloader meldet den Board-Typ EBH5200 (Caviums
Referenzboard), der Kernel nimmt dafür seinen eingebauten Device-Tree, und
`board.sh` erkennt die Box an diesem `system type` in `/proc/cpuinfo`. Der
Kernel-Patch dieser Plattform korrigiert, was vom Referenzboard abweicht: PHYs
(Marvell 88E1112) an den MDIO-Adressen 8 und 9, keine vertauschten
PCIe-Reset-Leitungen und kein Lane-Swap an PCIe-Port 1 (wie in D-Links eigenem
Kernel; das Verhalten des Referenzboards kommt mit `octeon_pcie_swapped_reset`
in der Kommandozeile zurück) und den 24-MHz-Referenztakt des USB-Blocks (aus
D-Links SDK für diese Box; mit den 48 MHz des Referenzboards kam kein
USB-Gerät hoch: „device descriptor read/64, error -71“).

**Der Start der Box selbst** (der fest eingebaute Startbefehl ihres U-Boot,
ohne Strg+C) lädt `uImage` aus dem JFFS2 der aktiven Bank nach 0x20000000 und
`uRamdisk` dahinter nach 0x20e00000 und übergibt `mem=1024`. Caviums
Bootloader meint damit Megabyte; Mainline-Linux liest eine Zahl ohne Endung
als Byte. Kernel-Patch 0003 nimmt eine bloße Zahl unter 1 MiB vom Bootloader
als Megabyte, wie die Kernel aus Caviums SDK (`tests/test-octeon-mem.sh`).
Weil die Ramdisk 14 MiB hinter dem Kernel liegt, muss ein so gestarteter
Kernel unter 14 MiB bleiben (D-Links eigener hat 13,1 MiB).

**Wie ShareOS dort startet.** Wie D-Links Firmware: Der Kernel ist klein, das
System ist ein squashfs in der Rohpartition einer Bank (`app1` oder `app2`, je
80 MiB). Ein kleines Initramfs im Kernel (`board/dlink/octeon/initramfs/init`)
sucht in beiden Bänken das System desselben Builds (die Datei
`/etc/shareos-build-id`, eine zufällige Kennung pro Build in beiden), hängt es
über den NAND-Treiber (dafür fest im Kernel) nur lesbar ein, legt die
Einstellungen darüber und startet dessen `/sbin/init` – das System unter
`/rom`, die beschreibbare Schicht unter `/overlay`. Ein System eines anderen
Builds, auch D-Links, wird nie
gestartet; ohne passendes startet die Box nach zehn Sekunden neu
(`tests/test-octeon-init.sh`). Der Build bricht ab, wenn der Kernel nicht in
D-Links Start passt.

**Die Einstellungen** liegen in `cfg2` – der Partition, die D-Links Firmware
leer lässt – als JFFS2-Dateisystem, das sich beide Bänke teilen; ein Update
behält sie also. Diesen einen Bereich schreibt der Flash-Treiber jederzeit
(Device-Tree: `shareos,always-writable`), alles andere nur, solange sein
Parameter `writes` gesetzt ist – außer einer Defekt-Markierung: Ohne `writes`
schreibt der Treiber nie eine, denn sie bleibt für immer, und jeder spätere
Start, auch der von D-Link, sähe den Block als defekt. Vor jedem Schreiben
setzt der Treiber eine Schreibbarriere (`wmb()`, SYNCW): OCTEON hält
Schreibzugriffe in seinem Schreibpuffer, und ohne sie schrieb die DMA-Einheit,
was vorher im Puffer stand – beim ersten Boxtest wurden so alle 80 Blöcke von
`cfg2` „defekt“ (`e0` aus einer Statusabfrage in den ersten Ersatzbytes). Das
Initramfs nimmt
`cfg2` nur, wenn dort kein Block als defekt markiert ist, jeder
Löschblock gelöscht oder JFFS2 ist und das JFFS2 leer ist oder ShareOS gehört
(`.shareos-settings`); alles andere wird nie beschrieben, und die
Einstellungen bleiben mit einer Warnung im RAM. Eine neue
Einstellungsschicht (erster Start, Werksreset) lässt die Box wie die anderen
auf das Beanspruchen warten.
`cfg2` ist die obere Schicht des Overlays, und JFFS2 setzt ihr Grenzen: Es
hat erweiterte Attribute (`CONFIG_JFFS2_FS_XATTR`), aber kein
`RENAME_EXCHANGE` und kein `RENAME_WHITEOUT`. Das Overlay kann deshalb weder
ein Verzeichnis anlegen, wo im System etwas gelöscht wurde, noch ein
Verzeichnis des Systems entfernen, in dem noch Dateien liegen – beides
scheitert mit „Invalid argument“. Dateien betrifft das nicht. Deshalb ist
`/etc/dropbear` im System ein Verzeichnis (Buildroots Verknüpfung nach
`/var/run` müsste sonst ersetzt werden), und das Initramfs entfernt den Rest,
den ein früherer Build dort hinterlassen hat.

**Die Dateien** eines Releases heißen `ShareOS-<version>-DNS-1200-05-rev-Ax.*`:
`.bin` für die erste Installation über D-Links Weboberfläche und
`.sysupgrade.tar` für Updates aus ShareOS (beide signiert). Das Artefakt
`console-octeon` eines Builds enthält die Dateien für einen Test von der
Konsole: `.uImage` (der Kernel in der Verpackung, die D-Links eigener Start
benutzt), `.elf` (dasselbe ohne Verpackung), `.squashfs` (das System),
`.uRamdisk` (ein leeres Initramfs in der Ramdisk-Verpackung: `bootoctlinux`
verlangt eines) und `.app1.img` – das squashfs und dahinter am nächsten
Löschblock das uImage, in einem Zug nach `app1` geschrieben – mit den Werten
für U-Boot (`nand read`, `crc32`) in `.app1.txt`.

**Die Firmware-Datei** (`.bin`, `board/dlink/octeon/mk-fwbin.py`) ist für die
eigene Weboberfläche der Box (*Management → Firmware Upgrade*) und aufgebaut wie
D-Links Firmware-Dateien: ein Kopf von 0xa4 Byte (die Kennung `DNS-357-U`,
Offset, Länge und Prüfsumme jedes Teils – das XOR seiner ganzen
Little-Endian-32-Bit-Wörter – und der Versionstext), dahinter der Kernel
(uImage), die Ramdisk (uRamdisk) und das System (squashfs). D-Links Updater
schreibt die beiden Dateien ins JFFS2 und das squashfs in die Rohpartition der
Bank, die **nicht** läuft, und lässt diese Bank einmal starten; ohne Bestätigung
geht die Box von selbst zur anderen Bank zurück. Die Datei von ShareOS hat keinen
Bootloader (Länge 0 und keine Version: der Updater schreibt U-Boot nur, wenn die
Version abweicht), keine Mikrocontroller-Firmware (Länge 0, Schalter bei 0x78
aus) und kein Skript. `tests/test-octeon-fwbin.sh` liest sie, wie der Updater es
tut; mit `DLINK_BIN=<Datei>` prüft es D-Links eigene Dateien mit demselben Leser.

**Installation über D-Links Weboberfläche** (am 5. und 6. Dezember 2026 auf
einer Box ausprobiert): in D-Links Weboberfläche
*ShareCenter Pro* unter *System Management → Firmware Upgrade* die `.bin` bei
*File Path* auswählen und *Apply* klicken. D-Link prüft und schreibt sie und
zeigt dann „Firmware update successful. Please wait for the ShareCenter Pro
1200 to complete the reboot process before login.“ und „The ShareCenter Pro
1200 is restarting“ mit einem Countdown von etwa 100 Sekunden: **Die Box
startet von selbst neu**, direkt in ShareOS (Probestart der eben geschriebenen
Bank). ShareOS ist dann unter derselben Adresse erreichbar; sein SSH-Schlüssel
ist ein anderer als der von D-Link. Solange ShareOS diesen Start nicht
bestätigt, geht der nächste Neustart zurück zu D-Link. Ein neues ShareOS hat
kein Passwort: einen USB-Stick einstecken oder abziehen (ab 90 Sekunden nach
dem Start) oder die Reset-Taste 6–7 Sekunden halten, bis das Display „Reboot
System“ zeigt; dann lässt die Weboberfläche 2 Minuten lang das root-Passwort
wählen.

**Updates aus ShareOS** (die Firmware-Seite der Weboberfläche oder
`shareos-update`) nehmen die `.sysupgrade.tar`: `kernel.jffs2` – die
Kernel-Partition einer Bank so, wie D-Links Bootloader sie liest (JFFS2, Big
Endian, `uImage` und `uRamdisk` unkomprimiert;
`board/dlink/octeon/mk-sysupgrade.sh`) – und `rootfs.squashfs`. Der Updater
schreibt die Bank, die nicht läuft: jede Partition ganz gelöscht (kein Knoten
eines früheren Kernels bleibt neben dem neuen), geschrieben und
zurückgelesen, mit `writes` des Treibers nur dafür. Dann lässt
`shareos-bank trial` diese Bank einmal starten (ihr Zustand 3, der der
laufenden 1, wie bei D-Links eigenem Update). Das neue System bestätigt sich
selbst, wenn es läuft; sonst geht der Start danach zur Bank zurück, die vorher
lief. Die Firmware-Seite zeigt das Ergebnis nach dem Neustart
(`/overlay/upgrade-result`). Solange der laufende Start noch nicht bestätigt
ist, lehnt der Updater ab – dann ist die andere Bank der Weg zurück
(`tests/test-update-bank.sh`, `tests/test-octeon-sysupgrade.sh`).

**Welche Bank startet**, steht in den ersten Bytes von `imagecfg`: der Zustand
von Bank 1 und Bank 2 (0 Standby, 1 Start, 2 Kernel-Prüfung, 3 Verifying),
dahinter die Version des Bootloaders (`012.0`: Bank 2 startet). Ein Update
schreibt die Bank, die nicht läuft, und setzt sie auf 3; U-Boot startet sie
einmal und setzt sie auf 2; bestätigt das System seinen Start nicht, geht der
nächste Start zur anderen Bank zurück. D-Link bestätigt sofort. ShareOS
bestätigt erst, wenn Netzwerk und Weboberfläche eine Minute laufen
(`shareos-bank`, Startskript `S98bank`) – ein ShareOS, das nicht hochkommt,
fällt auf das System zurück, das vorher lief. Es bestätigt nur die Bank, aus
der das System kam (`/overlay/shareos-bank`, vom Initramfs geschrieben), und
ändert nur die zwei Zustands-Bytes des einen Blocks; der Flash-Treiber darf nur
für diesen Moment schreiben. Es schreibt nur in einen Block, der gelöscht
zurückgelesen wird (`flash_erase` meldet Erfolg, auch wenn der Treiber
abgelehnt hat); ein Signal (ein Neustart) unterbricht Löschen, Schreiben und
Zurücklesen nicht, und es schreibt immer nur ein `shareos-bank` (eine
Sperre). Als Netzwerk zählt eine globale IPv4-Adresse an irgendeinem Port.
`shareos-bank switch` lässt ab dem nächsten Start die andere Bank starten –
zurück zu D-Link oder zum vorherigen ShareOS –, aber nur, wenn diese Bank einen
Kernel in ihrem JFFS2 und ein squashfs in ihrer `app`-Partition hat
(`shareos-bank status` nennt, was darin liegt: `dlink` oder `shareos`, das
laufende Image und das, das als Nächstes startet). Ein zweites `switch` vor dem
Neustart ändert nichts. `tests/test-octeon-bank.sh` prüft es mit einer Datei
als `imagecfg`, mit den busybox-Werkzeugen, wenn der Host busybox hat (wie auf
der Box). Auf einer Box ausprobiert: die Installation über D-Links
Weboberfläche, die Bestätigung (`212.0` → `102.0`), der Neustart in
ShareOS, `switch` zurück zu D-Link (`102.0` → `012.0`, ein zweites `switch`
ändert nichts) und D-Link, das Bank 2 wieder startet und bestätigt.

**D-Links Firmware-Dateien** für die Box (alle Versionen) liegen auf D-Links
Server: <https://ftp.dlink.ru/pub/NAS/>.

**Schächte:** 1 und 2 sind `ata1`/`ata2` (erster SiI3132), 3 ist `ata3`
(zweiter SiI3132), 4 und 5 sind `ata4.01`/`ata4.00` hinter dem
Port-Multiplier SiI5723; Hotplug funktioniert in allen fünf.

**Der Mikrocontroller** (Display, Uhr, Lüfter, Tasten, Ausschalten) hängt an
`/dev/ttyS1` mit 19200 8N1; seine Rahmen beginnen mit `0xFA` und enden mit
`0xFB`. `dns1200-mcu` spricht mit ihm: `ready` (beendet den
„Welcome“-Bildschirm, wie D-Link am Ende jedes Starts), `version`, `time`
(seine Uhr läuft in UTC), `name <Text>` und `ip <1|2> <Adresse>` fürs Display,
`fan off|half|full`, `listen` (alles, was er schickt), `watch` (die Tasten, eine
pro Zeile), `off` und `restart` (die Box 30 Sekunden später aus- bzw. aus-
und wieder einschalten – am Ende eines Herunterfahrens, wie bei D-Link). Ein
Tasten-Rahmen, der kommt, während ein anderer Befehl auf seine Antwort wartet,
wird für `watch` aufbewahrt (`/tmp/dns1200-mcu.events`) statt verloren zu gehen.

**Tasten und Ausschalten** (`shareos-buttons` liest `dns1200-mcu watch`): Ein
kurzer Druck und die Display-Taste bleiben beim Mikrocontroller (die
Display-Taste schaltet seine Seiten um). Er meldet nur eine Taste, die etwa 5
Sekunden gehalten wird – `fa 21` für die Ein/Aus-Taste, `fa 22` für die
Reset-Taste, auf der Box gesehen –, zeigt „Shutdown System“ oder „Reboot
System“ und wartet dann, bis das System die Box über ihn ausschaltet oder neu
startet; ein Neustart nur der CPU ließe diesen Text auf dem Display stehen.
Die Ein/Aus-Taste halten fährt also herunter und schaltet aus. Die
Reset-Taste halten öffnet auf einer neuen Box sofort das Fenster zum
Beanspruchen – ohne Neustart davor, also auch mit Einstellungen im RAM –, und
der nächste Neustart läuft über den Mikrocontroller
(`/tmp/.mcu-restart-pending`, `/sbin/reboot`); auf einer beanspruchten Box
ist sie der Zugangs-Reset (Netzwerk, root-Passwort, Zertifikat), danach ein
Neustart über den Mikrocontroller. Nicht,
während Firmware geschrieben wird. Ein Werksreset geht über die
Weboberfläche. Am Ende des Herunterfahrens schickt S05board DeviceShutdown
oder MCUReset mit D-Links 30 Sekunden.

**Lüfterregelung** (*System → Hardware*) wie bei D-Link: `shareos-board`
meldet die beiden Sensoren an I²C-Bus 1 an (ein G751 an 0x49 für die Luft, ein
W83L771 an 0x4c für die CPU-Diode) und schaltet den Lüfter über den
Mikrocontroller. Die Voreinstellungen dieser Box richten sich nach der
Lufttemperatur; *Balanced* ist D-Links Kurve – aus unter 33 °C, halb ab 35,
voll ab 39, zurück auf halb bei 36. Die CPU-Diode ist nur eine Notbremse: ab 92 °C halbe Drehzahl (bis unter 85 °C),
ab 97 °C volle (zurück auf halb unter 92 °C). Im Leerlauf pendelt sie sich bei
stehendem Lüfter bei etwa 87–88 °C ein (40 Minuten gemessen bei 26 °C Luft), und
auch D-Links Firmware lässt den Lüfter dort aus; eine niedrigere Notbremse ließ
den Lüfter alle paar Minuten anlaufen. Das Protokoll nennt bei jedem Wechsel die
CPU-Temperatur. Ab 70 °C löst der W83L771 seinen Alarm aus, und dann lässt
der Mikrocontroller den Lüfter nur noch in Stößen laufen. Kein
Messwert heißt volle Drehzahl. Beim Start meldet S05board dem Mikrocontroller, dass das System läuft
(das beendet seinen „Welcome“-Bildschirm); `shareos-board` hält Hostname und
Adresse jedes LAN-Ports auf dem Display aktuell.

**Der Flash** hängt am Boot-Bus der CPU hinter einem Controller, für den
Mainline-Linux keinen Treiber hat. ShareOS bringt einen eigenen mit
(`octeon_ndf`, Kernel-Patch 0002): Er übersetzt die NAND-Operationen des
Kernels in die Programme dieses Controllers, mit den Befehlswörtern und
Zeiten aus Caviums SDK (`tests/test-octeon-ndf.sh` vergleicht sie). Auf der Box
liest er den Flash Byte für Byte wie D-Links Kernel (vier Partitionen mit einer
Sicherung verglichen, keine ECC-Fehler). **Programmieren und löschen kann er
nur, solange sein Parameter `writes` gesetzt ist**
(`/sys/module/octeon_ndf/parameters/writes`, bei jedem Start aus): Seite
programmieren und Block löschen folgen Caviums `cvmx_nand_page_write()` und
`cvmx_nand_block_erase()`, Seite und Ersatzbereich in einem Programm.
`shareos-bank` setzt ihn zum Bestätigen eines Starts, `shareos-update` zum
Schreiben einer Bank; `cfg2` (die Einstellungen) wird ohne ihn geschrieben.
Bootloader (`u-boot`), D-Links
Einstellungen (`cfg1`) und seine Protokolle (`other`) sind in jedem Fall
schreibgeschützte Partitionen.

Die neun Partitionen sind die von D-Link, in D-Links Reihenfolge (`mtd0` bis
`mtd8`): `u-boot`, `imagecfg`, `kernel1-initrd1`, `cfg1`, `app1`,
`kernel2-initrd2`, `cfg2`, `app2`, `other`. Die Fehlerkorrektur ist der
Software-Hamming-Code des Kernels, wie in D-Links Kernel. Die ersten vier
Blöcke erscheinen als defekt, dort wie hier: Sie enthalten den Bootcode mit der
eigenen Fehlerkorrektur der CPU.

**Die MAC-Adressen** der beiden Ports stehen nicht im Bootloader (der kennt nur
einen Platzhalter, der auf jeder Box gleich ist), sondern in D-Links
Einstellungen: zwei Textdateien im JFFS2-Dateisystem von `cfg1`. Beim Start
hängt `shareos-mac-dlink` diese Partition nur lesend ein, liest diese zwei
Dateien – sonst nichts – und setzt die Adressen, bevor das Netzwerk startet;
ohne die zweite Datei bekommt der zweite Port die nächste Adresse.

**Noch nicht da:** Volumes und Fehler auf dem Display, der fünfte Schacht auf
dem Display (0.3.0-beta.22 zeigt die Schächte 1–4), die Uhr als Dienst, LEDs
und Plattenstrom (D-Links eigener GPIO-Treiber), der zweite LAN-Port (das
Display zeigt seine Adresse, ShareOS richtet ihn noch nicht ein). Ausschalten,
Schreiben in den Flash, Einstellungen, die einen Neustart überleben, und
Updates kamen mit 0.3.0-beta.20.

**System-Apps** (0.3.0-beta.21): Das Release enthält sie für MIPS64 gebaut
(`<id>-<version>.mips64.sapp`); noch nicht da sind *Printer* (braucht cgo),
*autobrr* und *Syncthing* (ihr SQLite gibt es nicht für MIPS64 Big Endian) –
der Store bietet sie nicht an, auch keine Web-Apps, die sie brauchen. Sie
kommen immer aufs Apps-Laufwerk, auch die Web-Apps
(`.shareos/www-apps`, über `/www-apps` eingehängt): Im Flash liegen nur die
Einstellungen (`cfg2`, 10 MiB). Ohne Apps-Laufwerk lehnt die Box ihre
Installation ab. Auf einer rev A1 geprüft: *Cloud* und System-Apps wie nano
installiert und laufen.

**Regeln für diese Box:** nie `saveenv` oder `eraseenv` im U-Boot (seine
Umgebung wurde nie gespeichert), die Firmware des Mikrocontrollers wird nie neu
geschrieben, und die laufende D-Link-Firmware bleibt in ihrer Bank.

## ShareOS Lite: D-Link DNS-323

Die DNS-323 hat 64 MB RAM und 8 MB NOR-Flash – zu wenig für das System im
Flash. **ShareOS Lite** hält dort nur den Kernel und ein kleines Startsystem
(1,4 MB und 4,3 MB). Das System selbst ist das des DNS-320L-Builds und liegt
auf einem gewöhnlichen Laufwerk, im Ordner `<Laufwerk>/.shareos/lite`.

- **Noch kein System auf einer Platte:** Das Startsystem holt das Paket in den
  RAM – von einem USB-Stick oder einer Platte
  (`ShareOS-<ver>-DNS-323-Lite.sysupgrade.tar`) oder signiert aus den
  GitHub-Releases – und startet ShareOS von dort („live“: nichts bleibt
  erhalten). Ein ext4-Laufwerk unter *Storage* anzulegen installiert System
  und Einstellungen darauf; nach einem Neustart läuft die Box von der Platte.
- **Zwei Plätze (`a`, `b`):** Ein Update kommt auf den anderen Platz und wird
  einmal gestartet. Kommt es nicht hoch und bestätigt sich, geht der nächste
  Start auf den Platz davor zurück.
- **Kernel und Startsystem** liegen einmal im Flash, ohne Rückfall. Ein Update
  schreibt sie nur, wenn sie sich unterscheiden, liest sie zurück und
  vergleicht. Eine Box mit beschädigtem Flash braucht eine serielle Konsole
  (siehe [`board/dlink/dns323`](../board/dlink/dns323/README.md)).
- **Swap** auf der Platte gehört dazu (die Einrichtung legt 1 GB an); mit
  64 MB RAM rechnet das System damit.
- Die Platte mit dem System lässt sich aus dem laufenden System nicht löschen;
  ohne sie startet die Box wieder live – die Datenlaufwerke bleiben unberührt.
- Nie `saveenv` in U-Boot: Die Box läuft mit der eingebauten Umgebung.

### Installation auf einer DNS-323

Einen USB-Stick (FAT, exFAT oder ext4) mit
`ShareOS-<ver>-DNS-323-Lite.sysupgrade.tar` bereithalten – solange kein Release
die Lite-Dateien enthält, kann die Box sie nicht von GitHub holen.

1. **Zuerst die Daten auf den Platten sichern**, wenn die Platte ShareOS
   aufnehmen soll: Das System braucht ein Laufwerk mit ext4, und das Einrichten
   löscht die Platte. Platten aus D-Links Firmware sind ext2 oder ext3 – sie
   lassen sich ohne Löschen als Datenlaufwerk übernehmen (*Storage → Take over
   …*), das System kann aber nicht darauf liegen. Mit zwei Platten kann eine
   für ShareOS eingerichtet und die andere mit ihren Daten übernommen werden.
2. In D-Links Weboberfläche: *Tools → Firmware*,
   `ShareOS-<ver>-DNS-323-Lite.bin` hochladen und abwarten.
3. Den USB-Stick einstecken und die Box neu starten. Sie startet ShareOS aus
   dem Arbeitsspeicher; die Adresse kommt vom DHCP-Server (ohne: 192.168.0.32).
4. Die Weboberfläche öffnen. Auf jeder Seite steht **ShareOS is not installed
   yet** – nichts bleibt erhalten, bis ein Laufwerk das System aufgenommen hat.
   Die Ersteinrichtung durchgehen; ihr letzter Schritt sagt, ob die Platten
   Daten enthalten, die übernommen werden können, oder eingerichtet werden
   müssen.
5. *Storage*: eine Platte mit ext4 einrichten (oder ein ext4-Laufwerk
   übernehmen). System und bisherige Einstellungen werden darauf kopiert, ein
   Dialog fragt nach dem Neustart: **Restart now**.
6. Nach dem Neustart läuft die Box vom Laufwerk (*Overview: Booted from Disk*).
   Der Stick wird nicht mehr gebraucht.

Nach dem Umstieg von D-Links Firmware kann die Uhr beim ersten Start eine
Stunde oder mehr falsch gehen (D-Link hält die Ortszeit im Uhrenchip); sie
stellt sich kurz darauf über das Netz.

### Das Laufwerk mit dem System

- **Gezogen oder ausgefallen:** Die Box startet wieder aus dem Arbeitsspeicher
  (USB-Stick oder GitHub; ohne beides wartet sie im Rettungsmodus).
  Einstellungen, Benutzer und Apps liegen auf diesem Laufwerk – sie sind wieder
  da, wenn es wieder steckt, und mit einem ausgefallenen Laufwerk verloren,
  wenn es keine Einstellungssicherung (*System → General → BACK UP*) gibt. Andere
  Laufwerke und ihre Daten bleiben unberührt.
- **Austauschen:** eine Einstellungssicherung machen, die neue Platte wie oben
  einrichten, die Sicherung zurückspielen.
- **Sein Dateisystem ist beschädigt**, das System darauf ist es, oder es ist
  voll: Die Box bleibt dort nicht stehen. Sie startet ebenfalls aus dem
  Arbeitsspeicher, und die Weboberfläche nennt oben auf jeder Seite den Grund.
- Es lässt sich unter *Storage* nicht löschen oder entfernen, solange das
  System davon läuft.

### Ein USB-Stick als Ausweg

Einen USB-Stick (FAT, exFAT oder ext4) mit dem aktuellen
`ShareOS-<Version>-DNS-323-Lite.sysupgrade.tar` bereithalten – nur diese eine
Datei, kein älteres Paket daneben. Der Stick darf in der Box stecken bleiben:
Er wird nur gelesen, wenn kein Laufwerk startet.

- **Kein Laufwerk startet** (keines da, keines mit System, das Dateisystem des
  Laufwerks mit dem System beschädigt): Die Box nimmt das Paket vom Stick und
  läuft aus dem Arbeitsspeicher. An den Laufwerken wird dadurch nichts
  geändert.
- **Ein Laufwerk startet, aber das System darauf ist nicht zu gebrauchen**
  (keine Weboberfläche, eine Einstellung, die aussperrt): die **Reset-Taste
  beim Einschalten gedrückt halten**, bis beide Platten-LEDs dreimal kurz
  blinken. Die Box startet dann vom Stick, obwohl ein Laufwerk ein System hat.
  Ein Neustart ohne Taste läuft wieder vom Laufwerk.
- Von dort unter *Storage*: das Laufwerk übernehmen (die Daten bleiben) oder
  neu einrichten (löscht es). ShareOS wird wieder darauf installiert, der
  Neustart-Dialog kommt, und die in dieser Sitzung gemachten Einstellungen
  ersetzen die alten – danach eine Einstellungssicherung zurückspielen, wenn
  es eine gibt.
- Ein Paket, das **neuer** ist als die Box, erneuert auch Kernel und
  Startsystem im Flash (die Box startet einmal von selbst neu). Ein **älteres**
  Paket wird abgelehnt, damit ein vergessener Stick die Box nicht zurücksetzt.
  Absichtlich zurück: eine leere Datei `allow-older` neben das Paket legen.

**Was die beiden Platten-LEDs beim Start sagen** (die Power-LED wird dafür
nicht benutzt):

| Links | Rechts | Bedeutung |
|---|---|---|
| – | schnell | das System wird in den Arbeitsspeicher geholt (Stick oder Netz) |
| schnell | schnell, gleichzeitig | Kernel und Startsystem werden in den Flash geschrieben – nicht ausschalten |
| abwechselnd mit rechts | abwechselnd mit links | das Laufwerk mit dem System ist nicht benutzbar: Stick einstecken, der Start geht von selbst weiter |
| – | langsam | Rettungsmodus: Die Box wartet auf einen Stick oder auf SSH (Reset-Taste) |
| – | sehr schnell | Rettungsmodus, SSH ist offen |
| dreimal kurz | dreimal kurz | die Reset-Taste wurde beim Start erkannt |

**Geprüft auf einer Rev. B1** (0.3.0-beta.23 mit dem Lite-Branch,
13.–15.12.2026, serielle Konsole angeschlossen): Kernel 6.18 aus dem Flash,
Ethernet mit 1 Gbit/s, SATA (SSDs in beiden Schächten), USB, Temperatursensor und Lüfter, Uhr, LEDs, Reset- und
Power-Taste, Ausschalten und Einschalten per Taste; das Paket von einem
exFAT-USB-Stick; Einrichtung im Browser aus dem RAM; Laufwerk und Swap auf der
SSD; Start von der Platte mit erhaltenen Einstellungen; ein Update auf Platz
`b`, das sich bestätigt hat (gestartet mit `shareos-update` auf der
Kommandozeile); und der ganze Weg einer neuen Box: zurück auf D-Links Firmware
1.07, dort die Platte formatiert, `ShareOS-<ver>-DNS-323-Lite.bin` in D-Links
Weboberfläche hochgeladen, ShareOS vom Stick, die Platte neu eingerichtet,
Start vom Laufwerk. Mit einer zweiten Platte: Das System wird gefunden, obwohl
das Laufwerk einen anderen Gerätenamen bekommen hat, und beide Platten aus dem
RAM als Spiegel eingerichtet, danach der Start vom Spiegel. Am 15.12., mit dem
Spiegel als Laufwerk des Systems: ein auf der Seite *System → Firmware*
gestartetes Update (etwa acht Minuten, das meiste davon der NOR-Flash); die
Hinweise der Weboberfläche für eine Box, die aus dem Arbeitsspeicher läuft
(Banner, Neustart-Dialog); der Start vom USB-Stick mit gehaltener Reset-Taste,
die Laufwerke danach unverändert; ein älteres Paket auf dem Stick abgelehnt;
der Spiegel mit einer gezogenen SSD (das System startet, *Storage* meldet die
fehlende Platte) und die SSD mit *Repair mirror* in Sekunden zurückgeholt; ein
absichtlich beschädigtes Dateisystem – das Startsystem nennt das Laufwerk, die
Platten-LEDs blinken abwechselnd, die Box startet vom Stick, der Hinweis führt
ohne die Ersteinrichtung davor in den Speicher-Assistenten, der Spiegel wird
neu eingerichtet und die Box startet davon; im Rettungsmodus wird ein
eingesteckter Stick bemerkt und `reboot` funktioniert.

**Noch nicht geprüft:**

- ein vorhandenes ext4-Laufwerk für das System übernehmen (probiert wurde nur
  das Neueinrichten einer Platte)
- das Paket von GitHub (noch kein Release enthält die Lite-Dateien) und das im
  Rettungsmodus mit `scp` geschickte Paket
- der Rückweg nach einem Update, das nicht startet
- die übrigen Zeichen der Platten-LEDs (dreimal kurz für die Reset-Taste, beide
  schnell, während der Flash geschrieben wird) – darauf hat niemand geachtet
- der Rückweg zu D-Links Firmware aus ShareOS (*Install firmware file* schreibt
  hier NOR)
- Rev. A1 und C1 (andere Pins, anderer Ethernet-PHY), Apps aus dem Store mit
  64 MB RAM

Die Power-LED der Testbox bleibt dunkel, auch in U-Boot – vermutlich die LED
selbst.
