# ShareOS Lite auf der D-Link DNS-323

Eine Anleitung für Besitzer einer DNS-323: was ShareOS Lite ist, wie man es
installiert, was die Box tut, wenn ein Laufwerk ausfällt, und wie man sie mit
einem USB-Stick wieder in Gang bringt. ([English](DNS-323.md))

> **Beta.** Die Releases enthalten die Dateien für die DNS-323 ab 0.4.0-beta.1
> (`ShareOS-<Version>-DNS-323-Lite.*`). Getestet ist es auf einer
> Box, einer **Rev. B1**. Zwei Besitzer betreiben 0.4.0-beta.4 auf einer
> **Rev. C1** von der Platte; ein Update, das den Flash schreibt, ist dort
> ungetestet. Rev. A1 ist ungetestet. Was lief und was nicht, steht in
> [GERAETE.md](GERAETE.md#shareos-lite-d-link-dns-323).

Die Weboberfläche benennt ihre Elemente in der gewählten Sprache; hier stehen
die englischen Namen (*Storage*, *Restart now*), wie sie in der Quelle heißen.

## Was bei dieser Box anders ist

Die DNS-323 hat 64 MB RAM und 8 MB Flash. Das System passt nicht in den Flash,
deshalb ist es geteilt:

| Wo | Was | Kopien |
|---|---|---|
| Flash | Kernel und ein kleines **Startsystem**: findet die Platten, setzt Spiegel zusammen, startet das System | eine |
| Ein Laufwerk mit ext4 | das **System** selbst, im versteckten Ordner `.shareos/lite`, auf zwei Plätzen `a` und `b` | zwei |
| Dasselbe Laufwerk | Einstellungen, Benutzer, Apps – sie gelten für beide Plätze | eine |

- **Ein Update** legt das neue System auf den Platz, der gerade nicht läuft,
  und startet ihn einmal. Kommt es nicht hoch, nimmt der nächste Start wieder
  den alten Platz. Kernel und Startsystem werden im Flash neu geschrieben;
  davon gibt es keine zweite Kopie.
- **Ohne ein Laufwerk mit System** holt die Box das System in den
  Arbeitsspeicher – von einem USB-Stick oder aus den GitHub-Releases – und
  läuft von dort. In diesem Zustand bleibt nichts erhalten, bis ein Laufwerk
  das System aufgenommen hat.

## Was man braucht

- Eine DNS-323 **Rev. B1** (Aufkleber auf der Unterseite: *H/W Ver.: B1*).
- Mindestens eine Platte, die gelöscht werden darf, oder eine, die schon ext4
  hat. Zwei Platten können ein Spiegel werden.
- Einen USB-Stick (FAT, exFAT oder ext4) – für die Installation und als
  Ausweg für später (siehe unten).
- Ein Netzwerk mit DHCP. Ohne nimmt die Box `192.168.0.32`.
- Die beiden Dateien derselben Version:
  `ShareOS-<Version>-DNS-323-Lite.bin` (für D-Links Weboberfläche) und
  `ShareOS-<Version>-DNS-323-Lite.sysupgrade.tar` (für den Stick und spätere
  Updates).

Löten und eine serielle Konsole braucht man für nichts davon.

## Bevor es losgeht

- **Die Daten auf den Platten sichern.** Das System braucht ein Laufwerk mit
  ext4, und das Einrichten löscht die Platte. Platten aus D-Links Firmware sind
  ext2 oder ext3: Sie lassen sich ohne Löschen als Datenlaufwerke übernehmen
  (*Storage → Take over …*), das System kann aber nicht darauf liegen. Mit zwei
  Platten kann eine für ShareOS eingerichtet und die andere mit ihren Daten
  übernommen werden.
- **D-Links Firmware-Datei** für die Box aufheben, falls es zurückgehen soll
  (siehe [Zurück zu D-Links Firmware](#zurück-zu-d-links-firmware)).

## Installieren

1. `ShareOS-<Version>-DNS-323-Lite.sysupgrade.tar` auf den USB-Stick kopieren,
   in dessen obersten Ordner. Nur dieses eine Paket – kein älteres daneben.
2. In D-Links Weboberfläche: *Tools → Firmware*,
   `ShareOS-<Version>-DNS-323-Lite.bin` hochladen und warten, bis es fertig
   ist.
3. Den Stick einstecken und die Box neu starten. Sie startet ShareOS aus dem
   Arbeitsspeicher. Die rechte Platten-LED blinkt schnell, während das System
   geholt wird.
4. Die Weboberfläche unter der Adresse öffnen, die der DHCP-Server der Box
   gegeben hat. Oben auf jeder Seite steht **ShareOS is not installed yet**.
   Zuerst fragt sie nach einem Passwort für *root* und will wissen, dass du an
   der Box bist: kurz die Reset-Taste drücken, oder den USB-Stick abziehen oder
   einstecken – ab 90 Sekunden nach dem Start; das System liegt dann im
   Arbeitsspeicher und braucht den Stick nicht mehr. Danach sind zwei Minuten
   Zeit, das Passwort zu wählen. Auf einer **Rev. C1** geht nur der Stick.
   Solange ShareOS nicht auf einer Platte ist, fragt jeder Neustart erneut.
5. Die Ersteinrichtung durchgehen (Sprache, Name, Passwort, Zeit). Ihr letzter
   Schritt sagt, ob die Platten Daten enthalten, die sich übernehmen lassen,
   oder eingerichtet werden müssen.
6. *Storage*: eine Platte – oder beide als Spiegel – mit **ext4** einrichten.
   Das System und die bisherigen Einstellungen werden darauf kopiert.
7. Ein Dialog meldet **ShareOS is installed**: **Restart now** wählen.
8. Nach dem Neustart läuft die Box vom Laufwerk (*Overview → Booted from:
   Disk*). Ab jetzt bleiben Einstellungen erhalten.

Nach D-Links Firmware kann die Uhr beim ersten Start eine Stunde oder mehr
falsch gehen; sie stellt sich gleich darauf über das Netz.

### Von Alt-F kommend

Probiert auf einer rev B1 mit Alt-F 1.0 am 15.12.2026.

1. Die `.sysupgrade.tar` wie oben auf den USB-Stick kopieren.
2. In Alt-F den *Firmware Updater* öffnen und
   `ShareOS-<Version>-DNS-323-Lite.bin` zusammen mit ihrer `.sha1`-Datei
   hochladen.
3. *FlashIt* ist grau, solange Alt-F aus dem Flash läuft: *SpecialReboot*
   drücken, dann *Reboot*, den *Firmware Updater* erneut öffnen und beide
   Dateien noch einmal hochladen.
4. **Don't erase flashed settings** wählen – ShareOS benutzt diesen Teil des
   Flash nicht – und *FlashIt* drücken. Warten, bis bei Kernel und rootfs
   jeweils „Verifying... OK" steht. Währenddessen nicht den Strom trennen:
   Der Flash hat nur eine Kopie davon.
5. Stick einstecken und neu starten. Ab hier geht es wie oben ab Schritt 4
   weiter.

*TryIt* für ShareOS nicht benutzen; laut Alt-Fs eigenen Versionshinweisen
funktioniert es auf dieser Box nicht.

**Platten von Alt-F:** Ein Laufwerk mit ext4 wird ohne Löschen übernommen – in
der Ersteinrichtung *Done & take over drives* wählen, dann unter *Storage* an
der Platte *… take over* – und das System wird neben den Daten darauf
installiert. Alt-Fs Swap-Bereiche werden so benutzt, wie sie sind. Laufwerke
mit ext2 oder ext3 können nur Datenlaufwerke sein. Trotzdem vorher sichern.

## Updates

*System → Firmware*, wie bei den anderen Boxen. Das ist anders:

- **Die meisten Updates fassen den Flash nicht an.** Sie ersetzen das System
  auf dem Laufwerk, dauern ein bis zwei Minuten, und ein Stromausfall dabei
  schadet nicht: Die Box startet das System, das sie hatte.
- **Ab und zu erneuert ein Update auch Kernel und Startsystem im Flash** –
  wenn ein Release eine neue Revision davon mitbringt. Die Seite sagt das,
  bevor man es installiert. Das dauert bis zu zehn Minuten (der NOR-Flash
  dieser Box löscht und schreibt langsam; sechs bis neun Minuten auf der
  Testbox), und
  die Box darf dabei nicht den Strom verlieren: Der Flash hält nur eine Kopie
  davon, und ohne sie braucht die Box eine serielle Konsole. Nicht
  ausschalten, solange die Seite das sagt.
- **Rev. C1: Bitte mit einem Update warten, das den Flash schreibt.** Auf einer
  C1 hat das noch niemand gemacht. Das Update von 0.4.0-beta.4 oder älter auf
  0.4.0-beta.5 oder neuer ist so eines. Neues dazu steht in
  [#307](https://github.com/UniqueDroid/ShareOS/issues/307).
- Ohne Internet: das `.sysupgrade.tar` auf derselben Seite hochladen (*Install
  firmware file*).
- **Ein neues System, das nicht hochkommt, wird wieder verlassen.** Die Box
  behält das bisherige System neben dem neuen. Ist die Box zehn Minuten nach
  einem Update nicht erreichbar, aus- und wieder einschalten (Strom trennen,
  wenn die Taste nichts tut): Der nächste Start geht zurück zum System von
  vorher, und *System → Firmware* sagt, dass das Update fehlgeschlagen ist. Auf
  der Testbox ausprobiert.

## Einen USB-Stick als Ausweg bereithalten

Den Stick mit dem aktuellen `.sysupgrade.tar` aufheben – nur diese eine Datei
im obersten Ordner. Er darf stecken bleiben: Die Box liest ihn nur, wenn kein
Laufwerk startet oder wenn man es mit der Reset-Taste verlangt.

| Lage | Was die Box tut | Was man tut |
|---|---|---|
| Kein Laufwerk oder keines mit System | startet vom Stick, läuft aus dem Arbeitsspeicher | unter *Storage* ein Laufwerk einrichten |
| Das Dateisystem des Laufwerks mit dem System ist beschädigt | nennt das Laufwerk auf der Konsole, die Platten-LEDs blinken **abwechselnd**, dann startet sie vom Stick | der Hinweis oben hat einen Knopf in den Speicher-Assistenten: das Laufwerk neu einrichten (löscht es) |
| Ein Laufwerk startet, aber das System ist nicht zu gebrauchen (keine Weboberfläche, eine Einstellung, die aussperrt) | startet wie immer vom Laufwerk | Box ausschalten, die **Reset-Taste** halten und einschalten; loslassen, wenn beide Platten-LEDs dreimal kurz blinken |
| Kein Stick in der Box, wenn er gebraucht wird | wartet im **Rettungsmodus** | den Stick einstecken – der Start geht von selbst weiter |

Der Betrieb vom Stick ändert an den Laufwerken nichts. Ein Neustart ohne
Reset-Taste läuft wieder vom Laufwerk. Erst wenn unter *Storage* ein Laufwerk
übernommen oder eingerichtet wird, wird ShareOS wieder darauf installiert – mit
den Einstellungen dieser Sitzung, die die alten ersetzen. Danach eine
Einstellungssicherung zurückspielen, wenn es eine gibt (*System → General →
BACK UP*).

**Ein Paket auf dem Stick, das neuer ist als die Box,** erneuert auch Kernel
und Startsystem im Flash – auch dann, wenn die Box nach einem Plattenwechsel
vom Stick startet. Das dauert bis zu zehn Minuten, ohne Weboberfläche;
**beide Platten-LEDs blinken schnell und gleichzeitig**. Die Box dann nicht
ausschalten: Sie startet einmal von selbst neu, holt danach das System, und
die Weboberfläche kommt. Wird sie dazwischen ausgeschaltet, startet sie nicht
mehr (siehe [Der Kernel im Flash ist beschädigt](#der-kernel-im-flash-ist-beschädigt-bad-magic-number)). **Ein älteres
Paket wird abgelehnt**, damit ein vergessener Stick die Box nicht zurücksetzt.
Absichtlich zurück: eine leere Datei namens `allow-older` neben das Paket
legen.

## Was die beiden Platten-LEDs beim Start sagen

Jeder Schacht hat eine LED mit zwei Farben. **Blau** ist die Platte selbst: Es
flackert immer dann, wenn von der Platte gelesen oder darauf geschrieben wird,
zu jeder Zeit, und bedeutet nichts weiter. **Orange** ist, was ShareOS sagt –
die Zeichen in dieser Tabelle sind immer orange. Die Power-LED wird dafür nicht
benutzt.

| Links | Rechts | Bedeutung |
|---|---|---|
| – | schnell | das System wird in den Arbeitsspeicher geholt (Stick oder Netz) |
| schnell | schnell, gleichzeitig | Kernel und Startsystem werden in den Flash geschrieben – **nicht ausschalten** |
| abwechselnd mit rechts | abwechselnd mit links | das Laufwerk mit dem System ist nicht benutzbar: Stick einstecken |
| – | langsam | Rettungsmodus: Die Box wartet auf einen Stick oder auf SSH |
| – | sehr schnell | Rettungsmodus, SSH ist offen |
| dreimal kurz | dreimal kurz | die Reset-Taste wurde beim Start erkannt |

Sobald ShareOS läuft, sind die orangen Zeichen aus; das blaue Flackern der
Platten geht wie immer weiter. Blaues Flackern, während die Box orange blinkt,
ist normal – das Startsystem liest die Platten, während es das System sucht.

## Rettungsmodus

Die Box ist im Rettungsmodus, wenn sie kein System holen konnte: kein Laufwerk
mit System, kein brauchbares Paket auf einem Stick, nichts auf GitHub. Sie
wartet dann und tut den Laufwerken nichts.

- **Einen Stick einstecken** mit dem Paket: Er wird innerhalb weniger Sekunden
  gefunden, und der Start geht weiter.
- **SSH:** die Reset-Taste einmal drücken. 30 Minuten lang antwortet die Box
  unter ihrer Adresse mit dem Benutzer `root` und dem Passwort `shareos`.
- **Das Paket über das Netz schicken** statt per Stick (nach der Reset-Taste):

      scp -O ShareOS-<Version>-DNS-323-Lite.sysupgrade.tar root@<Adresse>:/tmp/pkg/

  Der Start geht von selbst weiter, sobald die Datei vollständig ist.
- **Neu starten** von dort mit `reboot`.

Mit einer seriellen Konsole erscheinen dieselben Meldungen dort, und die
Anmeldung geht ohne Reset-Taste.

## Spiegel: wenn eine Platte ausfällt oder gezogen wird

- Die Box startet vom halben Spiegel wie immer. *Storage* meldet **a disk is
  missing**, und es erscheint eine Meldung.
- **Dieselbe Platte kommt zurück** (gezogen oder herausgefallen): *Storage →
  Repair mirror*. Sie wird unverändert wieder aufgenommen; kopiert wird nur,
  was sich inzwischen geändert hat – Sekunden bis Minuten.
- **Eine neue Platte:** bei ausgeschalteter Box in den freien Schacht stecken,
  dann *Repair mirror*. Die neue Platte wird gelöscht, die Daten werden im
  Hintergrund darauf kopiert – bei großen Platten Stunden; das Laufwerk bleibt
  nutzbar.
- Die neue Platte darf etwas kleiner oder größer sein als die alte; sie muss
  fassen, was der Spiegel fasst.

## Das Laufwerk mit dem System

- Es lässt sich unter *Storage* nicht löschen oder entfernen, solange das
  System davon läuft.
- **Austauschen** (eine einzelne Platte, kein Spiegel): eine
  Einstellungssicherung machen, mit der neuen Platte in der Box vom Stick
  starten, sie einrichten, die Sicherung zurückspielen. Ist das Paket auf dem
  Stick neuer als die Box, schreibt der Start zuerst den Flash: warten,
  solange beide Platten-LEDs zusammen blinken (bis zu zehn Minuten).
- Andere Laufwerke und ihre Daten werden von alledem nicht berührt.

## Wenn etwas schiefgeht

| Was man sieht | Was es bedeutet | Was zu tun ist |
|---|---|---|
| Hinweis *ShareOS is not installed yet* | die Box läuft aus dem Arbeitsspeicher, kein Laufwerk hat das System | unter *Storage* ein Laufwerk mit ext4 einrichten |
| Hinweis *The drive with ShareOS cannot be read* | sein Dateisystem ist beschädigt | Knopf **Set up storage** im Hinweis |
| Hinweis *ShareOS was started from memory with the reset button* | so verlangt | ohne Taste neu starten, oder unter *Storage* reparieren |
| *Installation failed: … needs a drive with ext4* | das Laufwerk hat ein anderes Dateisystem | mit ext4 einrichten |
| Platten-LEDs blinken abwechselnd und bleiben so | Laufwerk unbenutzbar und kein Stick | den Stick einstecken |
| Rechte LED langsam, keine Weboberfläche | Rettungsmodus | Stick einstecken, oder SSH nach der Reset-Taste |
| Der Update-Balken bewegt sich minutenlang nicht | der Flash wird geschrieben | warten, bis zu zehn Minuten; nicht ausschalten |
| Keine Adresse vom DHCP | – | die Box antwortet unter `192.168.0.32` |
| Beide Platten-LEDs blinken schnell und gleichzeitig, keine Weboberfläche | Kernel und Startsystem werden in den Flash geschrieben | bis zu zehn Minuten warten; die Box startet von selbst neu |
| Gar nichts mehr, nachdem der Flash geschrieben wurde; auf einer seriellen Konsole sagt U-Boot *Bad Magic Number* | der Strom ging weg, während Kernel oder Startsystem geschrieben wurden; der Flash hat keine zweite Kopie | [Der Kernel im Flash ist beschädigt](#der-kernel-im-flash-ist-beschädigt-bad-magic-number) |

## Der Kernel im Flash ist beschädigt (*Bad Magic Number*)

Geht der Strom weg, während Kernel und Startsystem geschrieben werden, startet
die Box nicht mehr: keine Zeichen an den Platten-LEDs, keine Weboberfläche. Auf
einer seriellen Konsole endet U-Boot mit

    ## Booting image at ff820000 ...
    Bad Magic Number
    Marvell>>

U-Boot selbst schreibt ShareOS nie, deshalb lässt sich die Box über die
serielle Konsole reparieren: Kernel und Startsystem werden in den
Arbeitsspeicher geschickt, von dort gestartet und schreiben den Flash neu.
Gemacht auf einer rev. B1 am 18.12.2026.

Was man braucht:

- einen USB-Seriell-Adapter mit **3,3-V**-Pegeln (ein paar Euro) – nie 5 V
  oder RS-232-Pegel. Er wird am 4-poligen Stecker **CON4** an der Vorderkante
  der Platine neben den LEDs angesteckt: Das Kabel erreicht ihn von vorn unter
  den Plattenschächten, nichts muss geöffnet oder gelötet werden. Jeder
  USB-TTL-Adapter geht, zum Beispiel mit CP2102-, CH340- oder FT232-Chip; hat
  er einen Jumper oder Schalter für 3,3 V / 5 V, auf 3,3 V stellen. Nicht
  geeignet: Adapter mit 9-poligem D-Sub-Stecker – das ist RS-232 und
  beschädigt die Box. Jumperkabel liegen meist bei. Der Adapter dieser
  Anleitung (Beispiele, Shopseiten ändern sich):
  [Amazon.de](https://www.amazon.de/dp/B0CNGWS4J1),
  [AliExpress](https://de.aliexpress.com/item/1005013670732619.html).
  115200 Baud, 8N1:

  | CON4-Pin (1 ist auf der Platine markiert) | Adapter |
  |---|---|
  | 1 – 3,3 V | frei lassen |
  | 2 – TX der Box | RXD |
  | 3 – RX der Box | TXD |
  | 4 – GND | GND |

  ![Wo CON4 auf der Platine einer DNS-323 rev. B1 sitzt (Seriennummer unkenntlich gemacht)](images/hw-dns323-board-con4.jpg)
  ![CON4 mit gestecktem Kabel: Pin 1 links](images/hw-dns323-con4.jpg)
  ![Das Kabel erreicht CON4 von vorn unter den Schächten; der Adapter am PC](images/hw-dns323-serial.jpg)

  **rev. A1** (88F5181 mit eigenem SATA-Chip): Der Stecker ist ebenfalls mit
  **CON4** beschriftet, sitzt aber direkt über dem Prozessor statt an der
  Vorderkante. Das [DNS-323-Wiki](http://dns323.kood.org/hardware:serial) nennt
  dieselbe Reihenfolge der Pins wie in der Tabelle oben (Einschalter zu dir
  gerichtet, von links nach rechts). Mit ShareOS ist das auf einer A1 noch
  nicht geprüft, deshalb vor dem Anstecken messen: GND hat Durchgang zum
  Metall der USB-Buchse, 3,3 V liegen bei eingeschalteter Box dauerhaft an,
  TX flackert beim Start um 3 V. Unsicher: zuerst nur GND und RXD des
  Adapters anschließen.

  **Die 3,3-V-Leitung (oft rot) nicht anschließen.** Laut Wiki kann ein
  USB-Adapter eine rev. A1 darüber mit Strom versorgen: Das Board startet
  dann, ohne dass der Einschalter gedrückt wurde.

- einen PC mit Linux und Python 3 mit pyserial (Paket `python3-serial`);
- aus [`board/dlink/dns323/ramboot`](../board/dlink/dns323/ramboot/):
  `dns323-ramboot.py` und `sosload.img` (gebaut mit `build-sosload.sh`; wer es
  nicht bauen kann, fragt auf GitHub);
- `uImage` und `urootfs` aus dem `.sysupgrade.tar` des aktuellen Release:
  `tar xf ShareOS-<Version>-DNS-323-Lite.sysupgrade.tar uImage urootfs`.

Bis Schritt 6 wird nichts in den Flash geschrieben.

1. `uImage` und `urootfs` in den obersten Ordner des USB-Sticks kopieren –
   **kein `.sysupgrade.tar` darauf**: Mit einem Paket startet das Startsystem
   ShareOS aus dem Arbeitsspeicher statt des Rettungsmodus, und dort kann sich
   root erst nach der Ersteinrichtung anmelden.
2. Die Platten herausnehmen (so bleiben ihre Daten außen vor), das
   Netzwerkkabel ziehen, den Stick einstecken, den Seriell-Adapter anschließen.
   Ein Terminalprogramm, das den Adapter benutzt, schließen.
3. Das Skript starten und die Box einschalten, wenn es dazu auffordert:
   `sudo python3 dns323-ramboot.py /dev/ttyUSB0 sosload.img uImage urootfs`.
   Es hält U-Boot an, schickt Kernel und Startsystem (etwa acht Minuten) und
   startet sie; das Fenster ist danach die Konsole der Box.
4. Das Startsystem findet keine Platte und kein Paket und geht in den
   Rettungsmodus (*ShareOS Lite rescue system*). Als `root` mit dem Passwort
   `shareos` anmelden.
5. Den Stick einhängen (`blkid` nennt ihn; ohne Platten ist es `/dev/sda1`)
   und die Partitionen prüfen – `mtd2` muss „Linux Kernel“ heißen, `mtd3`
   „File System“:

       mkdir -p /mnt/stick
       mount -o ro /dev/sda1 /mnt/stick
       cat /proc/mtd

6. Kernel und Startsystem schreiben und zurücklesen. Jede Prüfung muss `OK`
   ausgeben; wenn nicht, diesen Teil wiederholen – solange die Box läuft, ist
   nichts verloren:

       flash_erase /dev/mtd2 0 0
       cat /mnt/stick/uImage > /dev/mtd2
       head -c $(stat -c %s /mnt/stick/uImage) /dev/mtd2 | cmp - /mnt/stick/uImage && echo OK
       flash_erase /dev/mtd3 0 0
       cat /mnt/stick/urootfs > /dev/mtd3
       head -c $(stat -c %s /mnt/stick/urootfs) /dev/mtd3 | cmp - /mnt/stick/urootfs && echo OK

7. `umount /mnt/stick`, dann `poweroff`. Die Platten wieder einsetzen, das
   `.sysupgrade.tar` wieder auf den Stick legen, das Netzwerkkabel einstecken
   und die Box einschalten: Sie startet wieder aus dem Flash.

## Zurück zu D-Links Firmware

Probiert auf einer rev B1 am 15.12.2026 mit Alt-F 1.0 (das Schreiben dauerte
etwa 5 Minuten); mit D-Links eigener `.bin` ist dieser Weg noch nicht
probiert.

1. *System → Firmware → INSTALL FIRMWARE FILE*: D-Links `.bin` für die DNS-323
   auswählen – oder `Alt-F-1.0-DNS-323-rev-AxBxCx.bin` für den Weg zu Alt-F –
   und *Upload & check*.
2. ShareOS sagt, was die Datei ist (*Type*: other firmware oder Alt-F). Es
   nimmt nur eine Datei an, die für die DNS-323 gemacht ist und deren Kernel
   und Startsystem in ihre zwei Flash-Bereiche passen.
3. *Install*. Die Box löscht beide Bereiche, schreibt sie und liest sie
   zurück; die Seite wartet darauf. Das dauert mehrere Minuten – nicht
   ausschalten. Meldet sie, dass ein Bereich sich nicht zurücklesen lässt,
   ebenfalls nicht ausschalten: die Datei noch einmal hochladen.
4. *Reboot*. Die andere Firmware startet, an der Adresse, die sie per DHCP
   bekommt.

ShareOS und die Einstellungen bleiben auf dem Laufwerk in `.shareos`, es
startet sie aber nichts mehr. D-Links Firmware wollte auf der Testbox die
Platten neu formatieren – vorher sichern. Die Einstellungen von D-Links
Firmware im Flash hat ShareOS nie angefasst.

Ohne Weboberfläche, über SSH: `shareos-flash-bin info <Datei>` und
`shareos-flash-bin write <Datei> --yes`.

## Rev. A1 und C1

Rev. A1 ist ungetestet; sie unterscheidet sich nur in Prozessor und SATA-Chip,
die Treiber für beide sind da.

**Rev. C1** läuft bei zwei Besitzern von der Platte (0.4.0-beta.4,
[#307](https://github.com/UniqueDroid/ShareOS/issues/307)): Eine Box hat zwei
ext4-Laufwerke samt Daten übernommen, ihr Lüfter lief bei 35 °C auf halber
Drehzahl; die andere speichert Bilder auf einem RAID 1, und ihre Power-Taste
schaltet die Box aus. Ein Update, das den Flash schreibt, ist dort ungetestet,
siehe [Updates](#updates).

Auf einer C1 ist für dich zweierlei anders. Sie hat keine Reset-Taste, die das
System lesen kann: Den Start vom USB-Stick per Taste und das Herunterfahren per
langem Druck gibt es dort nicht, und das erste Passwort wird mit dem USB-Stick
freigegeben (Schritt 4 oben). Und ihr Lüfter hat einen eigenen Treiber, der erst
auf wenigen Boxen gelaufen ist – in den ersten Stunden die Temperatur unter
*Overview* im Auge behalten.

Auf beiden Revisionen zeigt ShareOS nach dem ersten Start
eine Meldung, die sagt, was zu prüfen ist; bitte auf GitHub melden, wie es
gelaufen ist. Die technischen Unterschiede stehen in
[docs/GERAETE.md](GERAETE.md#die-drei-hardware-revisionen).

## Was noch nicht fertig ist

- Dass das Startsystem das Paket aus den GitHub-Releases holt (kein
  USB-Stick, kein System auf einer Platte), ist auf keiner Box probiert. Das
  Update von GitHub unter *System → Firmware* schon (0.4.0-beta.1,
  16.12.2026).
- Apps aus dem Store: Der DNS-Filter und weitere laufen auf der Testbox; nicht
  jede App ist mit 64 MB RAM probiert.
- Auf dieser Box nie `saveenv` in U-Boot ausführen: Sie läuft mit der
  eingebauten Umgebung.
