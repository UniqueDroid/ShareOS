# ShareOS testen und installieren (DNS-320L)

*English version: [TESTING.md](TESTING.md)*

Stand: 18.10.2026. ShareOS ist in der **Testphase**. Es gibt zwei Wege zur
Installation:

- **Weg A – über die Firmware-Seite von Alt-F oder D-Link** (ohne serielle
  Konsole, ab 0.1.0-beta.7). Auf echter Hardware erprobt (hin und zurück,
  20.10.2026) – Schritt für Schritt in [UMSTIEG.md](UMSTIEG.md).
- **Weg B – über die serielle Konsole** (Stiftleiste JP1, drei Kabel anlöten, siehe
  [HARDWARE-DNS320L.md](HARDWARE-DNS320L.md)): erprobt, Schritte 1–3 unten.

Ist ShareOS einmal installiert, laufen Updates über die Weboberfläche. Zurück
zu Alt-F geht ebenfalls über die Weboberfläche (siehe
[Zurück zu Alt-F](#zurück-zu-alt-f)).

## Weg A: über die Firmware-Seite von Alt-F oder D-Link

Aus dem GitHub-Release brauchst du:

- `ShareOS-<version>-DNS-320L-rev-Ax.bin` (Kernel und Startsystem, ca. 3,3 MB)
- empfohlen: `ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar` auf einem
  USB-Stick (FAT32, exFAT oder ext4; oberste Ebene oder Ordner `shareos`).
  Ohne Stick lädt die Box das Paket selbst von GitHub – dafür muss das
  Netzwerkkabel stecken und der Router per DHCP eine Adresse vergeben.

1. Den USB-Stick mit dem Paket in die Box stecken (falls vorhanden).
2. In der Weboberfläche von Alt-F (bzw. der D-Link-Firmware) auf der
   Firmware-Seite die ShareOS-`.bin` auswählen und flashen. Alt-F schreibt
   dabei nur Kernel und Startsystem.
3. Die Box startet neu. ShareOS merkt, dass noch kein System im Flash ist, und
   installiert es: zuerst vom USB-Stick, sonst von GitHub (Prüfsumme wird
   kontrolliert; ein Download muss die Signatur des Projekts tragen). Die **orange USB-LED blinkt schnell**, das dauert einige
   Minuten. Die Zusatzpakete von Alt-F im Flash werden dabei ersetzt.
4. Danach startet die Box von selbst neu – jetzt mit ShareOS. Weiter mit
   [4. Weboberfläche](#4-weboberfläche).

Klappt die Installation nicht (kein Stick, kein Netz, Paket defekt), bleibt
die Box im **Rettungsmodus** (orange USB-LED blinkt langsam). Der Grund steht
auf der seriellen Konsole und per SSH (`ssh root@<ip>`, Passwort `shareos`) in
`/tmp/firstinstall.err`, das Protokoll in `/tmp/firstinstall.log`. Abhilfe:
Paket auf einen USB-Stick kopieren, einstecken, Box aus- und wieder
einschalten.

## Weg B: über die serielle Konsole

### Was du brauchst

- das Update-Paket `ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar` aus einem
  GitHub-Release
- einen USB-TTL-Adapter (3,3 V) an JP1: Pin 4 = TX der Box, 3 = GND, 1 = RX der
  Box; Pin 2 (3,3 V) bleibt frei. Einstellung 115200 8N1
- einen PC mit TFTP-Server, zum Beispiel `dnsmasq`

### Serielle Konsole anschließen (drei Kabel anlöten)

JP1 sitzt neben dem USB-Anschluss und ist nicht bestückt. Eine Stiftleiste
lässt sich nicht einfach durchstecken: In den Lötaugen steckt noch Lötzinn, sie
müssten erst freigemacht werden (Entlötlitze/-pumpe). Einfacher ist es, drei
Kabel (TX, RX, GND) direkt an die Lötaugen anzulöten und den 3,3-V-Pin frei zu
lassen. Pin 1 ist das eckige Lötauge (Pfeil auf der Platine), zwischen Pin 1
und Pin 2 ist eine Lücke.

| Belegung von JP1 | So sieht es angeschlossen aus |
|---|---|
| ![JP1-Belegung](images/hw-jp1.jpg) | ![JP1 mit Kabeln](images/hw-jp1-kabel.jpg) |

| Aufbau mit USB-Seriell-Adapter | Platine im Überblick |
|---|---|
| ![Aufbau](images/hw-seriell-aufbau.jpg) | ![Platine](images/hw-platine.jpg) |

Am PC: `screen /dev/ttyUSB0 115200` (oder PuTTY/minicom). Der Adapter muss
auf **3,3 V** stehen – 5 V kann die Box beschädigen. TX und RX werden über
Kreuz verbunden: TXD des Adapters an Pin 1 (RX der Box), RXD an Pin 4.

## 1. PC vorbereiten

```sh
sudo mkdir -p /srv/tftp && sudo rm -f /srv/tftp/*
sudo tar xf ShareOS-*.sysupgrade.tar -C /srv/tftp
cd /srv/tftp && sha256sum -c SHA256SUMS
sudo dnsmasq --no-daemon --port=0 --enable-tftp --tftp-root=/srv/tftp --tftp-single-port
```
Die Firewall des PCs muss UDP-Port 69 durchlassen, zum Beispiel
`sudo ufw allow from <netz>/24 to any port 69 proto udp`.

## 2. Start aus dem RAM (schreibt nichts)

Box einschalten und sofort **Leertaste, 1, Leertaste, 1 …** tippen, bis
`Marvell>>` erscheint. Dann:
```
setenv ipaddr <freie IP>
setenv serverip <IP des PCs>
setenv netmask 255.255.255.0
setenv bootargs shareos.netroot=<IP des PCs>
tftpboot 0xa00000 uImage
tftpboot 0xf00000 urootfs
bootm 0xa00000 0xf00000
```
Niemals `saveenv` eingeben. Anmelden mit `root` / `shareos`. Mit
`shareos-check` lässt sich die Hardware prüfen.

## 3. System in den Flash schreiben

Auf der Box, im Netzwerk-Start aus Schritt 2:
```sh
shareos-install-ubi tftp://<IP des PCs>/rootfs.squashfs --yes
shareos-flash-boot tftp://<IP des PCs> --yes
```
- Der erste Befehl schreibt das System in die Partition `image`. Dabei gehen
  die Zusatzpakete von Alt-F verloren, Alt-F selbst bleibt startfähig.
- Der zweite Befehl schreibt Kernel und Start-System. Vorher sichert er die
  Alt-F-Partitionen nach `/root/boot-backup`. Bitte die Sicherung auf den PC
  holen: `scp -O -r root@<ip>:/root/boot-backup .`

Danach `reboot`: Die Box startet ShareOS allein.

## 4. Weboberfläche

`http://shareos.local` öffnen (oder `http://shareos.fritz.box`, `http://<ip>`)
und mit `root` / `shareos` anmelden. Das Passwort gleich unter
**System → Allgemein** ändern.

- Die Box holt sich ihre Adresse per **DHCP** vom Router und meldet sich dort mit ihrem Namen an.
- Per **mDNS** ist sie zusätzlich unter `<name>.local` erreichbar (Windows 10/11, macOS, iOS, Android, Linux).
- Antwortet kein DHCP-Server (Box direkt am PC), nimmt sie nach etwa 15 s die **Rückfall-Adresse `192.168.0.32`**. Den PC dann auf z. B. `192.168.0.10/24` stellen. Sobald ein DHCP-Server antwortet, wechselt sie von selbst.
- Das selbst ausgestellte HTTPS-Zertifikat nennt Name, `<name>.local` und die aktuelle IP. Nach einer Änderung wird es neu ausgestellt (der Browser fragt dann einmal neu nach).

## 5. Updates

- **Automatisch:** Die Box sieht alle 6 Stunden auf GitHub nach. Ein neues Release erscheint oben als **UPDATE … verfügbar**, sobald GitHub das Update-Paket gebaut hat (etwa 45 Minuten nach dem Veröffentlichen).
- **Über die Weboberfläche:** System → Firmware → *Jetzt prüfen*. Für
  Testversionen den Kanal **Beta** wählen.
- **Von Hand**, mit einem Paket auf der Box:
  ```sh
  cd /tmp && mkdir u && tar xf ShareOS-*.sysupgrade.tar -C u
  shareos-flash-boot /tmp/u --yes
  mkdir -p /overlay/upgrade && cp /tmp/u/rootfs.squashfs /overlay/upgrade/
  cd /overlay/upgrade && sha256sum rootfs.squashfs > rootfs.squashfs.sha256 && echo <version> > version
  sync && reboot
  ```
  Beim Start meldet die Konsole `upgrade: installing system … done`.

Einstellungen und installierte Pakete bleiben bei Updates erhalten.

**Versionen bis 0.1.0-beta.1:** curl findet dort die CA-Zertifikate nicht,
die Prüfung bei GitHub meldet „certificate is not correctly signed“. Einmal auf
der Box ausführen, danach klappt das Update (ab 0.1.0-beta.2 nicht mehr nötig):
```sh
echo 'cacert = /etc/ssl/certs/ca-certificates.crt' > /root/.curlrc
```

## 6. Netzwerk

Unter **System → Netzwerk** lässt sich eine feste IP einstellen. Die Änderung
gilt sofort; die Box wartet dann 2 Minuten auf eine Bestätigung von der neuen
Adresse. Die Oberfläche öffnet die neue Adresse selbst und bestätigt. Kommt
keine Bestätigung (Tippfehler, falsches Netz), stellt die Box die alten
Einstellungen wieder her. Notfalls: Werkseinstellungen (DHCP) über die serielle
Konsole mit `shareos-factory-reset --yes`.

## 7. Freigaben und Benutzer

Unter **Freigaben → Benutzer** Konten anlegen (Rolle, persönlicher Ordner,
Speicherlimit), unter **Freigaben → Freigaben** Ordner freigeben und Rechte je
Benutzer oder Gruppe setzen. Windows: `\\<box>\<freigabe>`, macOS/Linux:
`smb://<box>/<freigabe>`. Benutzer mit Web-Zugang sehen nach der Anmeldung
„Mein ShareOS“ (eigener Speicher, Freigaben, Passwort, Paperless, Cloud).

## 8. Paperless-ngx

Paperless ist ein **Modul** (ab 0.3.0-beta.3): Der Reiter *PAPERLESS* erscheint
erst, wenn unter **Apps → Store** die System-App **Paperless** installiert ist.
Eine Box, auf der Paperless vor dem Update schon eingerichtet war, bekommt das
Modul beim ersten Start von selbst.

0. **Apps → Store → Paperless → Installieren.** Der Reiter *PAPERLESS* erscheint hinter *CLOUD*.
1. In Paperless: Profil → **API-Token** erzeugen.
2. In ShareOS unter **Paperless** die Adresse eintragen (z. B. `http://192.168.1.20:8000`) und speichern.
3. **Neuer Eingang**: persönlich (Ordner `Paperless` im persönlichen Ordner eines Benutzers) oder gemeinsam (Ordner einer Freigabe, z. B. für den Scanner), Token eintragen, **Verbindung prüfen**.
4. Eine PDF in den Eingangsordner legen. Nach spätestens 2 Minuten (oder sofort mit **Jetzt übertragen**) erscheint sie im Protokoll als „wird verarbeitet“, dann „übernommen“ und in Paperless.

Dateien, die Paperless ablehnt (z. B. Duplikate), landen in `.paperless/failed`
im Eingangsordner. Ist Paperless nicht erreichbar, bleibt die Datei liegen und
wird beim nächsten Lauf erneut gesendet.

**Modul entfernen und wieder installieren:**

1. **Apps → Installiert → Paperless → Entfernen.** Der Reiter *PAPERLESS* verschwindet, in „Mein ShareOS“ fehlt der Paperless-Abschnitt.
2. Per SSH: `grep shareos-paperless /etc/crontabs/root` findet nichts; die Eingangsordner sind noch da.
3. Box neu starten: Das Modul kommt **nicht** von selbst zurück.
4. Wieder installieren: Adresse und Eingänge sind wie vorher, Dateien werden wieder übertragen.

**Update einer Box mit eingerichtetem Paperless** (von 0.3.0-beta.2): Nach dem
Neustart ist der Reiter *PAPERLESS* da, unter **Apps → Installiert** steht
„Paperless“ (Modul), `cat /etc/shareos/module-migrated.paperless` zeigt die Zeit.

## 8a. DNS-Filter (0.3.0-beta.4)

Pause (0.3.0-beta.12): Bei laufendem Filter im Kasten *Status* *Filterung pausieren → 1 Minute*. Der Kasten zeigt „Filterung pausiert“ und „Pausiert – filtert wieder in …“ mit *Jetzt wieder filtern*; ein gesperrter Name (z. B. `nslookup doubleclick.net <Box>`) bekommt seine echte Adresse. Nach der Minute verschwindet die Marke von selbst und der Name wird wieder mit `0.0.0.0` beantwortet. *Bis morgen* endet um Mitternacht. Speichern der Einstellungen während einer Pause beendet sie nicht und macht sie nicht dauerhaft.

Der DNS-Filter ist ein **Modul** (AdGuard Home). Er braucht das Apps-Laufwerk.

1. **Apps → Store → DNS-Filter → Installieren.** Der Reiter *DNS-FILTER* erscheint hinter *PAPERLESS*.
2. **DNS-FILTER → „DNS-Filter einschalten“ → Speichern.** Beim ersten Start richtet die Box AdGuard Home ein (dauert etwas). Danach: Status „läuft“, Regeln der Standardliste (etwa 190 000).
3. Per SSH prüfen:
   ```
   nslookup doubleclick.net 127.0.0.1      # geblockt: 0.0.0.0
   nslookup github.com 127.0.0.1           # normale Antwort
   cat /proc/$(cat /tmp/shareos-dnsfilter/pid)/status | grep VmRSS   # RAM, Erwartung etwa 40–45 MB
   ```
4. **Zugangsdaten anzeigen → AdGuard Home öffnen ↗**: Anmeldung mit `admin` und dem angezeigten Passwort.
5. Am PC als DNS-Server die Adresse der Box eintragen (oder im Router) und ein paar Seiten aufrufen: *ANFRAGEN* und *GEBLOCKT* zählen hoch.
6. Liste hinzufügen (z. B. `https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts`), ausschalten, entfernen. Mit vielen Regeln (> 300 000) erscheint die Warnung.
7. Box neu starten: Der Filter läuft danach von selbst wieder, die Einstellungen sind noch da.
8. **Plattenschlaf:** Mit laufendem Filter ein paar Stunden warten – schläft die Platte trotzdem ein? (Speicher → Gesundheit)
9. **Apps → Installiert → DNS-Filter → Entfernen:** Reiter weg, `nslookup … 127.0.0.1` antwortet nicht mehr. Wieder installieren: Listen und Passwort sind wie vorher.
10. **HTTPS (0.3.0-beta.5):** Nach dem Update einmal *DNS-FILTER → Speichern* (startet den Filter neu). Der Link *AdGuard Home öffnen ↗* öffnet jetzt `https://<box>:8054`. Mit dem selbstsignierten Zertifikat warnt der Browser einmal, `http://<box>:8053` bleibt offen. Mit eigener CA (*System → Zertifikat*, CA am PC installiert) leitet `http://<box>:8053` auf HTTPS um, und der Browser warnt nicht.
11. **Lokaler Name (0.3.0-beta.5):** PC/Chromebook mit der Box als DNS-Server: `https://shareos.skynet.lan` (Name deiner Box) öffnet die Box; `nslookup shareos.skynet.lan <box-ip>` liefert die Adresse der Box; ein anderes lokales Gerät (z. B. der Router per Name) wird weiter aufgelöst. Der Reiter zeigt die Namen unter *Lokale Namen*.
12. **Lokale Einträge (0.3.0-beta.5):** *DNS-FILTER → Lokale Einträge*: Name `drucker.skynet.lan`, IP `192.168.1.50` → *Eintrag hinzufügen*. `nslookup drucker.skynet.lan <box-ip>` liefert `192.168.1.50`; der Eintrag erscheint auch in AdGuard unter *Filter → DNS-Umschreibungen*. Der eigene Name der Box wird abgelehnt. *Entfernen* nimmt ihn wieder heraus.

**Namen der Box nach einem Kaltstart (0.3.0-beta.13):** Box ausschalten (Netztaste oder *Schedule*), wieder einschalten, 2 Minuten warten. `shareos-dnsfilter status` zeigt unter `local` die Adresse der Box, ihre Namen und die lokale Domain – nicht `"ip": null`. `nslookup <name der box>.<domain> 127.0.0.1` antwortet mit der Adresse der Box. `grep shareos-net /var/log/messages` zeigt, ob die Box beim Start auf der Ersatzadresse war („no answer from a DHCP server“) – gerade dann müssen die Namen stimmen. Von Hand neu setzen: `shareos-dnsfilter local-names`.

## 9. Cloud-Sync

Cloud ist ein **Modul** (ab 0.3.0-beta.5): Der Reiter *CLOUD* erscheint erst,
wenn unter **Apps → Store** die System-App **Cloud** installiert ist. Eine Box,
die Cloud vor dem Update schon benutzt hat (Auftrag, Konto oder rclone), bekommt
das Modul beim ersten Start von selbst (`cat /etc/shareos/module-migrated.cloud`).

0. **Apps → Store → Cloud → Installieren.** Der Reiter *CLOUD* erscheint hinter *APPS*.
1. **Cloud → rclone installieren** (lädt rclone von GitHub, braucht einen eingerichteten Apps-Bereich).
2. **Konto hinzufügen**: Nextcloud/WebDAV, S3 oder SFTP direkt; Google Drive, OneDrive, Dropbox: auf dem PC `rclone config` ausführen und den fertigen Abschnitt aus `rclone.conf` einfügen. **Testen** zeigt, ob die Anmeldung klappt.
3. **Neuer Auftrag**: Ordner auf dem NAS, Konto, Ordner in der Cloud, Richtung (Hochladen ist die sichere Wahl, Spiegeln löscht auf der Zielseite), Zeitplan. **Jetzt starten** und das **Protokoll** ansehen: Es füllt sich, während der Auftrag läuft, und *Herunterladen* liefert es ganz.

Benutzer dürfen eigene Konten und Aufträge anlegen, wenn im Benutzerkonto
„Darf eigene Cloud-Sync-Aufträge anlegen“ gesetzt ist (braucht einen
persönlichen Ordner). Ihre Aufträge laufen mit ihren Rechten.

## 9a. Desktop-Ansicht (0.3.0-beta.5)

Die Desktop-Ansicht ist seit 0.4.0-beta.6 auf jeder Box dabei (vorher war sie eine App aus dem Store).

1. **System → Appearance → Views:** den zweiten Knopf **Desktop** wählen. Die Ansicht wechselt sofort.
2. **Umsehen.** Leiste oben (Startmenü, CPU/RAM-Ringe, Netz, Glocke, Suche, Konto, Uhr), links die Symbole.
3. **Speicher** anklicken: Fenster mit dem Bereich selbst (keine Seite darin, öffnet sofort); *Laufwerke / Gesundheit / Snapshots* stehen als Leiste unter dem Titel. Fenster an der Titelleiste **verschieben**, an den Kanten **Größe ändern**, an den linken/rechten Rand ziehen (halbe Breite), nach oben (ganzer Bildschirm), Doppelklick auf den Titel, minimieren und über die Leiste zurückholen.
4. **Systemsteuerung** → *Netzwerk*: öffnet das Fenster *Einstellungen* beim Teil Netzwerk; *Zeit* danach nutzt dasselbe Fenster. Suche oben eintippen. Mehrere Fenster öffnen: jedes behält, was es zeigt.
4a. Symbol **Terminal**: Die Shell füllt das Fenster. **Task-Manager:** Auslastung und Status, live.
4b. Symbol einer **Web-App** anklicken (z. B. Webpad): Sie öffnet als Fenster im Desktop, nicht als Browser-Fenster. In **Dateien** eine Textdatei damit öffnen: ein zweites Fenster mit der Datei.
5. **Startmenü** → „proto“ eintippen → *Protokolle*.
6. **Konto (Buchstabe oben rechts) → Hintergrundbild:** ein Bild von der Box wählen, *Füllen/Einpassen/Kacheln* probieren, *ShareOS (Standard)* zurück.
7. **Konto → Hell/Dunkel umschalten:** Desktop und alle Fenster wechseln. Im Fenster *Einstellungen* die *Darstellung* ändern: der Desktop folgt.
8. Symbol auf eine andere Stelle ziehen, Seite neu laden (F5): Fenster, Plätze und Hintergrund sind wieder da – auch in einem anderen Browser mit demselben Konto.
9. **Konto → Klassische Ansicht:** normale Seite; zurück führt die Karte *Views* oder, mit *Show in the header*, das Desktop-Symbol oben rechts.
10. Als **Benutzer** (kein Admin) anmelden: Desktop mit *Mein ShareOS*, Dateien, Apps, Einstellungen.
11. Auf dem **Handy**: Fenster füllen den Bildschirm.

### Die Karte „Views“ (0.4.0-beta.6)

1. **System → Appearance → Views** auf einer neuen Box: *Classic* ist gewählt, beide Schalter sind an: Die Auswahl steht auf der Anmeldeseite, und der Kopf hat Knöpfe für die beiden anderen Ansichten.
2. **Show in the header** ausschalten: Die Knöpfe sind sofort weg. **Show on the login page** ausschalten und abmelden: keine Auswahl über *Log in*.
3. Mit beiden aus *Sidebar* wählen, ab- und wieder anmelden: Die Seitenleiste ist noch da – der Browser behält seine Ansicht.
4. Als **Benutzer** (kein Admin) anmelden: Die Auswahl steht unter *Settings*, ohne die beiden Schalter.
5. **Update einer Box mit der App „Desktop view“:** Nach dem Neustart steht die App weder unter *Apps → Installed* noch im Store, und der Desktop zeigt dieselben Fenster, Symbole und dasselbe Hintergrundbild wie vorher.

## 9b. Ansicht Seitenleiste (0.4.0-beta.6)

1. *System → Appearance → Views*: den dritten Knopf **Sidebar** wählen: Das Menü ist links, oben eine Leiste, kein Kopf, Hauptmenü oder Fuß mehr.
2. Alle Bereiche durchklicken: Die Seiten und ihre Unterseiten sind die der klassischen Ansicht. Die Leiste zeigt, wo man ist.
3. Der Knopf links in der Leiste klappt das Menü auf die Symbole ein; nach F5 bleibt es so.
4. *System → Appearance*: andere Akzentfarben, *Light*, *Glass* – Seitenleiste und Leiste ziehen mit. Schnellzugriffe stehen unten im Menü.
5. Mit *Show in the header* führen die Knöpfe in der Leiste zur klassischen Ansicht und zum Desktop, und beide haben einen zurück. Der Desktop hat die Einträge auf jeden Fall im Kontomenü.
6. Als **Benutzer** (kein Admin) anmelden: *My ShareOS*, Dateien, Apps, Einstellungen in der Seitenleiste.
7. Auf dem **Handy**: Das Menü kommt mit dem Knopf herein und schließt sich nach einem Klick.

## 10. App und Widgets

- **Als App:** Chrome und Edge bieten „App installieren“ nur über HTTPS mit einem vertrauenswürdigen Zertifikat an (z. B. Let's Encrypt, unter System → Netzwerk einspielen). Über http:// geht „Zum Startbildschirm hinzufügen“ (Lesezeichen-Symbol). Langes Drücken auf das App-Symbol zeigt die Kurzbefehle.
- **Widgets:** Unter **System → Allgemein → Status für Widgets** einschalten und die Adresse kopieren. Sie liefert JSON, z. B.:
  ```sh
  curl "http://<box>/cgi-bin/status?token=<token>"
  ```
  In KWGT (Android) kann man die Werte mit `$wg("<adresse>", json, ".volumes[0].used_pct")$` anzeigen. **Neuer Schlüssel** macht die alte Adresse ungültig.

## 11. Dateibrowser und eigene Darstellung

- **Admins:** Freigaben → **Dateien** zeigt alle eingehängten Laufwerke: Ordner anlegen, hochladen (auch per Ziehen), herunterladen, umbenennen, verschieben, kopieren, löschen.
- **Benutzer:** Im Benutzerkonto „Dateien“ einschalten. Dann gibt es in „Mein ShareOS“ den Reiter **Dateien** mit dem eigenen Ordner und den Freigaben, für die der Benutzer Rechte hat (ab 0.2.0-beta.6, siehe 14m).
- **Darstellung:** Benutzer mit Web-Zugang stellen unter **Darstellung** Hell/Dunkel und Akzentfarbe für sich ein (seit 0.3.0-beta.6 acht Farben, darunter Grau: Logo, Browser-Symbol und eine offene App ziehen mit). „Wie für alle“ nimmt wieder die Vorgabe des Admins.
- **Aussehen einer neuen Box** (ab 0.4.0-beta.7): dunkel, blau, *Glass*, auch auf der Anmeldeseite. Nach einem Update behält eine Box ihr Aussehen.
- **Stil Glass:** System → Appearance → **Style: Glass** – jede Seite (klassische und Desktop-Ansicht, Anmeldeseite) zeigt durchscheinende, unscharf hinterlegte Flächen über einem weichen Hintergrund, in Dunkel und Hell, mit denselben Elementgrößen und Ecken wie Classic; die Scanline-Option ist ausgeblendet. Zurück auf Classic: der alte Look, unverändert. Ein Benutzer kann einen eigenen Stil wählen; „Wie für alle“ folgt wieder dem Admin.
- Testidee: eine große Datei (z. B. 1 GB) hochladen und wieder herunterladen. Das darf nicht nach 60 s abbrechen.

## 12. Apps (Store)

- **APPS → Store → Jetzt aktualisieren** lädt den Katalog aus dem Repo [ShareOS-Apps](https://github.com/UniqueDroid/ShareOS-Apps). Bei **Webpad** auf **Installieren**: Die Box lädt das Paket, prüft die SHA-256-Summe und installiert es.
- **APPS → Installiert → Öffnen ↗** startet die App in einem neuen Tab auf Port **8081** (bzw. 8444 mit HTTPS). Das ist absichtlich eine andere Adresse als die Verwaltung.
- **Benutzer** legt fest, wem die App in „Mein ShareOS“ angezeigt wird (alle, einzelne Benutzer, Gruppen).
- **Hochgeladene App:** unter Store → *Paket installieren* eine `.sapp`-Datei hochladen (gebaut mit `tools/build.py` aus dem App-Repo). Sie wird als „hochgeladen – nicht geprüft“ markiert (englisch *uploaded – not checked*).
- **Weitere Quellen** (eigene Kataloge) unter APPS → Quellen.
- **Geplante Aufgaben** (ab beta.7, für Apps mit der Berechtigung `cron`): Der Installationsdialog nennt die Berechtigungen. **APPS → Installiert → Aufgaben** zeigt Zeitplan, an/aus und den letzten Lauf; *Jetzt ausführen*, danach zeigt *Protokoll* die Ausgabe. Ein geänderter Zeitplan bleibt nach einem App-Update erhalten. Prüfen mit `crontab -l` (Zeile `shareos-apps run-job`) und `ps` (die Aufgabe läuft als Benutzer `app-<id>`).

## 12a. Update ohne Internet

- Am PC aus einem Release `ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar` und die passende `.sha256` herunterladen.
- **System → Firmware → Firmware-Datei einspielen**: bei *Datei* die `.tar`, bei *Prüfsumme* die `.sha256` wählen, **Hochladen & prüfen**. Nach etwa einer halben Minute zeigt der Update-Bereich „<version> installieren“ mit „Hochgeladene Datei – geprüft …“.
- **Installieren**, danach **Jetzt neu starten** – wie beim Update von GitHub.
- Falsche `.sha256`, eine Datei für ein anderes Gerät oder eine beschädigte Datei werden mit einer Meldung abgelehnt.

## 12b. Signierte Releases

Ab der ersten Version mit Release-Schlüssel auf der Box (*System → Firmware* zeigt dann unter *Firmware-Datei einspielen* das Feld *Signatur (.sig, optional)*):

1. Update von GitHub auf ein neueres Release: Nach dem Download steht im Hinweis „… Die Signatur des ShareOS-Projekts ist gültig.“ **Installieren** geht wie bisher.
2. *Firmware-Datei einspielen* mit der `.tar` und ihrer `.sig` aus dem Release: derselbe Hinweis.
3. Die `.tar` ohne `.sig`: Im Hinweis steht „Nicht vom ShareOS-Projekt signiert.“; **Installieren** fragt zuerst *Unsignierte Firmware installieren?*. **Abbrechen** lässt alles, wie es ist.
4. Die `.tar` mit der `.sig` eines anderen Releases: abgelehnt („Die Signatur passt nicht zu dieser Datei.“).
5. Ein Release von vor der Signierung, in der Versionsliste gewählt: abgelehnt („Dieses Release ist nicht signiert – es wird nicht installiert.“); es lässt sich nur als Datei einspielen (Schritt 3).
6. Das Siegel: *Neueste* und die Versionen ab 0.3.0-beta.10 in der Liste tragen **SIGNIERT** (in der Liste ein Schild), ältere nicht. Nach einem Update von GitHub und dem Neustart trägt *Installiert* **SIGNIERT** (ab dem zweiten Update nach 0.3.0-beta.12 – die Version, die installiert, muss das Siegel kennen). Nach Schritt 3 und dem Neustart steht bei *Installiert* „Aus einer Datei ohne Signatur installiert“, ohne Siegel.
7. Am PC: `openssl dgst -sha256 -verify release.pub -signature ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar.sig ShareOS-<version>-DNS-320L-rev-Ax.sysupgrade.tar` gibt `Verified OK` aus (`release.pub` aus dem Repository, `src/shareos-core/etc/shareos/`).

## 13. Dateisysteme und USB-Laufwerke

- **Speicher → Assistent**: Im Schritt „Name“ gibt es je Laufwerk die Auswahl **ext4** (empfohlen, alle Funktionen), **Btrfs** (ohne Speicherlimit je Benutzer), **exFAT** und **NTFS** (auch an Windows/macOS lesbar; keine Rechte je Benutzer, kein Speicherlimit, keine persönlichen Ordner, keine Apps). Die Zusammenfassung zeigt das gewählte Dateisystem. Das gleiche Feld hat „Löschen & formatieren“ an einer Platte.
- **USB-Stick einstecken**: Er erscheint unter Speicher → Laufwerke als „USB · sdX“ und ist nach wenigen Sekunden unter `/mnt/usb-<name>` eingehängt (FAT32, exFAT, NTFS, ext4, Btrfs). Admins sehen ihn im Dateibrowser.
- **Sicher entfernen**: schreibt alles weg, hängt aus und schaltet den Stick ab. Danach kommt „sdX kann jetzt abgezogen werden“. Wird ein Stick ohne diesen Knopf abgezogen, räumt ShareOS den Einhängepunkt auf.
- **Formatieren** (am USB-Laufwerk): Name und Dateisystem wählen – **exFAT** (empfohlen), **FAT32**, **NTFS** oder **ext4**. Der Stick bekommt eine Partition (MBR), damit ihn jeder Rechner, jede Kamera und jeder Fernseher liest.
- Die Platten in den Schächten werden nie automatisch eingehängt; die USB-Funktionen fassen sie nicht an.

- **Zwei Platten:** Neben „Spiegel (RAID 1)“ und „zwei getrennte Laufwerke“ bietet der Assistent **RAID 0** und **JBOD** an; die Zusammenfassung zeigt die Größe (RAID 0: doppelte kleinere Platte, JBOD: beide zusammen). `cat /proc/mdstat` zeigt `raid0` bzw. `linear`.
- Dateisysteme **ext3**, **ext2** und **FAT32** sind auch für Platten wählbar (FAT32: Dateien höchstens 4 GB).
- **Spiegel reparieren:** Fehlt eine Platte des Spiegels (Karte: „eine Platte fehlt (U_)“) und steckt eine Platte im freien Schacht, löscht *Spiegel reparieren* diese Platte und nimmt sie auf; die Karte zeigt danach „Wiederherstellung … %“.
- **Spiegel nach einem Neustart (Platten, die nacheinander anlaufen, z. B. DNS-325):** mit vollständigem Spiegel mehrmals neu starten; jedes Mal zeigt `cat /proc/mdstat` `[2/2] [UU]` und `dmesg | grep md/raid1` „active with 2 out of 2 mirrors“, auch wenn die zweite Platte Sekunden später kommt (`dmesg | grep 'SATA link up'`). Mit einer gezogenen Platte wartet die Box bis zu 40 s, startet dann den Spiegel mit einer Platte und schreibt „RAID incomplete after 40s“ ins Protokoll (`grep shareos-storage /var/log/messages`).
- **Gesundheit (SMART):** *Speicher → Gesundheit* zeigt je Platte eine Karte. Bei einer gesunden Platte: *GUT*, „Keine Auffälligkeiten“, Temperatur, Betriebszeit, Sektoren 0. *Neu lesen* weckt eine schlafende Platte und liest neu. *Kurztest* startet den Selbsttest: Die Karte zeigt „Läuft – noch … %“ und *Test abbrechen*; nach etwa 2 Minuten (*Neu lesen*) steht beim letzten Test *OK*. Im Terminal: `smartctl -l selftest /dev/sda` zeigt denselben Test. *Alle Werte* öffnet die Tabelle der Attribute. Bei einer SSD: „Lebensdauer der SSD“ mit Balken. Zeitplan *Kurztest jeden Sonntag*: `grep smart-test /etc/crontabs/root` zeigt `30 3 * * 0 … smart-test short`; von Hand mit `shareos-storage smart-test short`, nach wenigen Minuten zeigt `grep shareos-storage /var/log/messages` „SMART short self-test started“.
- **Schlafende Platten (0.3.0-beta.8):** *Speicher → Einstellungen → PLATTEN ABSCHALTEN NACH* 10 Minuten setzen und *Speicher → Laufwerke* im Browser offen lassen. Nach 10 Minuten ohne Zugriff meldet `hdparm -C /dev/sda` `standby` und bleibt dabei, obwohl der Reiter weiter abfragt (vorher weckte jede Abfrage die Platten). Spätestens eine Minute später zeigt die *Übersicht* das Laufwerk mit gedimmtem Punkt und *SCHLÄFT*; eine USB-Platte zeigt nie *SCHLÄFT*.

## 14. Zeit und Sprachen

- **System → Zeit:** Die Uhr der Box läuft live in ihrer Zeitzone. Zeitzone ändern, NTP aus- und einschalten, eigene Zeitserver eintragen (z. B. `fritz.box`), *Jetzt abgleichen*. Mit NTP aus lässt sich die Uhr von Hand stellen oder die Zeit des Browsers übernehmen. Protokolle zeigen danach die Ortszeit.
- **System → Darstellung → Sprache:** 11 Sprachen (Englisch, Deutsch, Chinesisch, Hindi, Spanisch, Französisch, Arabisch, Bengalisch, Portugiesisch, Russisch, Griechisch). Arabisch stellt die Seite auf rechts-nach-links um. Die Übersetzungen außer Deutsch/Englisch sind maschinell – Fehler bitte melden.

## 14a. Dateien in Apps öffnen

- **Webpad 1.1** installieren (Store). Im Dateibrowser steht bei einer `.txt`-Datei **Webpad ↗**; darauf (oder auf den Dateinamen) klicken: Webpad öffnet sich in einem eigenen Fenster mit der Datei.
- Etwas ändern, **Ctrl+S**: Meldung „gespeichert“; der Dateibrowser zeigt neue Größe und Zeit. Besitzer und Rechte der Datei bleiben.
- Aussehen: in ShareOS Hell/Dunkel, die Akzentfarbe oder den Stil (Classic/Glass) wechseln – eine offene App zieht mit.
- Benutzer mit persönlichem Ordner können das genauso mit ihren Dateien.

- **Name und Symbole (beta.10):** ShareOS über die IP öffnen (`https://10.241.1.106`). Unter **Apps → Installiert** haben Webpad und WebTerm ihr Symbol. **Öffnen** startet die App unter dem Namen des Zertifikats (`https://shareos.skynet.lan:8444/…`), ohne Zertifikatswarnung. **System → Netzwerk → Name der Box für Links** zeigt den Namen aus dem Zertifikat als Vorschlag; ein eigener Name wird dort gespeichert, leer = automatisch.

- **Spulen (beta.11):** Eine große MP3- oder MP4-Datei im Dateibrowser mit **WinWeb Player ↗** öffnen: Sie startet sofort, der Schieberegler springt an jede Stelle.

- **Dateizugriff für Apps (beta.11):** ShareCommander 1.1 und Webpad 1.3 aus dem Store installieren – vor dem Installieren steht „Zugriff auf Dateien“. ShareCommander öffnen: das rechte Panel zeigt `BOX:// <Volume>`. Eine Datei aus dem linken Panel (Browser) mit **F5** auf die Box kopieren, **F7** Ordner anlegen, **F2** umbenennen, **Entf** löschen – alles erscheint im ShareOS-Dateibrowser. Eine Textdatei der Box mit **F4** in Webpad öffnen, ändern, Strg+S: die Datei auf der Box ist geändert. In Webpad *Datei → Auf der Box speichern…* testen. Als Benutzer ohne persönlichen Ordner zeigt ShareCommander nur das Browser-Dateisystem.

## 14b. Meldungen

- **System → Meldungen**: E-Mail (Mailserver, STARTTLS/SSL, Benutzer, Passwort, Absender, Empfänger) und/oder Push (ntfy: `https://ntfy.sh/<thema>`, das Thema in der ntfy-App abonnieren; Gotify: Server und App-Token; Webhook). **Speichern**, dann **Testnachricht** – sie muss ankommen.
- Eine Meldung auslösen: eine Platte des Spiegels ziehen (oder auf eine echte warten) – innerhalb von 10 Minuten erscheint „RAID md0 unvollständig“, oben steht „1 MELDUNG“, und sie wird verschickt. Nach der Reparatur erscheint sie als erledigt.
- Von Hand prüfen: `shareos-notify check`, Liste: `shareos-notify list`.
- **Sprache (0.4.0-beta.7):** im Terminal `shareos-notify send warn storage demo vol-full name=demo used=91`. *System → Meldungen* zeigt *Laufwerk „demo“ zu 91 % voll*. Unter *System → Darstellung* eine andere Sprache wählen (Französisch, Chinesisch …): Nach höchstens einer Minute stehen diese Meldung, ihr Text und alle anderen in dieser Sprache, ebenso E-Mail und Push (**Testnachricht**). Zurück auf die eigene Sprache, dann die Meldung entfernen: `shareos-notify clear demo`.

## 14c. Neu in beta.12

- **Terminal:** System → Terminal → *Terminal öffnen*: eine Shell als root erscheint im Fenster (z. B. `uptime`, `tail /var/log/messages`). *Beenden* oder Seite verlassen beendet sie.
- **Bereiche:** System → Darstellung → Bereiche: *Cloud* ausschalten – der Reiter CLOUD verschwindet, geplante Cloud-Aufträge laufen nicht mehr. Wieder einschalten.
- **Telegram:** System → Meldungen → Push → Dienst *Telegram (Bot)*: Bot-Token von @BotFather eintragen, speichern, dem Bot schreiben, *Chat-ID suchen*, speichern, *Testnachricht*.
- **Cloud:** Cloud → Konto hinzufügen → *Google Drive*: „Bei Google Drive anmelden ↗“, anmelden, die Adresse aus der Browserzeile (http://127.0.0.1:53682/…) einfügen, *Übernehmen*, *Hinzufügen*, *Prüfen*.
- **Sprache:** System → Darstellung → Sprache *English*: alle Seiten durchklicken – es sollte kein Deutsch mehr zu sehen sein (sonst Bildschirmfoto an Claude).

## 14d. System-Apps (0.2.0-beta.1)

1. Apps → Store → *Paket installieren*: `nano-8.7.0.sapp` wählen, *Hochladen & installieren*. Genauso `htop-3.4.1.sapp`.
2. Apps → Installiert: beide mit dem Kennzeichen „System-App · Terminal“ und dem Knopf *Terminal* (kein *Öffnen*, kein *Benutzer*).
3. System → Terminal zeigt „Aus System-Apps: nano · htop“. *Terminal öffnen*:
   - `htop` – Prozesse, CPU und Speicher erscheinen farbig; beenden mit `q`.
   - `nano /tmp/test.txt` – etwas tippen, speichern mit Strg+O, Enter, beenden mit Strg+X; `cat /tmp/test.txt`. Umlaute (äöü) müssen richtig aussehen.
   - `which nano` → `/opt/shareos/bin/nano`.
4. Dasselbe per SSH (`ssh root@<box>`, dann `htop`).
5. Firmware-Update (oder Neustart): nano und htop sind noch da.
6. Apps → Installiert → htop → *Entfernen*: `htop` im Terminal → „not found“.

## 14e. Apps je Konto und Dateien der Box (0.2.0-beta.1)

1. Webpad 1.4 und WinWeb Player 1.1 installieren (Store oder die `.sapp`-Dateien).
2. Als **root**: Webpad öffnen, „Geheimnis von root“ tippen, Fenster schließen.
3. Abmelden, als **Benutzer** (mit Web-Zugang) anmelden, Webpad aus *Mein ShareOS* öffnen: Der Text von root ist **nicht** da. Etwas tippen, schließen.
4. Wieder als root: Webpad zeigt „Geheimnis von root“.
5. WinWeb Player → **+ Von der Box**: ein Dialog mit deinen Ordnern (Benutzer: persönlicher Ordner; root: Volumes und USB-Laufwerke). Einen Ordner mit MP3s wählen, mehrere mit Strg+Klick markieren, *Öffnen*: Sie stehen in der Playlist, spielen sofort, der Schieberegler spult. **+ Vom Rechner** geht weiterhin.
6. WebTerm: `webpad <datei>`, während Webpad geschlossen ist – Webpad öffnet sich in einem **eigenen Fenster** (kein Tab) mit der Datei.
7. System → Terminal über **HTTPS** (`https://<box>/`): Die Shell erscheint (kein „Press ↵ to Reconnect“).

## 14f. Feature Lock (0.2.0-beta.2)

1. Alle Seiten durchklicken: alles wie vorher, die Seiten erscheinen schneller (vor allem *Apps*, *System → Dienste*, die Übersicht nach dem Anmelden).
2. Apps → Store → *Jetzt aktualisieren*: Die Oberfläche bleibt bedienbar, während der Store seine Quellen fragt; die Liste aktualisiert sich von selbst.
3. System → Terminal über HTTPS: funktioniert (jetzt mit mbedtls statt OpenSSL).
4. Bei Bedarf `strace-6.19.0.sapp` und `iperf3-3.20.0.sapp` installieren: `strace -V`, `iperf3 -s` im Terminal.
5. Zeitzone, Zertifikat (System → Allgemein), Benutzer und Speichergrenzen, Meldungen: unverändert.

Telegram (14c) wurde am 20.10.2026 auf der echten Box getestet: Bot, Chat-ID und Testnachricht funktionieren.

## 14g. Modelle (0.2.0-beta.3)

Auf dem DNS-320L muss alles wie vorher funktionieren:
1. System → Über: Gerät „D-Link DNS-320L rev A“, Firmware-Name `DNS-320L-rev-Ax`, kein „noch ungetestet“.
2. System → Terminal: `shareos-boardinfo` zeigt `BOARD_ID="dns320l"`, `BOARD_CONTROL="mcu"`; `cat /tmp/sys/board.env`.
3. Lüfter-Voreinstellungen, Temperatur, Status-LED, Platten-LEDs, Ein/Aus-Taster, Reset- und USB-Taste, Uhrzeit nach Neustart ohne Netzwerk – wie vorher.
4. System → Firmware → *Firmware-Datei installieren* mit `ShareOS-<ver>-DNS-325-rev-Ax.bin`: abgelehnt (Meldung „the file is for another device …“).
5. Ein Update von GitHub nimmt die `DNS-320L-rev-Ax`-Dateien.

Andere Modelle: [GERAETE.md](GERAETE.md) (Anleitung für Tester).

## 14h. Transmission je Benutzer (0.2.0-beta.4)

Braucht ein Laufwerk (Speicher) und die Dateien `transmission-daemon-4.1.0.sapp` (Release der Firmware) und `transmission-1.1.0.sapp` (App-Store oder Release von ShareOS-Apps).

1. Apps → Store → *Paket installieren*: `transmission-daemon-4.1.0.sapp`, danach `transmission-1.1.0.sapp` (oder Transmission aus dem Store). Der Installationsdialog zeigt „Eigene Torrents (Transmission)“.
2. Als **root**: Transmission öffnen. Nach ein paar Sekunden „● Verbunden“; *Einstellungen* zeigt den Download-Ordner `daten/Downloads` (dein Laufwerk) und den Peer-Port 51413.
3. *+ Torrent* → Link: ein Magnet-Link (z. B. einer Linux-ISO), *Durchsuchen* → Ordner wählen, *Hinzufügen*: der Download landet in diesem Ordner.
4. Als **Benutzer** mit Weboberfläche und Dateibrowser anmelden, Transmission unter *Mein ShareOS* öffnen: leere Liste (die Torrents von root sind nicht da), Download-Ordner „Mein Ordner/Downloads“. Einen Torrent hinzufügen: die Dateien gehören dem Benutzer (Dateibrowser).
5. Im Terminal: `ps | grep transmission-daemon` – ein Dienst je Konto (root und der Benutzer); `ls /tmp/shareos-transmission/`.
6. Box neu starten: die Torrents laufen von selbst weiter, ohne die App zu öffnen.
7. Apps → Installiert → transmission-daemon → *Entfernen*: die Dienste halten an, die App meldet „Der Transmission-Dienst ist nicht installiert“. Die Downloads bleiben.

## 14i. Medien umwandeln mit FFmpeg (0.2.0-beta.5)

Braucht ein Laufwerk, ein paar Medien darauf (ein Video, z. B. `.mkv` oder `.mp4`, und ein Musikstück) und die Dateien `ffmpeg-6.1.5.sapp` (Release der Firmware) und `mediatranscoder-1.0.0.sapp` (App-Store oder Release von ShareOS-Apps).

1. Apps → Store: MediaTranscoder installieren (holt die System-App `ffmpeg` mit) – oder per *Paket installieren* erst `ffmpeg-6.1.5.sapp`, dann `mediatranscoder-1.0.0.sapp`. Der Installationsdialog zeigt die Berechtigung „Medien umwandeln (FFmpeg)“.
2. Als **root** MediaTranscoder öffnen: oben rechts „FFmpeg bereit“.
3. *Datei wählen …* → ein Video: Länge, Größe, Video- und Tonspuren erscheinen; voreingestellt ist *Container wechseln* nach MP4 (bei einer MP4-Datei MKV). *Umwandeln starten*: der Auftrag läuft mit Fortschritt, die neue Datei liegt im selben Ordner und spielt im WinWeb Player (*Im WinWeb Player abspielen*).
4. *Audio umwandeln / herausholen*, Format MP3, 192 kbit/s, *Ausschnitt* ab `00:01:00`, Länge `30`, Zielordner ändern: eine 30 s lange MP3-Datei im gewählten Ordner. Dauert auf der Box etwa so lange wie das Stück selbst oder weniger.
5. Einen langen Auftrag starten und *Abbrechen*: Status „abgebrochen“, keine (halbe) Datei im Ordner (auch keine versteckte `.name.<id>.mp3`).
6. Denselben Dateinamen noch einmal: Meldung „Eine Datei mit diesem Namen gibt es im Zielordner schon.“ – nichts wird überschrieben.
7. Als **Benutzer** mit Weboberfläche und Dateibrowser: MediaTranscoder unter *Mein ShareOS*, nur der eigene Ordner ist wählbar, die Aufträge von root sind nicht zu sehen; das Ergebnis gehört dem Benutzer (Dateibrowser).
8. Im Terminal während eines Auftrags: `ps | grep ffmpeg` – läuft mit `nice` 19; `ls /tmp/shareos-media/jobs/`.
9. Apps → Installiert → ffmpeg → *Entfernen* (fragt, weil MediaTranscoder sie braucht): laufende Aufträge brechen ab, die App meldet „FFmpeg fehlt“.

**Store-Rubriken und Bash (0.2.0-beta.5):** Apps → Store: unter „Verfügbare Apps“ die Rubriken (Medien, Netzwerk, Werkzeuge, System …) mit Anzahl; ein Klick zeigt nur diese Rubrik, *Alle* wieder alles; „Suchen …“ filtert beim Tippen. Bash aus dem Store (Rubrik Werkzeuge) installieren, im Terminal `bash`, dann `echo $BASH_VERSION` → `5.2.37…`, `exit`.

## 14j. Snapshots (0.2.0-beta.6)

Braucht zwei Laufwerke mit ext4 oder Btrfs (z. B. die Platte und eine USB-Festplatte) und eine Freigabe mit ein paar Dateien.

1. Speicher → **Snapshots** → *Neuer Snapshot-Auftrag*: Name `fotos`, *Was sichern* = die Freigabe, *Ziel-Laufwerk* = das andere Laufwerk, *Täglich* 03:15, Behalten 3 · 7 · 4 · 6, Ausnahme `*.tmp` → *Speichern*. Ein Laufwerk mit FAT32/exFAT ist als Ziel ausgegraut.
2. *Jetzt sichern*: „läuft“, danach „OK“ mit Anzahl der Dateien und der Größe. Der erste Snapshot kopiert alles – bei vielen GB dauert das (Platte → Platte etwa so lange wie Kopieren).
3. In der Freigabe eine Datei ändern, eine löschen, eine neue anlegen; *Jetzt sichern*: „N geändert“ ist klein, der zweite Snapshot geht schnell.
4. *Snapshots (2)* → beim älteren *Im Dateibrowser öffnen*: die gelöschte Datei ist dort, mit dem alten Inhalt der geänderten. Datei zurück in die Freigabe kopieren.
5. Im Terminal: `du -sh /mnt/<ziel>/Snapshots/fotos/*` – der zweite Snapshot belegt fast nichts (Hardlinks); `ls -ld /mnt/<ziel>/Snapshots` → `drwx------ root`.
6. Einen großen Ordner sichern, nach ein paar Sekunden *Stopp*: „abgebrochen“; das nächste *Jetzt sichern* macht weiter.
7. *Protokoll* am Auftrag, während er läuft: Die kopierten Dateien erscheinen Zeile für Zeile, und die Ansicht bleibt am Ende; wer hochscrollt, bleibt an seiner Stelle. Nach dem Ende: die Zusammenfassung von rsync. *Herunterladen* liefert das ganze Protokoll als `snapshots-fotos.log`. Ziel-USB-Platte abziehen, *Jetzt sichern*: „Fehler“ und eine Meldung (Glocke, E-Mail/Push falls eingerichtet).
8. `cat /etc/crontabs/root`: eine Zeile `15 3 * * * /usr/sbin/shareos-snapshot run fotos`. Am nächsten Morgen ist der Snapshot von 3:15 da.
9. *Entfernen* → „Snapshots auch löschen?“ → *Snapshots löschen*: Auftrag und Ordner sind weg.

## 14k. Medienserver (0.2.0-beta.6)

Braucht ein Laufwerk mit einer Freigabe mit Musik (MP3/FLAC) und einer mit Videos (MP4/MKV) und die Datei `minidlna-1.3.3.sapp` (Release der Firmware; oder MiniDLNA aus dem Store). Dazu ein Fernseher oder VLC im selben Netzwerk.

1. Dienste → **Medienserver**: ohne System-App der Hinweis mit *Im Store installieren*. MiniDLNA installieren (Store oder *Paket installieren*).
2. *Einstellungen*: Musik-Freigabe → „nur Musik“, Video-Freigabe → „nur Videos“, Name z. B. „Wohnzimmer“, *Medienserver eingeschaltet* → *Speichern*: „läuft“, „liest Ordner ein …“, die Zahlen steigen.
3. VLC (Ansicht → Wiedergabeliste → Lokales Netzwerk → Universal Plug'n'Play) oder der Fernseher (Quellen/Medienserver): „Wohnzimmer“ erscheint, Musik und Videos spielen, im Video spulen.
4. Neue Datei in die Musik-Freigabe kopieren: nach kurzer Zeit zählt „Musikstücke“ eins mehr, ohne Neustart.
5. Dienste → Status: „Medienserver (DLNA)“ läuft; Box neu starten: der Server startet von selbst und liest nicht alles neu (die Bibliothek liegt in `/mnt/<laufwerk>/.shareos/minidlna`).
6. *Alles neu einlesen*: „liest Ordner ein …“, danach dieselben Zahlen.
7. Ausschalten → *Speichern*: Fernseher/VLC sehen den Server nicht mehr (nach einigen Minuten).
8. Apps → Installiert → minidlna → *Entfernen*: der Server hält an, die Seite zeigt wieder den Hinweis.

## 14l. VPN mit NetTunnel (Client und Server) und Anzeigen im Kopf (0.2.0-beta.6)

Braucht ein OpenVPN-Profil (`.ovpn`, z. B. vom Router im Büro oder von einem VPN-Anbieter) mit eingebetteten Zertifikaten, die Datei `openvpn-2.6.20.sapp` (Release der Firmware) und NetTunnel (Store oder `nettunnel-1.0.0.sapp`).

1. Als **root**: Apps → Store → NetTunnel installieren (holt `openvpn` mit). NetTunnel öffnet sich in der Oberfläche.
2. *Vom Computer …* → das `.ovpn`: Name übernehmen; fragt das Profil nach Anmeldung, Benutzername/Passwort eintragen → *Einspielen*. Stand im Profil z. B. ein `up`-Skript, meldet NetTunnel „Entfernt: up“.
3. *Verbinden*: nach ein paar Sekunden „VPN verbunden“ mit Tunnel-Adresse; oben im Kopf der ShareOS-Oberfläche der Chip **VPN · 10.x.x.x**, ein Klick öffnet NetTunnel.
4. Im Terminal: `ip addr show tun0`, `ip route` – mit „Gesamten Verkehr der Box durch den Tunnel“ zwei Routen `0.0.0.0/1` und `128.0.0.0/1` über tun0; ohne nur die Netze des VPN. Ein Rechner im VPN-Netz ist per `ping` erreichbar.
5. *Bearbeiten* → *Beim Start der Box verbinden* → Box neu starten: die Verbindung steht nach etwa einer halben Minute von selbst.
6. Ein Profil mit `ca /pfad/ca.crt` statt `<ca>…</ca>`: „Das Profil verweist auf Dateien …“. Ein Server-Profil: abgelehnt.
7. Als **Benutzer** (kein Admin): NetTunnel ist nicht sichtbar bzw. meldet „nur für Administratoren“.
8. Transmission eines Benutzers lädt etwas herunter → im Kopf **TORRENT · ↓ 1** (ab 0.2.0-beta.7 nur, solange etwas geladen oder hochgeladen wird; pausiert: kein Chip) (Admin: der eigene Dienst; Benutzer: in „Mein ShareOS“). System → Darstellung → *Anzeigen im Kopf*: Häkchen weg → der Chip verschwindet (nur in diesem Browser).
9. Apps → Installiert → openvpn → *Entfernen*: die Verbindung endet, der Chip geht.

**Server-Modus** (von unterwegs ins Heimnetz; braucht ein Handy mit der App „OpenVPN Connect“ und mobile Daten statt WLAN):

10. openvpn wieder installieren, NetTunnel → *Box als Server*. Adresse im Internet (DynDNS-Name des Routers), Port 1194, UDP, VPN-Netz 10.8.0.0, *Server eingeschaltet* → *Speichern*: beim ersten Mal dauert es etwas (Zertifikate), dann „läuft“; im Kopf **VPN-SERVER · 0 Geräte**. VPN-Netz = Heimnetz (z. B. 192.168.1.0): abgelehnt.
11. Im Router die Portfreigabe aus dem Hinweis einrichten (UDP 1194 → IP der Box).
12. Name `handy-test` → *Gerät hinzufügen*: `ShareOS-handy-test.ovpn` wird heruntergeladen. Aufs Handy bringen (oder *Auf der Box speichern* und am Handy aus der Freigabe holen), in OpenVPN Connect importieren, WLAN aus, verbinden.
13. In NetTunnel steht das Gerät als „verbunden“ mit VPN-Adresse 10.8.0.2 und Datenmenge; der Chip zeigt **1 Gerät**. Am Handy im Browser `http://10.8.0.1` → die ShareOS-Oberfläche.
14. *Auch das Heimnetz erreichbar machen* + im Router die statische Route 10.8.0.0/24 → IP der Box: am Handy ist der Router (z. B. `http://192.168.1.1`) erreichbar.
15. Gerät *Entfernen*: die Verbindung am Handy bricht ab und kommt nicht wieder. Box neu starten: der Server läuft wieder von selbst.

## 14m. Freigaben nach Rechten – auch für Apps und Linux (0.2.0-beta.6)

Braucht ein Laufwerk mit ext4 oder Btrfs, die Benutzer **anna** und **lisa** (Rolle Benutzer, „Dateien“ eingeschaltet) und ShareCommander 1.3 (Store).

1. Freigaben → neue Freigabe `fotos`: anna *lesen & schreiben*, lisa *nur lesen*, ein paar Dateien hineinkopieren.
2. Als **anna** anmelden → *Mein ShareOS* → **Dateien**: Auswahl „Persönlicher Ordner“ und „fotos“. In `fotos` einen Ordner anlegen: klappt.
3. Als **lisa**: „fotos (nur lesen)“; *Neuer Ordner*, *Hochladen*, *Umbenennen*, *Löschen* sind ausgegraut, herunterladen geht.
4. lisa öffnet **ShareCommander**: links der persönliche Ordner, rechts „🔒 fotos (nur lesen)“. **F7** in fotos: „nur lesen – hier darfst du nichts ändern“. Kein `/etc` mehr im Browser-Speicher.
5. Ein Benutzer ohne Recht an `fotos` sieht die Freigabe nirgends.
6. Ein Benutzer ohne „Dateien“: ShareCommander zeigt den Hinweis „Kein Zugriff auf die Ordner der Box …“ statt stillschweigend nur den Browser-Speicher.
7. Linux-Ebene im Terminal (als root): `getfacl /mnt/<laufwerk>/<fotos-ordner>` zeigt `user:anna:rwx`, `user:lisa:r-x`, `other::---`. `su -s /bin/sh lisa -c 'touch /mnt/<laufwerk>/<fotos-ordner>/x'` → „Permission denied“.
8. Per SMB vom Rechner: lisa kann lesen, nicht schreiben; anna beides; neue Dateien von anna kann lisa öffnen.
9. Rechte ändern (lisa entfernen) → nach kurzer Zeit (bei vielen Dateien etwas länger, es läuft im Hintergrund) hat lisa keinen Zugriff mehr, auch nicht auf Unterordner.
10. Per SMB, Zugriff über eine Gruppe: lisa in eine Gruppe `familie` aufnehmen, die Freigabe `fotos` nur der Gruppe (`@familie`) geben und lisa dort als Benutzer entfernen. Am Mac (Finder) als lisa anmelden: die Freigabe öffnet sich (vor ksmbd-tools 3.5.3 meldete der Finder „Das Original wurde nicht gefunden“).
## 14n. Tailscale und große System-Apps auf dem Laufwerk (0.2.0-beta.7)

Braucht ein Tailscale-Konto (kostenlos), ein Handy oder einen Rechner mit Tailscale und die Datei `tailscaled-<version>.sapp` (Release der Firmware) sowie eine App mit der Berechtigung `tailscale` (ShareOS-Apps).

1. Vor dem Update im Terminal `df -h /` merken. Nach dem Update (Neustart) zieht die Box große System-Apps (FFmpeg, Transmission, MiniDLNA, OpenVPN) aufs Laufwerk: `ls -l /opt/shareos/sysapps` zeigt bei ihnen `-> /mnt/<laufwerk>/.shareos/sysapps/…`, nano/htop/bash bleiben Ordner. `df -h /` zeigt mehr frei. Transmission, Medienserver und VPN laufen wie vorher.
2. Apps → Store → System-Apps → **tailscaled** installieren: `ls -l /opt/shareos/sysapps/tailscaled` ist ein Link aufs Laufwerk, `df -h /` ändert sich kaum. Ohne weiteres Zutun läuft der Dienst: `ps | grep [t]ailscaled` (ab 0.2.0-beta.9).
3. Die Tailscale-App öffnen → *Verbinden*: Es erscheint ein Anmelde-Link (bzw. QR-Code). Am Handy öffnen, mit dem Tailscale-Konto bestätigen. Nach ein paar Sekunden „verbunden“, im Kopf **TAILSCALE · 100.x.y.z**.
4. Am Handy (mobile Daten, WLAN aus, Tailscale an): `http://100.x.y.z` → die ShareOS-Oberfläche; Freigaben per SMB über `\\100.x.y.z`.
5. Im Terminal: `ip addr show tailscale0`; `TS_BE_CLI=1 tailscaled --socket=/tmp/shareos-tailscale/tailscaled.sock status` listet die Geräte. `ps` zeigt `tailscaled`, `cat /proc/$(cat /tmp/shareos-tailscale/pid)/status | grep VmRSS` – unter etwa 60 MB.
6. Box neu starten: nach etwa einer Minute ist sie von selbst wieder im Tailnet.
7. In der App *Trennen*: der Chip zeigt „getrennt“; *Abmelden*: die Box verschwindet aus dem Tailnet (Admin-Konsole von Tailscale).
8. Apps → Installiert → tailscaled → *Entfernen*: der Dienst hält an, der Ordner auf dem Laufwerk ist weg.

## 14o. Apps in der Seite (0.2.0-beta.7)

1. Apps → Installiert → NetTunnel → *Öffnen*: Statt „INSTALLIERTE APPS“ steht oben „NETTUNNEL“, darunter die App in voller Breite; die Adresse ist `#/apps/run/nettunnel`. Kein Kasten über der Seite.
2. Ein paar Sekunden warten (die Oberfläche aktualisiert sich): NetTunnel bleibt, wie es ist (kein Neuladen).
3. *In eigenem Fenster ↗*: NetTunnel öffnet sich in einem eigenen Fenster (ohne Tabs und Adresszeile), die Seite springt zurück zur Liste.
4. Bei NetTunnel die Auswahl auf *Eigenes Fenster*: *Öffnen* öffnet jetzt ein Fenster. Zurück auf *In der Seite*.
5. Webpad (ohne `embed`) → *Öffnen ↗*: ein eigenes Fenster, kein neuer Tab.
6. Als Benutzer in „Mein ShareOS“: eine App mit `embed` öffnet sich in der Seite (`#/app/<id>`), ✕ führt zurück.

## 14w. Papierkorb im Dateibrowser (0.2.0-beta.12)

1. *Freigaben → Dateien* (oder als Benutzer *Mein ShareOS → Dateien*): eine Datei und einen Ordner auswählen, *Löschen* → der Dialog sagt „in den Papierkorb“, die Einträge verschwinden aus der Liste.
2. *Papierkorb*: beide Einträge mit Herkunft und Zeit. Einen auswählen → *Wiederherstellen*: wieder im ursprünglichen Ordner. Gibt es dort inzwischen eine Datei mit dem Namen, kommt sie als `name (2).ext` zurück.
3. *Endgültig löschen* / *Papierkorb leeren* löschen für immer. Im Terminal: `ls -la /mnt/<laufwerk>/home/<benutzer>/.shareos-trash/` (persönlicher Ordner) oder `ls -la /mnt/<laufwerk>/<freigabe-ordner>/.shareos-trash/`.
4. Unter dem Dateibrowser (Admins): Papierkorb ausschalten → *Löschen* löscht wieder sofort (roter Dialog). Tage: 7–90 oder nie; ältere Einträge verschwinden, wenn dieser Papierkorb das nächste Mal geöffnet oder benutzt wird.
5. Über SMB vom PC gelöschte Dateien sind sofort weg (der Ordner `.shareos-trash` ist versteckt; bitte nicht anfassen).
## 14x. USB-Kopie mit der USB-Taste (0.2.0-beta.12)

1. *Speicher → Einstellungen → USB-Taste*: Häkchen, Ziel-Laufwerk (z. B. `daten`), Ordner `USB-Kopien`, *Speichern*.
2. USB-Stick mit ein paar Dateien einstecken. USB-Taste kurz drücken: Die USB-Lampe blinkt; danach kommt die Meldung „USB-Kopie fertig“ mit der Zahl der Dateien. `ls /mnt/daten/USB-Kopien/` zeigt `2026-…_…-<Stick-Name>` mit den Dateien. Der Stick bleibt eingehängt.
3. Noch einmal drücken: ein zweiter Ordner, der erste bleibt unberührt.
4. Taste 3 s oder länger halten: Der Stick wird ausgeworfen (wie bisher).
5. *Jetzt kopieren* auf der Seite macht dasselbe. Ein Stick, der größer ist als der freie Platz: Meldung „Zu wenig Platz“, nichts kopiert.
6. Häkchen weg: Kurz drücken wirft wieder nur aus.

## 14v. Mein ShareOS, „Teilen mit“, Dateidialog mit Freigaben (0.2.0-beta.11)

1. Als normaler Benutzer anmelden: Die Reiter heißen *MEIN SHAREOS*, (*DATEIEN*,) *EINSTELLUNGEN*. *Einstellungen* zeigt links die Darstellung und rechts *Passwort ändern*; das Ändern funktioniert wie bisher. Die alte Adresse `#/appearance` öffnet *Einstellungen*.
2. *Mein ShareOS*: *SPEICHER* ist eine Tabelle über die ganze Breite – je Laufwerk eine Zeile mit Inhalt (persönlicher Ordner, Freigaben), eigenem Verbrauch, Limit, Balken und freiem Platz. Mit Limit zeigt der Balken den Anteil am Limit, ohne Limit die Belegung des Laufwerks.
3. „Teilen mit“ (Android, Chrome, Oberfläche mit vertrauenswürdigem Zertifikat geöffnet, z. B. `https://shareos.skynet.lan`): Menü ⋮ → *App installieren*. Dann in der Galerie ein Foto teilen → *ShareOS*. ShareOS öffnet sich; nach der Anmeldung (falls nötig) meldet ein Hinweis „1 Datei(en) in „Geteilt“ …“ und der Dateibrowser zeigt `Persönlicher Ordner / Geteilt`. Im Terminal: `ls -la /mnt/<laufwerk>/home/<benutzer>/Geteilt/` – die Datei gehört dem Benutzer, der Ordner hat `drwx------`.
4. Dasselbe Foto noch einmal teilen: Es kommt als `name (2).jpg` an. Einen Link aus dem Browser teilen: Es entsteht `Link <Datum Uhrzeit>.txt` mit der Adresse.
5. Konto ohne persönlichen Ordner: Teilen meldet „no personal folder“; das Geteilte wird verworfen und kommt bei der nächsten Anmeldung nicht wieder.
6. Dateidialog einer App für ein Konto **ohne** *Dateien* (z. B. Webpad → *Öffnen*): Die Ordnerauswahl zeigt zuerst *App-Daten*, dann *Mein Ordner* und die Freigaben des Benutzers; Freigaben nur zum Lesen sind markiert und fehlen beim Speichern. Die App legt ihre eigenen Dateien weiter in *App-Daten* ab.

## 14zzf. Scanner, Sensoren, Time Machine, Quick links (0.4.0-beta.5)

1. **Kernel:** Nach dem Update zeigt *Overview* (oder `uname -r`) Linux 6.18.70. Auf der DNS-323 schreibt dieses Update auch Kernel und Startsystem in den Flash (bis zu zehn Minuten, nicht vom Strom trennen); danach zeigt `cat /overlay/start-rev` eine 4.
2. **Freigaben nach dem Update:** Eine Freigabe vom Rechner aus öffnen, eine Datei hin und zurück kopieren, einen Ordner umbenennen, die Datei löschen. Der SMB-Server hat sich für alle Freigaben geändert. Danach eine neue Freigabe auf einem mit *New folder* angelegten Ordner machen – auch in einem persönlichen Ordner – und als Benutzer mit Schreibrecht eine Datei dorthin kopieren.
3. **Terminal:** `mkdir /tmp/Größe`, dann `ls /tmp` – der Name erscheint mit Umlaut.
4. **Quick links:** Unter *System → Appearance → Quick links* bis zu drei Seiten und einen Stil wählen. Sie stehen rechts im Hauptmenü, in einem schmalen Fenster nur mit ihren Symbolen.
5. **Scanner im Netzwerk:** *Services → Scanners* findet ein Multifunktionsgerät mit eSCL/AirScan oder nimmt seine Adresse; *Scan* legt eine Seite als PDF in eine Freigabe. Dafür ist keine App nötig.
6. **USB-Scanner:** Die System-App *scanner* installieren, den Scanner anstecken und unter *Services → Scanners* einschalten. Auf der Seite scannen; unter Windows 10/11 mit *Gerät hinzufügen* einrichten (das Netzwerk muss auf *Privat* stehen).
7. **MQTT:** Die System-App *mosquitto* installieren, den Broker unter *Services → MQTT* einschalten und ein Gerät `room1` mit Passwort anlegen. Einen Wert senden, eine Minute warten, einen zweiten senden:
   `/opt/shareos/bin/mosquitto_pub -h 127.0.0.1 -p 1883 -u room1 -P <Passwort> -t sensors/room1/temperature -m 21.5`
   Unter *VALUES* erscheint er. Mit falschem Passwort wird der Befehl abgewiesen.
8. **Verlauf:** Die Box neu starten, dann `shareos-sensors list` – der letzte Wert ist noch da. Die App *SensorBoard* aus dem Store zeigt ihn als Kurve.
9. **Time Machine** (experimentell; eine andere Sicherung des Macs behalten): Eine Freigabe anlegen, „Time Machine: Macs can back up to this share“ ankreuzen und sie auf dem Mac unter *Systemeinstellungen → Allgemein → Time Machine* hinzufügen. Dort eine Obergrenze für den Speicherplatz setzen. Ein erstes Backup machen, einige Dateien ändern, noch einmal sichern, eine Datei wiederherstellen. Bricht ein großes erstes Backup ab, es neu starten – es macht dort weiter, wo es aufgehört hat – und in #291 Bescheid geben.
10. **Laufwerke mit ext3 oder ext2:** Sie werden wie bisher eingehängt. `shareos-storage check <Name>` hängt so ein Laufwerk aus, prüft es und hängt es wieder ein; solange es benutzt wird, lehnt der Befehl ab. Er läuft weiter, wenn das Terminal-Fenster geschlossen wird; *Logs* zeigt Beginn, Dauer und Ergebnis. Ab 0.4.0-beta.6 hält ein Laufwerk über 64 GB mit vermerkten Fehlern den Start nicht mehr auf: Die Box ist erreichbar, das Laufwerk eingehängt, und *Messages* meldet, dass eine Prüfung nötig ist.
11. **Glas-Design:** Ein Auswahlfeld aufklappen, zum Beispiel unter *System → Appearance* – helle Schrift auf Dunkelblau (helles Design: dunkle Schrift auf hellem Grund).

Die Schritte 1–4, 7 und 8 sind vor dem Release mit Testimages auf einer DNS-320L bestanden (ohne die neue Freigabe in Schritt 2), Schritt 5 mit einem HP Smart Tank 5100 und Schritt 6 mit einem CanoScan LiDE 70 an einer DNS-320 (Dezember 2026).

## 14zzg. PDF-Drucker (0.4.0-beta.6)

1. Die System-App *PDF Printer* installieren und unter *Services → PDF printers* einen Drucker anlegen: Name und Ziel für seine Dateien. Windows findet Drucker mit Umlauten, Akzenten oder anderen Sonderzeichen im Namen nicht („Büro“ fehlt, „Buero“ erscheint sofort); Linux, Android und ChromeOS schon. Der erste schaltet das Drucken ein; nach einem Moment steht auf der Karte *ready*. Einen zweiten mit einem anderen Ziel anlegen.
2. **Windows:** *Einstellungen → Drucker und Scanner → Gerät hinzufügen*. Falls er nicht gefunden wird: manuell hinzufügen, über die Adresse, Gerätetyp *IPP*, mit der Adresse *For Windows* der Karte (`http://<box>:8631/ipp/print`). Eine Textseite und ein Foto drucken.
3. **Linux:** Die Einstellungen des Desktops finden ihn. Den Treiber *IPP Everywhere* wählen, nicht *Generic IPP Everywhere Printer*: Der schickt Bilder, und der Text des PDFs lässt sich nicht durchsuchen. Auf der Kommandozeile:
   `sudo lpadmin -p MeinDrucker -E -v ipp://<box>:8631/ipp/print -m everywhere`
4. **Handy:** iPhone und iPad mit *Teilen → Drucken*, Android mit *Drucken → Alle Drucker*. Name, A4 und das blaue Druckerbild erscheinen.
   **ChromeOS:** *Einstellungen → Drucken* findet die Drucker, dort speichern. Es schickt keinen Titel des Dokuments mit, die Datei bekommt deshalb den Namen des Druckers (`2026-12-26 1348 MeinDrucker.pdf`).
5. Die Dateien heißen z. B. `2026-12-26 0950 Titel.pdf` und liegen am gewählten Ziel. In einem persönlichen Ordner kann nur sein Besitzer sie lesen.
6. Einen Drucker umbenennen und ihm ein anderes Ziel geben: Rechner, die ihn über die Adresse eingerichtet haben, drucken weiter. Alle ausschalten: Es antwortet nichts mehr.
7. Die Suche funktioniert nur innerhalb eines Netzwerks. Aus einem anderen VLAN oder über ein VPN wird der Drucker mit seiner Adresse eingerichtet (Ports 8631 und folgende); ein mDNS-Reflektor im Router (z. B. das Paket *Avahi* der pfSense) trägt die Suche hinüber.
8. `grep shareos-pdfprinter: /var/log/messages` zeigt, was jedes Gerät geschickt hat.

## 14zzh. Kleine Schalter (0.4.0-beta.6)

1. **Eigener Tab eines Moduls:** Unter *Apps → Installed* bei Paperless, Cloud oder dem DNS-Filter *Own tab* ausschalten. Der Tab verschwindet aus Hauptmenü und Seitenleiste, *Open* führt weiter auf die Seite, und das Modul arbeitet weiter. Der Schalter gilt in jedem Browser.
2. **Meldungen im Header:** Unter *System → Messages* *Show in the header* ausschalten. Der rote oder gelbe Chip ist weg, auch bei Fehlern; Liste, E-Mail und Push bleiben.
3. **Zertifizierungsstelle:** Unter *System → Network* *Remove certificate authority*. Die Box fragt nach. Nutzt sie selbst ein Zertifikat dieser CA, kommt sie mit einem neuen selbst signierten zurück – die Seite neu laden und es bestätigen. Das Stammzertifikat auf PC und Handy selbst löschen.

## 14zzj. Kernel 6.18.71, Buildroot 2026.08.3, Status-Ordner (0.4.0-beta.8)

1. **Kernel:** Nach dem Update zeigt *Overview* (oder `uname -r`) Linux 6.18.71. Auf der DNS-323 schreibt dieses Update auch Kernel und Startsystem in den Flash (bis zu zehn Minuten, nicht vom Strom trennen); danach zeigt `cat /overlay/start-rev` eine 5.
2. **Freigaben nach dem Update:** SMB von Windows und macOS (auch eine Freigabe *read only* und der persönliche Ordner) und NFS gehen wie vorher; Bonjour/Avahi meldet die Box weiter (expat 2.11.0).
3. **System-Apps**, mit Buildroot 2026.08.3 neu gebaut – unter *Apps* aktualisieren: Der MQTT-Broker (Mosquitto 2.1.4) nimmt einen Wert an (Schritt 7 von 14zzf); OpenVPN (OpenSSL 3.5.10) und Tailscale (Go 1.27.4) verbinden; FTP über TLS geht.
4. **FTP:** Als Benutzer anmelden: Die Freigaben sind da wie vorher. Per SSH gehört `ls -ld /tmp/shareos-ftp` dem Benutzer `root`.
5. **Kameras (MediaMTX):** Die Kameras sind live und nehmen auf wie vorher. Per SSH antwortet `curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9997/v3/paths/list` mit `401` (die API braucht jetzt ihr Konto); `ls -l /etc/shareos/camera/api.pw` zeigt `-rw-------`.
6. **WireGuard (ausgehendes VPN), PDF-Drucker, Scanner, Sensoren:** verbinden, eine Seite drucken, eine Seite scannen, einen Wert senden – wie vorher. `ls -ld /tmp/shareos-wireguard /tmp/shareos-pdfprinter /tmp/shareos-scanner /tmp/shareos-sensors /tmp/shareos-mqtt`: alle gehören `root`, der WireGuard-Ordner ist `drwx------`.

## 14zze. FTP pro Freigabe, beiseitegelegte Systemdateien (0.4.0-beta.4)

Schritt 1 **vor** dem Update auf 0.4.0-beta.4 (noch auf 0.4.0-beta.3), am besten auf einer Box der DNS-320L-Familie. Die DNS-323 legt Dateien erst mit der nächsten Revision ihres Startsystems beiseite.

1. Im Terminal der Box (*System → Terminal*) eine Systemdatei ändern: `echo '# test' >> /usr/sbin/shareos-ftp`. Dann das Update auf 0.4.0-beta.4 installieren.
2. Nach dem Neustart: *Messages* zeigt einmal „Changed system files set aside“ mit `/usr/sbin/shareos-ftp`. Im Terminal: `cat /overlay/replaced-*/.list` nennt die Datei, und `tail -n 1 /usr/sbin/shareos-ftp` zeigt nicht mehr `# test`. Nach einem weiteren Neustart kommt die Meldung nicht wieder.
3. FTP-Server installiert und an: *Shares → New share*. Der Editor hat den Abschnitt *ACCESS VIA FTP*, „Share via FTP“ ist angehakt. Namen eingeben, *Share via SMB* abhaken, einem Benutzer Lesen und Schreiben geben, speichern. Die Liste zeigt die Freigabe mit dem Schild *FTP* (nicht „no protocol“).
4. Mit einem FTP-Programm als dieser Benutzer anmelden: Die neue Freigabe ist da, schreiben geht. Im Windows-Explorer (`\\<box>`) fehlt sie.
5. Bei einer anderen Freigabe *Share via FTP* abhaken und speichern: Nach der nächsten Anmeldung per FTP fehlt sie dort, per SMB ist sie weiter da.
6. Freigaben von vor dem Update: Sie sind per FTP erreichbar, wenn SMB an ist – wie vorher.
7. Ein Benutzer ohne Freigaben (oder eine Box, deren RAID beim Start noch zusammengebaut wird): Die Anmeldung per FTP klappt ohne „500 OOPS: cannot change directory“; er sieht seinen Ordner „home“ (falls vorhanden) bzw. einen leeren Ordner.
8. Anmeldeseite: Das Logo ist kleiner (höchstens 250 px breit).

## 14zzd. Store „New“, Flash bei ShareOS Lite, Konsole vor der Einrichtung, Geräteinfo (0.4.0-beta.3)

1. *APPS → STORE* nach dem Update: keine Kategorie *New*, keine NEW-Markierungen und keine Zahl am Reiter *STORE* – die Box kennt alle Apps des Katalogs von vorher.
2. Um es einmal zu sehen: im Terminal der Box `sed -i 's/"htop": *0, *//; s/, *"htop": *0//' /etc/shareos/apps-seen.json`, dann *Refresh now* im Store. *htop* bekommt eine NEW-Markierung, die Kategorie *New* zeigt es, und nach einem Wechsel zu *INSTALLED* steht am Reiter *STORE* eine `1`. Den Store wieder öffnen: Die Zahl ist weg, die NEW-Markierung bleibt.
3. Nur DNS-323: Die Übersicht zeigt einen Balken *FLASH* von etwa 6 MB und *Flash free* von etwa 2 MB (nicht 0 B / 8 MB).
4. Serielle Konsole vor der Ersteinrichtung: Über `login:` sagt die Box, dass root sich nach der Ersteinrichtung anmelden kann, mit der Adresse der Weboberfläche. Ohne Netzwerkkabel sagt die Startzeile „no network link“; das Kabel einstecken – nach etwa 30 s nennt die Konsole die Adresse vom DHCP-Server.
5. `http://<box>/deviceinfo`: Der Abschnitt *GPIO chips* listet `gpiochip0` und `gpiochip1` mit ihrem Controller und `ngpio=…` (vorher: *(none)*).
6. DNS-325: *System → General* sagt nicht mehr *not tested yet*.

## 14zzc. Check now, Update-Kanal, Flash bei ShareOS Lite (0.4.0-beta.2)

Am besten auf einer DNS-323 (der langsamsten Box); Schritte 1–3 gehen auf jedem Modell.

1. *System → Firmware*, *Check now*: Während die Prüfung läuft, zeigt die Kopfzeile nicht *Offline* und die Seite springt nicht zur Anmeldung zurück; andere Seiten (*Overview*) lassen sich solange öffnen. Am Ende sagt eine Meldung, ob ein Update da ist.
2. Den anderen Update-Kanal wählen (*Beta* oder *Stable*): Die Prüfung startet von selbst und endet genauso. Die Box neu starten und *System → Firmware* vor der ersten Prüfung öffnen: Der eingestellte Kanal ist ausgewählt, die neueste Version wird mit ihm genannt.
3. Ohne Internet (Internetleitung am Router ziehen oder unter *System → Network* ein falsches Gateway setzen), *Check now*: Nach einer Weile nennt die Meldung den Grund (z. B. *Could not resolve host*), und die Sitzung bleibt bestehen.
4. Nur DNS-323, *Overview*: Es gibt einen Balken *FLASH* und eine Kachel *Flash free – for kernel & start system*. Die Zeile unter den Balken nennt die Box.
5. Nur DNS-323, nach dem Update auf diese Version (der Flash wird einmal geschrieben, bis zu zehn Minuten): Im Terminal listet `ps | grep -E ' (dd|od) '` kein `dd` oder `od` des Startsystems. *System → Power & Reset → Power off*: Die Box schaltet sich ohne Kernel-Warnung auf der seriellen Konsole aus.

## 14zzb. FTP-Server (0.4.0-beta.1, Discussion #88)

Braucht die System-App *FTP server* aus dem Store, ein Konto mit Passwort (nicht root), eine Freigabe, in die es schreiben darf, eine, die es nur lesen darf, und ein FTP-Programm (FileZilla, WinSCP, `curl`). Die Box heißt unten `<box>`.

1. *Services → FTP server*: Ohne die App führt die Seite in den Store. *FTP server* installieren, die Seite wieder öffnen, *FTP server switched on* ankreuzen, *Save*: Das Feld zeigt *running* und `ftp://<box>/`.
2. Mit Namen und Passwort des Kontos anmelden. Der oberste Ordner zeigt je einen Ordner für jede Freigabe, die das Konto über SMB erreicht, und `home` – sonst nichts, und von dort führt kein Weg nach oben.
3. Eine Datei in die Freigabe mit Schreibrecht und nach `home` hochladen: Beides geht; die Dateien gehören dem Konto (*Shares → Files*).
4. In die Freigabe, die das Konto nur lesen darf, und in den obersten Ordner hochladen: Beides wird abgelehnt. Herunterladen aus der Nur-Lese-Freigabe geht.
5. Als `root`, mit falschem Passwort und ohne Namen (anonym) anmelden: Alle drei werden abgelehnt.
6. Im FTP-Programm „FTP über TLS (explizit)“ wählen: Das Zertifikat der Weboberfläche wird gezeigt, Anmeldung und Übertragungen gehen.
7. *Only encrypted connections* ankreuzen, *Save*: Eine unverschlüsselte FTP-Anmeldung wird jetzt abgelehnt, FTP über TLS geht weiter. Das Feld zeigt *only encrypted*.
8. Solange ein Programm verbunden ist, nennt die Seite unter *CONNECTED* das Konto und seine Adresse.
9. *Shares*: dem Konto in der Freigabe das Schreibrecht nehmen (nur lesen), *Save*. Nach einer neuen Auflistung im FTP-Programm wird ein Upload dorthin abgelehnt. Das Konto aus der Freigabe entfernen: Ihr Ordner ist weg.
10. Ein Tresor: Er fehlt im obersten Ordner, solange er gesperrt ist, ist da nach dem Entsperren (*My ShareOS*) und nach dem Sperren wieder weg.
11. Box neu starten: Der FTP-Server läuft wieder. *FTP server switched on* abwählen: Der Port ist zu.
12. Von außen (nur wenn die Box überhaupt aus dem Internet erreichbar ist, z. B. für den Test eine Portweiterleitung im Router): Die Verbindung bekommt „421 Only from the local network or a VPN.“ und keine Frage nach einem Passwort. Über WireGuard, OpenVPN oder Tailscale geht die Anmeldung.
Die Schritte 1–11 sind auf einer DNS-320L mit 0.4.0-beta.1 bestanden (16.12.2026). Dass der FTP-Server ein Laufwerk vor dem Aushängen freigibt, prüft `tests/test-ftp.sh`: Auf einer Box gibt es kein Laufwerk mit Freigaben, das sich im laufenden Betrieb aushängen ließe.

## 14zza. Ein Laufwerk auf einer USB-Platte (0.3.0-beta.24, #260)

Ein USB-Stick oder eine USB-Platte mit ext4, die für den Test benutzt werden darf.

1. Als Laufwerk übernehmen. *Storage* zeigt USB-Platten nur als USB-Laufwerke, deshalb über SSH (die Partition ist z. B. `sdc1`, eingehängt unter `/mnt/usb-<name>`):
   `umount /mnt/usb-<name>`
   `shareos-storage adopt usbtest sdc1`
2. Die Box neu starten. Danach hat
   `grep sdc1 /proc/mounts`
   eine Zeile, `/mnt/usbtest` – keine mit `/mnt/usb-`.
3. *Storage* zeigt das Laufwerk `usbtest` mit belegtem und gesamtem Platz (nicht „– free of –“), und unter *Messages* steht dazu kein neuer Dateisystemfehler.
4. Den Stick abziehen: `grep usbtest /proc/mounts` gibt nichts aus (keine Zeile mit `shutdown`). Wieder einstecken: nach ein paar Sekunden ist die Zeile mit `/mnt/usbtest` wieder da.
5. `shareos-storage forget usbtest`, dann abziehen und einstecken: Es ist wieder ein USB-Laufwerk unter `/mnt/usb-<name>`.

## 14zz9. Zwei Netzwerkanschlüsse (DNS-1200-05, 0.3.0-beta.24)

Kabel in LAN 1 (wie bisher). Wahlweise ein zweites Kabel von LAN 2 zum selben oder einem anderen Switch.

1. *System → Netzwerk* zeigt **LAN 1 · eth0**, **LAN 2 · eth1** (aus) und **Gateway und DNS** mit *Standardroute (Internet) über LAN 1*.
2. LAN 2 → *Automatisch (DHCP)* → *Übernehmen* → bestätigen. Per SSH zeigt
   `ip -4 addr show dev eth1`
   eine Adresse (mit Kabel), und
   `ip route show default`
   hat weiter nur eine Zeile, über eth0. `cat /etc/resolv.conf` hat keine Zeile, die auf `# eth1` endet.
3. Das Display zeigt beide Adressen.
4. LAN 2 *Feste Adresse*, z. B. `10.0.5.2` / `255.255.255.0` → *Übernehmen*: Die Box bleibt über LAN 1 erreichbar und bestätigt. `ip -4 addr show dev eth1` zeigt `10.0.5.2/24`.
5. MTU von LAN 1 auf 9000 → *Übernehmen*. `ip link show eth0` zeigt `mtu 9000` – oder das Protokoll (*System → Protokolle*) meldet `MTU 9000 not possible on eth0`. Danach zurück auf 1500.
6. Standardroute über LAN 2 (nur mit Kabel und einem Router hinter LAN 2): `ip route show default` geht jetzt über eth1. Zurück auf LAN 1.
7. Rückfall: LAN 1 *Feste Adresse* mit falscher Adresse → *Übernehmen*, nicht bestätigen → nach 120 s sind die alten Einstellungen auf beiden Anschlüssen zurück.
8. LAN 2 *Aus* → *Übernehmen*: `ip link show eth1` ist `DOWN`.

## 14zz8. Freigabenamen und übersetzte Fehlermeldungen (0.3.0-beta.23, #253, #254)

Oberfläche auf Deutsch (oder einer anderen Sprache als Englisch).

1. *Freigaben → Freigaben → Neue Freigabe*, Name `test-share` → das Formular speichert nicht und nennt die erlaubten Zeichen (a–z, 0–9 und _). `test_share` wird gespeichert; per SSH zeigt `uci show shares.test_share` die Freigabe, `cat /etc/exports` listet sie, wenn NFS an ist.
2. Ein Benutzer mit persönlichem Ordner (z. B. `jan1`): Eine neue Freigabe namens `jan1` wird mit einer Meldung **in der Sprache der Oberfläche** abgelehnt („das ist der Name eines Kontos mit persönlichem Ordner – wähle einen anderen Namen“), nicht auf Englisch.
3. Eine andere Meldung der Box: *System → Zeit*, Zeitserver `bad_server!` → *Speichern* → die Meldung ist in der Sprache der Oberfläche („Zeit: ungültiger Server: bad_server!“).
4. Eine Freigabe, die schon so heißt wie ein Konto (z. B. weil das Konto den persönlichen Ordner später bekommen hat): Der gelbe Hinweis unter der Freigabe sagt, dass sie sich über SMB statt des persönlichen Ordners öffnet, dass der Ordner unberührt bleibt und dass man die Freigabe löschen und unter anderem Namen neu anlegen soll.
5. `test_share` wieder löschen.

## 14zz7. Schächte auf dem Display des DNS-1200-05 (0.3.0-beta.22)

1. Mit einer Platte in Schacht 1: Nach dem Start ist auf dem Display das oberste Kästchen der Schacht-Spalte gefüllt, die anderen vier sind leer (wie unter D-Links Firmware).
2. `box 'dns1200-mcu disk 3 1'` füllt das dritte Kästchen, `box 'dns1200-mcu disk 3 0'` leert es wieder (innerhalb von 10 s zeigt shareos-board wieder den echten Stand).
3. Wenn mehr Platten da sind: eine in einen anderen Schacht stecken (Box aus), starten – ihr Kästchen ist gefüllt. Schacht notieren und `for d in /sys/block/sd*; do echo "$d -> $(readlink -f $d)"; done` ausgeben (ata1 = Schacht 1 ist gemessen, ata2–ata4 der Reihe nach angenommen; ata5 ist der CompactFlash-Steckplatz; Schacht 5 ist noch unbekannt).

## 14zz6. System-Apps auf dem DNS-1200-05 (0.3.0-beta.21)

1. Ohne Apps-Laufwerk: Apps → Store → System-Apps → **htop** installieren → abgelehnt (`… need an apps drive on this box …`); `df -k /overlay` zeigt denselben freien Platz wie vorher.
2. Apps-Laufwerk einrichten (Storage), **htop** und **Tailscale** installieren: `ls -l /opt/shareos/sysapps/` zeigt beide als Links nach `/mnt/<Volume>/.shareos/sysapps/…`; `htop` läuft über SSH; Tailscale meldet sich an.
3. Der Store zeigt weder *autobrr*, *Syncthing* noch *Printer*, auch nicht die Web-Apps *autobrr* und *Syncthing*, die sie brauchen.
4. Web-Apps: Ohne Apps-Laufwerk wird auch ihre Installation (z. B. Webpad) abgelehnt. Mit Apps-Laufwerk: `grep www-apps /proc/mounts` zeigt `/www-apps`; `ls /mnt/<Volume>/.shareos/www-apps/` enthält die Web-Apps (auch die vorher installierten, aus dem Flash verschoben); die App öffnet sich. Nach einem Neustart ebenso.
5. Auf einem DNS-320L hat sich nichts geändert: kleine System-Apps (z. B. htop) liegen als Ordner in `/opt/shareos/sysapps/`, Web-Apps in `/www-apps` (`grep www-apps /proc/mounts` → nichts).

## 14zz5. Cloud auf dem DNS-1200-05 (0.3.0-beta.21)

Braucht den DNS-1200-05 mit Apps-Laufwerk und Internet.

1. Über SSH: `zcat /proc/config.gz | grep MIPS32_O32` → `CONFIG_MIPS32_O32=y`.
2. Apps → Store → System-Apps → **Cloud** installieren, dann in *Cloud* rclone installieren. Über SSH: `rclone version | head -1` → `rclone v1.75.2`; `head -c 6 $(readlink -f /usr/bin/rclone) | od -An -tx1` → `7f 45 4c 46 01 02` (32-Bit-MIPS-Programm).
3. Ein Cloud-Ziel einrichten und eine Testdatei hin und zurück kopieren; sie kommt unverändert an (`sha256sum` vorher und nachher).

## 14zz4. IP-Kameras: MediaMTX und go2rtc (0.3.0-beta.21, #226)

Braucht ein Apps-Laufwerk, eine Freigabe für die Aufnahmen (z. B. `Cameras`) und eine IP-Kamera mit RTSP (Tapo: ein Konto unter *Erweiterte Einstellungen → Kamerakonto* in der Tapo-App; Streams `stream1` HD, `stream2` SD). Eine Web-App gibt es noch nicht: Die Schritte nutzen `shareos-camera` über SSH. Ziel ist, beide Programme auf der Box mit 256 MB zu messen, bevor eines gewählt wird.

1. Apps → Store → System-Apps → **MediaMTX** und **go2rtc** installieren. Services → Status zeigt *Cameras* einmal.
2. Kamera eintragen (Adresse deiner Kamera, ohne das Konto darin):
   `echo '{"name":"Front door","url":"rtsp://192.168.1.60:554/stream1","sub_url":"rtsp://192.168.1.60:554/stream2","user":"<Kamerakonto>","password":"<sein Passwort>","record":true}' | shareos-camera cam-set`
   → `"id": "front-door"`. `ls -l /etc/shareos/camera` zeigt `front-door.pw` als `-rw-------` root.
3. Einschalten mit Aufnahmen in die Freigabe – in einen Ordner, den es noch nicht gibt, die Box legt ihn für den Kameradienst an: `echo '{"enabled":true,"folder":"/mnt/<Volume>/Cameras/Recordings","keep_days":7}' | shareos-camera set` → `"backend": "mediamtx"`, `"running": true`. `ps | grep [m]ediamtx` läuft als `camera`; `ps | grep [m]ediamtx | grep -c <sein Passwort>` → `0`. `ls -la /mnt/<Volume>/Cameras/Recordings` gehört `camera` und enthält `.shareos-camera`. Ein vorhandener Ordner wird abgelehnt: `echo '{"folder":"/mnt/<Volume>/Cameras"}' | shareos-camera set` → `choose a new folder …`.
4. `shareos-camera access` zeigt das Zuschauer-Konto (`viewer` und ein Passwort) und die Adressen. VLC am PC: `rtsp://<Box>:8554/front-door` öffnen, als `viewer` anmelden – das Bild läuft. Mit falschem Passwort: abgelehnt.
5. Nach 10 Minuten: `ls -l /mnt/<Volume>/Cameras/Recordings/front-door/` enthält eine `.mp4` von etwa 10 Minuten; über SMB öffnet sie sich in VLC.
6. **MediaMTX messen** (VLC spielt, Aufnahme an): `grep VmRSS /proc/$(cat /tmp/shareos-camera/pid)/status` und `top -b -n 3 -d 5 | grep [m]ediamtx` (CPU). Beide Werte notieren, dann auch mit geschlossenem VLC-Fenster.
7. **go2rtc messen:** `echo '{"backend":"go2rtc"}' | shareos-camera set` → `"backend": "go2rtc"`, `"record_supported": false`. Gleiche VLC-Adresse (`rtsp://<Box>:8554/front-door`, `viewer`): Das Bild läuft. `curl -sk -u viewer:<Passwort> -X DELETE 'https://<Box>:1985/api/streams?src=front-door'` → `404` (die Stream-API von go2rtc ist zu); das Bild läuft weiter. VmRSS und CPU wie in Schritt 6 notieren.
8. Größenlimit: `echo '{"backend":"auto","keep_gb":1}' | shareos-camera set`; `grep shareos-camera /etc/crontabs/root` zeigt den Auftrag alle 10 Minuten. `shareos-camera prune` → `"removed"`, und der Ordner bleibt unter 1 GB.
9. Box neu starten: Der Kameradienst läuft wieder (`shareos-camera status`: `"running": true`). Ausschalten: `echo '{"enabled":false}' | shareos-camera set` → gestoppt, auch nach einem Neustart.
10. **Xiaomi-Kamera (Mi Home, nur go2rtc):** `echo '{"backend":"go2rtc"}' | shareos-camera set`. Anmelden: `echo '{"username":"<Xiaomi-Konto>","password":"<sein Passwort>","cloud":true}' | shareos-camera xiaomi-login` → `"signed-in"`, oder `"captcha"` (ein Bild, base64) oder `"verify"` (ein Code wurde gesendet): mit `echo '{"captcha":"…"}'` oder `echo '{"verify":"…"}'` und demselben Befehl antworten. `ls -l /etc/shareos/camera/xiaomi.json` → `-rw-------` root. Ohne `"cloud":true` lehnt es ab und sagt, dass die Kamera das Internet und ein Xiaomi-Konto braucht.
11. `shareos-camera xiaomi-list de` (die Region des Kontos) listet die Kameras mit `name`, `url` und `mac`. Eine eintragen: `echo '{"name":"Baby","url":"<url>","sub_url":"<url>&subtype=sd","mac":"<mac>"}' | shareos-camera cam-set`; einschalten (Schritt 3 ohne Ordner). VLC: `rtsp://<Box>:8554/baby` als `viewer` – das Bild läuft, auch nach einem Neustart der Box. Die Adresse der Kamera im Router reservieren: ShareOS behält die, die sie beim Eintragen hatte. `curl -sk -u viewer:<Passwort> 'https://<Box>:1985/api/xiaomi'` → `404`.
12. `echo '{"backend":"mediamtx"}' | shareos-camera set` → die Xiaomi-Kamera hat `"missing": "program"`. `shareos-camera xiaomi-logout` → die Datei aus Schritt 10 ist weg.

## 14zz3. Kernel 6.18.66, buildroot 2026.08.2, Uploads (0.3.0-beta.20)

1. Über SSH: `uname -r` → `6.18.66`; `curl --version | head -1` → `curl 8.23.0`; `rsync --version | head -1` → `3.5.2`.
2. SMB von Windows und macOS (auch eine Freigabe mit *read only* und der persönliche Ordner), NFS und die Weboberfläche funktionieren wie bisher; Tailscale und OpenVPN (falls installiert) verbinden sich.
3. *Files*: Eine Datei in eine Freigabe und in den persönlichen Ordner hochladen: Sie kommt vollständig an; über SSH zeigt `ls -l` in der Freigabe `-rw-rw-r--` und im persönlichen Ordner `-rw-------` (wie bisher). Einen großen Upload abbrechen: Im Ordner bleibt keine Datei `.shareos-part.*` zurück.
4. Eine Textdatei mit einer App öffnen (z. B. Webpad), ändern, zweimal speichern: Der Inhalt ist gespeichert, Besitzer und Rechte der Datei bleiben (`ls -l` vorher und nachher).
5. Eine Firmware-Datei (*System → Firmware → FILE*) und ein App-Paket (*Apps → Store* → *INSTALL PACKAGE*) hochladen: Beides wird wie bisher angenommen.

## 14zz2. Signierter App-Katalog auf der Box (0.3.0-beta.19)

In 0.3.0-beta.16 bis beta.18 fehlte der Schlüssel `/etc/shareos/catalog.pub` in der Firmware: Jede App im Store und jede daraus installierte App trug den Hinweis *not signed by the ShareOS project*.

1. Über SSH: `ls -l /etc/shareos/*.pub` zeigt drei Schlüssel – `catalog.pub`, `release.pub` und `release-reserve.pub`. `shareos-apps catalog >/dev/null; echo $?` gibt `0` aus.
2. *Apps → Store* → aktualisieren: Keine App des offiziellen Katalogs trägt *not signed by the ShareOS project*; das Installieren fragt nicht zusätzlich nach.
3. *Apps → Installed*: Apps, die mit beta.16 bis beta.18 installiert oder aktualisiert wurden, zeigen nach dem Aktualisieren wieder *from the store* (Tabellenansicht: kein Hinweis). Nur eine App aus einem selbst hochgeladenen Paket bleibt *uploaded – not checked*, eine aus einer selbst hinzugefügten Quelle bleibt *not signed by the ShareOS project*.
4. Eine App aus dem Store installieren, dann `uci get apps.app_<id>.sha256` (ein `-` in der ID wird zu `_`): 64 Hex-Zeichen, dieselben wie `sha256` dieser Version im Katalog; `uci get apps.app_<id>.verified` gibt `1` aus.
5. Plattenwechsel: Mit einer offenen Cloud-Anmeldung, die noch auf ihren Code wartet (*Add account*, Code noch nicht eingegeben), wird *Switch now* deswegen nicht mehr abgelehnt; ein laufender Cloud-Job hält es weiterhin auf.

## 14zz1. Layout (0.3.0-beta.18)

1. *System → Firmware* auf einem breiten Bildschirm: Die linke Spalte (Versionen, *Changes in …*) endet auf derselben Höhe wie die rechte; die Release-Notizen füllen den Platz und scrollen, wenn sie länger sind. Auf einem schmalen Bildschirm (Spalten untereinander) sind die Notizen wie bisher 220 px hoch.
2. *Apps → Installed* in der Tabellenansicht: *Open ↗*, *User* und *Remove* stehen auf einer Linie; ebenso *Download* und *Notes ↗* unter *System → Firmware*.

## 14zz. Geräteinfo, Devtest-Images (0.3.0-beta.17)

1. Auf einer beliebigen Box als Admin angemeldet: `http://<box>/deviceinfo` öffnen. Die Seite *DEVICE INFO* öffnet sich (klassische Ansicht: unter *System*, ohne Reiter; Desktop-Ansicht: im Fenster *Settings*). Sie zeigt Modell, `/proc/mtd`, CPU, LEDs, hwmon-Sensoren, Eingabegeräte, die U-Boot-Umgebung und das Kernel-Protokoll. MAC-Adressen lauten `xx:xx:xx:xx:..:..`, Seriennummern `(masked)`.
2. *Show MAC addresses and serial numbers* anhaken: Der Bericht wird neu gelesen, vollständig, oben steht „NOT MASKED“. *Download* speichert `shareos-deviceinfo-<modell>-<datum>-full.txt`, *Copy* legt ihn in die Zwischenablage (nur über HTTPS oder auf localhost – sonst sagt die Seite, man soll *Download* nehmen).
3. Über SSH: `shareos-deviceinfo | head -40` und `shareos-deviceinfo --full | grep ethaddr`. Es wird nichts geschrieben: `md5sum /dev/mtd*` vorher und nachher gleich.
4. Rettungssystem (TFTP-Start mit `shareos.rescue`): Die Startmeldung nennt `shareos-deviceinfo`; `shareos-deviceinfo > /tmp/info.txt` geht dort auch, `scp root@<box>:/tmp/info.txt .` holt ihn ab.
5. Devtest-Image (nur mit einem Modell im Status `devtest`, z. B. einem Pull Request für ein neues Modell): nach dem Flashen geht `root` / `shareos` im Browser und über SSH ohne Tastendruck; die Übersicht zeigt den gelben Hinweis *Test image for a new model* mit dem Link, *Messages* dasselbe innerhalb von 10 Minuten.

## 14zy. Plattenwechsel (0.3.0-beta.16, auf der Box ab 0.3.0-beta.18)

In 0.3.0-beta.16 und beta.17 fehlte das Programm `shareos-migrate` in der Firmware: Die Seite zeigte „shareos-migrate: not found“ und lud endlos. Ab beta.18 zuerst über SSH prüfen: `shareos-migrate state` gibt `{"state":"none"}` aus (oder den Stand eines laufenden Wechsels).

Braucht eine zweite Platte (Schacht oder USB-Gehäuse), die gelöscht werden darf. **Nicht auf einer Box mit Daten, die du ohne Sicherung nicht verlieren darfst.**

1. *Storage → Drives*: Die zweite Platte als einzelnes Laufwerk mit ext4 einrichten (z. B. `neu`). *Storage → DISK CHANGE*: altes Laufwerk = das mit deinen Daten, neues Laufwerk = `neu`, *Check*: Freigaben, persönliche Ordner, App-Bereich und die Datenmenge werden aufgelistet. Zweimal dasselbe Laufwerk oder ein Laufwerk mit Daten zeigt den Grund, *Start copying* bleibt aus.
2. *Start copying*: Der Balken läuft; die Freigaben bleiben benutzbar. Zwischendurch *Cancel*, dann *Go on copying*: Es geht weiter und kopiert nur den Rest.
3. Wenn alles kopiert ist: In *Files* eine Kopie starten, die etwas dauert, und währenddessen *Switch now* drücken – das wird abgelehnt („… is still running – wait until it is done“). Wenn die Kopie fertig ist: Eine Datei auf einer Freigabe ändern, dann *Switch now*. Die Freigaben sind kurz weg und kommen wieder; danach zeigt *Shares* bei jeder Freigabe das neue Laufwerk, *Users* das neue Laufwerk der persönlichen Ordner, *Storage* den App-Bereich auf `neu`, *Snapshots* das neue Laufwerk bei Aufträgen, die die persönlichen Ordner oder das ganze Laufwerk sichern. Die geänderte Datei ist da, Apps starten, Transmission und der Medienserver laufen.
4. Transmission (falls genutzt): Der Download-Ordner (*Settings* in der App) und die Ordner der vorhandenen Torrents liegen auf `neu`; ein neuer Download landet auf `neu`. Syncthing (falls genutzt): Die Ordner zeigen auf `neu` (`grep path= /mnt/neu/home/<konto>/.config/syncthing/config.xml`).
5. Über SMB: Eine Freigabe und einen persönlichen Ordner öffnen, ein paar Dateien und ihre Rechte vergleichen (ein Benutzer mit Nur-Lesen darf weiter nicht schreiben). Das alte Laufwerk ist unverändert; *Close* beendet den Assistenten.
6. Optional: Herunterfahren, die neue Platte in Schacht 1 (die alte heraus), starten: Alles kommt von der neuen Platte.

## 14zx. Angemeldeter Name, hochgeladene Apps (0.3.0-beta.15, #191)

1. Als Administrator anmelden: Links neben der Uhr zeigt ein Feld mit Personensymbol den Kontonamen; der Tooltip sagt „Angemeldet“. Fenster schmal ziehen: Das Feld rutscht mit der Uhr nach links.
2. Eine App aus einer `.sapp`-Datei installieren (*APPS → Store → INSTALL PACKAGE*): Die Liste markiert sie als „hochgeladen“, ihre Kachel zeigt „hochgeladen – nicht geprüft“. Eine App aus dem Store hat in der Liste keine Markierung; ihre Kachel zeigt „aus dem Store“.
3. In einer App, die einen Knopf mit `hidden` versteckt (Transmission 1.4.1, *Remote access* ohne Passwort – ab 1.4.2 versteckt die App ihn selbst): Der Knopf ist nicht zu sehen.

## 14zw. Persönlicher Ordner über SMB (0.3.0-beta.14, #183)

Braucht ein Konto mit persönlichem Ordner (hier `jan` auf dem Laufwerk `daten`; die Box ist `shareos`, 10.242.1.20) und einen Windows- oder Linux-Rechner. Vor dieser Version antwortete `\\shareos\jan` mit „Der Netzwerkname wurde nicht gefunden“.

1. Auf der Box: `grep -A9 '^\[jan\]' /etc/ksmbd/ksmbd.conf` – ein Abschnitt `[jan]` mit `path = /mnt/daten/home/jan`, `valid users = jan`, `browseable = no`. `grep -c homes /etc/ksmbd/ksmbd.conf` ergibt 0.
2. Windows, an der Box als jan angemeldet: `dir \\shareos\jan` (oder die Adresse im Explorer) zeigt den persönlichen Ordner. Linux: `smbclient //10.242.1.20/jan -U jan -c 'ls'`.
3. Dort eine Datei anlegen. Auf der Box: `ls -l /mnt/daten/home/jan` – sie gehört `jan`, Rechte `-rw-------`.
4. Als anderes Konto: `smbclient //10.242.1.20/jan -U anna -c 'ls'` – Zugriff verweigert. `smbclient -L 10.242.1.20 -U jan` listet `jan` nicht auf (persönliche Ordner stehen nicht in der Freigabeliste).
5. *Shares → New share* mit dem Namen `jan`: abgelehnt, „this is the name of an account with a personal folder“. Eine Freigabe mit dem Ordner `home`: abgelehnt; mit `home/jan`: angenommen (das ist der persönliche Ordner als normale Freigabe).
6. Ein Konto löschen (sein Ordner bleibt) und ein anderes anlegen: `id -u <neu>` ist höher als jede Nummer davor – der alte Ordner gehört nicht dem neuen Konto. Ein Konto mit dem Namen des gelöschten und persönlichem Ordner auf demselben Laufwerk wird abgelehnt, bis der alte Ordner verschoben oder entfernt ist.

## 14zv. NFS-Freigabe auf einen persönlichen Ordner (0.3.0-beta.14, #178)

*Offer NFS shares* in *Shares* muss eingeschaltet sein. Braucht einen Linux-Rechner im Netz als NFS-Client und ein Konto mit persönlichem Ordner (hier `jan` auf dem Laufwerk `daten`; die Box ist 10.242.1.20).

1. *Shares → New share*: Name `janhome`, Laufwerk `daten`, Ordner `home/jan`, *Share via NFS* und *NFS clients may write*, unter *NFS CLIENTS* die Adresse oder das Netz des Clients, *Save*.
2. Auf der Box: `cat /etc/exports` – die Zeile von `/mnt/daten/home/jan` enthält `anonuid=<uid von jan>` (`id -u jan`), jede andere Freigabe `anonuid=65534`. `ls -ld /mnt/daten/home/jan` zeigt weiter `drwx------ jan users`.
3. Auf dem Client: `sudo mount 10.242.1.20:/mnt/daten/home/jan /mnt/test && ls /mnt/test && touch /mnt/test/von-nfs` – Lesen und Schreiben gehen.
4. Auf der Box: `ls -l /mnt/daten/home/jan/von-nfs` – die Datei gehört `jan:users`; jan sieht sie über SMB und unter *My ShareOS*.
5. Die Freigabe wieder löschen (der Ordner bleibt): die Zeile ist aus `/etc/exports` verschwunden.

## 14zu. Fortschritt beim Kopieren in Apps (0.3.0-beta.14)

Braucht ShareExplorer oder ShareFinder ab 1.1.0 (APPS → Store) und eine große Datei (einige GB) auf der Box.

1. ShareExplorer öffnen, die große Datei kopieren (Strg+C) und in einen anderen Ordner einfügen (Strg+V). Nach etwa 3 Sekunden erscheint unten rechts ein Fenster: „1 Element wird kopiert“, Balken, „… % · … von …“, nach einigen Sekunden Geschwindigkeit und Restzeit.
2. Währenddessen per SSH: `ls /tmp/shareos-filejobs/*/` zeigt `total`, `done`, `pid`; `cat /tmp/shareos-filejobs/*/total /tmp/shareos-filejobs/*/done` (KB) passt zur Anzeige. `top` zeigt `cp` und ab und zu `du` – die Oberfläche bleibt bedienbar.
3. Warten bis zum Ende: Das Fenster verschwindet, „Eingefügt.“, die Datei ist da und gleich groß (`ls -l`). `/tmp/shareos-filejobs` ist leer.
4. Noch einmal kopieren und im Fenster **Abbrechen**: „Abgebrochen. Was schon kopiert war, bleibt.“ – `ps | grep -E 'cp |du '` zeigt nichts mehr davon; im Zielordner liegt eine unvollständige Datei, die man löschen kann.
5. Verschieben in einen Ordner **desselben** Laufwerks: sofort fertig, kein Fenster. Verschieben auf ein **anderes** Laufwerk (z. B. USB): Fenster wie beim Kopieren, „wird verschoben“.
6. Dasselbe einmal in ShareFinder.
7. **Hochladen:** eine Datei von mehr als 64 MB (am besten einige GB) vom Computer in ShareExplorer ziehen. Das Fenster zeigt „1 Element wird hochgeladen“ mit Menge, Geschwindigkeit und Restzeit; am Ende „Hochgeladen.“, die Datei ist da und gleich groß. Noch einmal und **Abbrechen**: im Ordner bleibt nichts zurück (`ls -la` zeigt keine `.….part`).
8. **Baum:** in ShareExplorer einen Ordner anlegen (Strg+Umschalt+N) – er steht sofort links im Baum; umbenennen und löschen ebenso.

## 14zt. Weckalarm der MCU (0.3.0-beta.13)

Nur DNS-320L, DNS-320 rev B, DNS-327L (Boxen mit MCU-Uhr). Geht das Einschalten schief, bleibt die Box aus und wird mit der Netztaste gestartet – Daten sind nicht in Gefahr.

1. Per SSH: `shareos-power status` – unter `alarm` steht der Weckalarm oder „Wakeup alarm disabled“.
2. Dreimal `dns320l-daemon -x ReadAlarm`: jedes Mal dieselbe Zeile. Das Lesen ändert nichts mehr an der MCU.
3. System → Power & reset → *Schedule*: einschalten, für heute Ausschalten in 5 Minuten und Einschalten 10 Minuten danach eintragen, *Save*.
4. `dns320l-daemon -x ReadAlarm` zeigt „Wakeup alarm set to: <heute> <Einschaltzeit>“ – ohne „(elapsed)“.
5. Die Box fährt zur Ausschaltzeit herunter und geht zur Einschaltzeit von selbst an. Danach: `grep shareos-power /var/log/messages` zeigt „scheduled switch-off, back on …“.
6. Zeitplan wieder ausschalten (oder die eigenen Zeiten eintragen), *Save*: `dns320l-daemon -x ReadAlarm` zeigt „Wakeup alarm disabled“ bzw. das nächste Einschalten.

## 14zs. Korrekturen aus dem Code-Review (0.3.0-beta.9)

Nichts Neues zu bedienen; die Schritte prüfen, ob die Korrekturen auf einer echten Box wirken. Alle Befehle als root über SSH.

**Browser-Cache**

1. Das Update wie gewohnt über *System → Firmware* einspielen, die Seite dabei zusätzlich in einem zweiten Browser-Tab offen lassen.
2. Nach dem Neustart zeigt die Seite die neue Version, ohne dass der Browser-Cache geleert wird; der zweite Tab lädt sich einmal selbst neu („ShareOS wurde aktualisiert – die neue Oberfläche wird geladen …“).
3. `curl -sk https://<Box>/version.txt` zeigt die installierte Version.

**Anzeigen**

4. *Übersicht*: Eine Platte im Standby hat einen abgeblendeten Punkt und SCHLÄFT (Standby-Zeit abwarten oder `hdparm -y /dev/sda`).
5. *Dienste*: einen Dienst stoppen und starten – die Liste folgt innerhalb von Sekunden. `killall ksmbd.mountd`: Die Seite zeigt den Dienst nach ihrer nächsten Auffrischung (höchstens 30 s) als gestoppt, ohne neu zu laden.
6. Netzwerkkabel 30 s ziehen: Im Kopf steht OFFLINE, mit Kabel wieder ONLINE.
7. *System → Firmware*: den *Update-Kanal* auf beta und zurück stellen; `uci get shareos.update.channel` folgt jedes Mal.

**Temperatur und Überwachung** (dauert etwa 15 Minuten; der Lüfter behält seine Drehzahl, solange der Daemon gestoppt ist)

8. `killall dns320l-daemon`. Nach etwa 90 s zeigt die Übersicht „–“ bei der Temperatur, und die Hardware-Seite meldet die Gerätesteuerung nicht mehr als aktiv.
9. `shareos-notify check`: *System → Meldungen* zeigt *Temperatur der Box nicht lesbar*.
10. `/etc/init.d/S05board restart`: Temperatur und Lüfter sind wieder da; nach dem nächsten `shareos-notify check` ist die Meldung weg.
11. `killall rpcd`: Die Oberfläche ist nach wenigen Sekunden wieder da (neu anmelden); `grep shareos-supervise /var/log/messages` zeigt den Neustart.

**SMART**

12. `rm -f /tmp/shareos-storage/smart-*.json; shareos-notify check`: Die Dateien sind wieder da (die Prüfung liest SMART selbst, wenn die Werte älter als 6 Stunden sind). Eine Platte im Standby wird dafür nicht geweckt.
    Seit 0.4.0-beta.7 fragt ein eigenes Werkzeug die Platten (`shareos-smart`), nicht mehr der Dienst hinter der Weboberfläche, der einen Aufruf nach dem anderen beantwortet. Bei wachen Platten: `touch -d @$(( $(date +%s) - 2400 )) /tmp/shareos-storage/smart-*.json; time ubus call shareos.storage status >/dev/null` antwortet in deutlich unter einer Sekunde (vorher über eine Sekunde je Platte), und innerhalb einer Minute zeigt `ls -l /tmp/shareos-storage/` die Dateien mit der aktuellen Uhrzeit.

**Geheimnisse**

13. *Freigaben → Benutzer*: einem Benutzer ein neues Passwort geben und sich damit vom PC an einer Freigabe anmelden (das SMB-Passwort geht jetzt über die Standardeingabe an `ksmbd.adduser`).
14. *Cloud*: eine WebDAV- oder SFTP-Verbindung mit Passwort anlegen und einen Job damit laufen lassen. `grep -A6 '^\[<Name>\]' /etc/shareos/cloud/rclone.conf` zeigt `pass = ` mit einem verschleierten Wert.
15. *System → Benachrichtigungen*: *Testnachricht* kommt an (E-Mail und Push).
16. Falls genutzt: dynamisches DNS *Jetzt aktualisieren*, die Seite des DNS-Filters, autobrr, Syncthing und Tailscale (*Verbinden* mit Auth-Key) arbeiten wie vorher.
17. Während der Schritte 13–16: `while :; do ps w | grep -E 'curl|mkpasswd|ksmbd.adduser|rclone' | grep -v grep; sleep 0.2; done` in einem zweiten SSH-Fenster zeigt kein Passwort, kein Token und keinen Schlüssel.

**Dateien**

18. *Dateien*: einen Ordner mit mehreren GB kopieren – die Oberfläche bleibt währenddessen bedienbar, und der Ordner ist danach vollständig.

**Ausschalten während eines Updates**

19. Ein Update starten und in einem zweiten Tab *Neustart* drücken, während Kernel oder System geschrieben werden: wird abgelehnt mit „Jetzt nicht: Das Update wird gerade installiert. Bitte warten, bis es fertig ist.“, und die Seite bleibt, wie sie ist (kein „Neustart“-Bildschirm). Ist das Update geschrieben, fordert die Firmware-Seite zum Neustart auf. (Auch die Netztaste wird in dieser Phase ignoriert – das nicht durch Gedrückthalten ausprobieren.)

**Rettungsmodus** (nicht absichtlich herbeiführen; nur falls die Box je dort landet – langsam blinkende orange USB-LED)

20. `ssh root@<IP>` wird abgelehnt. USB-Taste (oder Reset-Taste) drücken: Die LED blinkt schnell, `ssh root@<IP>` (Passwort `shareos`) geht 30 Minuten lang.

## 14zr. DNS-Filter: aus- und wieder einschalten (0.3.0-beta.7)

Braucht den DNS-Filter eingeschaltet mit der Standardliste. Am besten verteilt der Router die Box als DNS-Server.

1. *Dienste*: Der DNS-Filter steht auf „läuft“ (grün).
2. `cat /etc/resolv.conf`: Ist die eigene Adresse der Box der einzige DNS-Server aus dem Netz, folgt der Router als zweite `nameserver`-Zeile.
3. Reiter DNS-FILTER: Haken bei *DNS-Filter einschalten* weg, *Speichern* → „aus“; *Dienste* zeigt ihn als gestoppt. Auf der Box antwortet `nslookup github.com` trotzdem (über den Router).
4. Haken wieder setzen, *Speichern* → etwa eine Minute „startet …“, dann „läuft“ mit der Regelzahl der Liste (nicht 0). Sobald „läuft“ dasteht, antwortet `nslookup doubleclick.net 127.0.0.1` mit `0.0.0.0`.
5. Zwei Minuten warten: weiter „läuft“; `uci get dnsfilter.main.enabled` = `1`; *Dienste* zeigt ihn als laufend.
6. Der Status zeigt *Lokale Namen* (die Namen der Box); `nslookup <Boxname>.<lokale Domain> 127.0.0.1` liefert die Adresse der Box, und ein anderes Gerät der lokalen Domain wird über den Router aufgelöst.
7. Box neu starten: Der Filter ist nach dem Booten wie vorher wieder an.

## 14zq. Fernzugriff für Transmission-Programme (0.3.0-beta.6)

Braucht die System-App `transmission-daemon`, die Transmission-App ab 1.4.0 (ShareOS-Apps) und einen Benutzer mit *Dateien*, z. B. `anna`. Auf einem PC oder Handy im Heimnetz: Transmission Remote GUI, Transmissionic oder Tremotesf.

1. *Dienste → Torrents*: „Ausgeschaltet“. *Fernzugriff für Torrent-Programme einschalten* ankreuzen, Ports 9091/9092, *Speichern* → Kennzeichen „läuft“, Adresse `http://<box>:9091/transmission/rpc` (und `https://<box>:9092/…`, wenn HTTPS an ist). Im Terminal: `netstat -ltn | grep 909` zeigt beide Ports.
2. Als `anna` anmelden, Transmission-App → *Einstellungen* → Reiter *Fernzugriff*: *Fernsteuer-Programme für mein Konto erlauben* ankreuzen → ein Passwort wie `k7wm-…` erscheint einmal (*Kopieren*). Der Reiter zeigt Host, Port, RPC-Pfad `/transmission/rpc` und den Benutzernamen.
3. Im Fernsteuer-Programm: Host = die Box, Port 9091, Pfad `/transmission/rpc`, Benutzer `anna`, das Passwort. Es zeigt annas Torrents; Download-Ordner erscheinen als `/home/Downloads` (`/<Wurzel>/<Pfad>`). Magnet-Link hinzufügen, anhalten, Ordner auf `/home/<Ordner>` ändern: klappt. Ein Ordner außerhalb von annas Ordnern (`/etc`, der eines anderen Benutzers) wird mit einer Meldung abgelehnt.
4. Mit dem Box-Passwort oder einem falschen Passwort: „401“ / Anmeldung schlägt fehl. Fünf falsche Passwörter hintereinander: Das Programm bekommt 10 Minuten lang „too many wrong passwords“ (`ls /tmp/shareos-tremote/`).
5. `curl -u anna:<Passwort> -H 'Origin: http://x' -d '{"method":"session-get"}' http://<box>:9091/transmission/rpc` → 403 (kein Zugriff aus dem Browser); `http://<box>:9091/` im Browser → 404, eine Weboberfläche gibt es nicht.
6. Von außerhalb des Heimnetzes (z. B. zum Test eine Portweiterleitung auf 9091, Handy im Mobilfunk): abgelehnt (403 „only from the home network“). Über Tailscale oder das VPN der Box klappt es.
7. App → *Neues Passwort*: Das Programm verliert den Zugriff, bis das neue eingetragen ist. Admin → *Dienste → Torrents* → *Passwort entziehen* bei anna: ebenso. App: Haken weg → `/etc/shareos/tremote/anna` ist weg.
8. Fernzugriff unter *Dienste → Torrents* ausschalten: Ports 9091/9092 sind zu; nach einem Neustart bleibt er aus (bzw. an, wenn er an war).

## 14zp. Tresor-Freigaben (0.3.0-beta.5)

Braucht ein Laufwerk mit ext4 (oder Btrfs) und zwei Benutzer mit SMB-Zugang, z. B. `jan` (Admin) und `anna`.
1. *Freigaben → Neue Freigabe* `tresor`, *jan* und *anna* „lesen & schreiben“, *Als Tresor …* anhaken, Standard-Dauer 15 Minuten, *Speichern*. *Gäste* und *NFS* sind ausgegraut. Die Karte zeigt *TRESOR* und *gesperrt*.
2. Am PC: `\\<box>` listet `tresor` nicht, `\\<box>\tresor` wird abgewiesen. Im Terminal: `getfacl /mnt/<laufwerk>/tresor` zeigt kein `user:anna` / `user:jan`.
3. Als `anna` anmelden → *Mein ShareOS*: Die Karte *tresor* hat *Entsperren*. Falsches Passwort: „wrong password“. Richtiges mit 5 Minuten: *offen bis HH:MM*, `\\<box>\tresor` geht für anna (eine Datei hineinkopieren). Von einem anderen PC als `jan` an der Freigabe anmelden: abgewiesen.
4. Admin *Freigaben*: Die Karte zeigt *anna: offen bis …* und *Jetzt sperren*. Warten, bis die Zeit um ist (oder *Jetzt sperren*): Binnen einer Minute verschwindet die Freigabe; ein offenes Explorer-Fenster von anna bekommt „Zugriff verweigert“.
5. `reboot`: Nach dem Start sind alle Tresore gesperrt.
6. Freigabe bearbeiten, *Als Tresor* abwählen: wieder eine normale Freigabe für jan und anna.

## 14zo. Neuzeichnen behält Eingaben und Scroll-Position (0.3.0-beta.2)

1. *System → Firmware*: *Datei* → eine `.sysupgrade.tar` wählen und sich im Dialog Zeit lassen (> 30 s): Die Datei steht beim ersten Mal da.
2. Gleiche Seite: Release-Text öffnen, nach unten scrollen, 1 Minute warten: Die Seite bleibt, wo sie ist.
3. Ersteinrichtung (oder *Benutzer → Neuer Benutzer*): Passwort langsam tippen, 10 s warten: Die Felder behalten ihren Inhalt.
4. Einen Benutzer speichern: Das Formular schließt wie bisher; *Neuer Benutzer* beginnt leer.
5. Neue (übernommene) Box: Nach der Anmeldung erscheint sofort der Einrichtungsassistent, nicht erst die Übersicht.

## 14zn. Härtung (0.3.0-beta.2)

1. Nach dem Update im Terminal: `sysctl kernel.kptr_restrict kernel.sysrq net.ipv4.conf.all.rp_filter` → `2`, `176`, `2`.
2. *System → Protokolle*: Das Kernel-Protokoll wird weiter angezeigt (die Box liest es als root).
3. Tailscale / OpenVPN (falls installiert) verbinden wie vorher; SMB, NFS und die Weboberfläche laufen.

## 14zm. Neue Box übernehmen (0.3.0-beta.2)

Braucht eine Box, die zurückgesetzt werden darf (Werkseinstellungen löschen die Einstellungen, nicht die Datenplatten).
1. Eine Box im Betrieb updaten: Sie behält ihr Passwort, SSH geht wie vorher (Updates sperren nie).
2. *System → Wartung → Werkseinstellungen* (oder Reset-Taste ≥ 15 s). Nach dem Neustart sagt die Anmeldeseite „Diese Box ist noch nicht eingerichtet …“; `ssh root@<box>` wird abgelehnt.
3. Ein Passwort wählen, ohne die Taste zu drücken: „Passwort festlegen“ bleibt ausgegraut.
4. Die USB-Taste vorne kurz drücken: Die Seite meldet „Taste erkannt …“. Genauso mit einem kurzen Druck auf die Reset-Taste (unter 5 s). Passwort zweimal eingeben (mind. 8), *Passwort festlegen*: Man ist angemeldet, der Assistent hat keinen Passwort-Schritt. SSH geht mit dem neuen Passwort.
5. Nach der Taste mehr als 2 Minuten warten: Das Fenster ist wieder zu („press the USB button first“).
6. Reset-Taste 5–10 s (Zugang zurücksetzen): Nach dem Neustart will die Box wieder übernommen werden; Daten, Benutzer und Freigaben bleiben.
7. ShareOS Desktop 0.2.3, *Box einrichten* an so einer Box: Sie fragt nach USB-Taste und Passwort und macht dann mit der Einrichtung weiter.

## 14zl. Ordner-Browser, Kopieren und Einfügen (0.3.0-beta.2)

1. *Freigaben → Neue Freigabe* → *Durchsuchen …*: Die Ordner des gewählten Laufwerks erscheinen. In einen Ordner gehen, *Nach oben* geht zurück. *Neuer Ordner* legt einen an und öffnet ihn. *Diesen Ordner wählen* trägt „Ordner auf dem Laufwerk“ ein.
2. *Dienste → Medienserver* → *Unterordner hinzufügen*: zuerst die Freigaben, dann ihre Ordner (z. B. `Medien/TV Shows` – mit Leerzeichen). Wählen, *nur Videos* einstellen, *Speichern*. Im Terminal: `grep media_dir /tmp/shareos-dlna/minidlna.conf` zeigt `media_dir=V,/mnt/<laufwerk>/Medien/TV Shows`; der Fernseher zeigt nur diesen Ordner.
3. *Entfernen* in der Zeile und *Speichern*: Der Ordner ist nicht mehr im Medienserver.
4. *Cloud → Neuer Auftrag*: Freigabe wählen, *Durchsuchen …* neben *UNTERORDNER*, Ordner wählen, Hochladen. Nur dieser Ordner kommt in der Cloud an. Die Auftragsliste zeigt `Freigabe <name> / <ordner>`.
5. Als normaler Benutzer mit *Dateien* unter *Meine Cloud*: Der Browser zeigt nur die eigenen Freigaben und den persönlichen Ordner. Ohne *Dateien*: Der Dialog sagt, dass der Ordner eingetippt werden muss.
6. *Freigaben → Dateien*: Dateien markieren, *Kopieren* → *Einfügen (n)* erscheint. In einen anderen Ordner gehen (oder Laufwerk/Freigabe wechseln), *Einfügen*: Die Dateien sind da, die Originale auch. Nochmal *Einfügen*: „already exists“. *×* entfernt den Knopf.
7. *Ausschneiden* → in einem anderen Ordner einfügen: Die Dateien sind verschoben, der Knopf ist weg. In einer Freigabe nur zum Lesen ist *Einfügen* ausgegraut; *Kopieren* geht dort weiter.

## 14zk. Normale Benutzer bleiben angemeldet (0.3.0-beta.1)

1. Als normaler Benutzer (kein Admin) in der Weboberfläche anmelden, eine beliebige Seite öffnen, neu laden (F5): die Seite bleibt, kein Login.
2. Abmelden, dann im Browser zurück und neu laden: der Login erscheint (die Sitzung wurde auf der Box beendet).

## 14zj. Transmission: eigener Peer-Port (0.3.0-beta.1)

1. Transmission-App öffnen → Einstellungen → Verbindung: Peer-Port auf z. B. `52140` setzen, speichern. Die App zeigt danach 52140 (auch nach Schließen und erneutem Öffnen).
2. Auf der Box: `cat /mnt/<laufwerk>/home/<konto>/.config/transmission-daemon/.shareos-peerport` → `52140`; `netstat -ltn | grep 52140` zeigt den Dienst.
3. Im Router den Port weiterleiten; in der App *Port testen*: offen.
4. Ungültige Werte geben eine Fehlermeldung statt „gespeichert“: `80`, `70000`, `22000` (Syncthing), `8200` (DLNA), der Port eines anderen Kontos.
5. Box neu starten: der Port bleibt 52140.

## 14zi. Einstellungen sichern mit Recovery-Modus (0.3.0-beta.1)

1. System → Allgemein → *Sichern*: ohne Passwort sind *HTTPS-Zertifikat mitsichern* und *Eigene CA mitsichern* ausgegraut. Ein Passwort eingeben (mindestens 6 Zeichen): beide lassen sich wählen. *Sicherung herunterladen*. Die Datei zeigt `host`, `created` und `version` lesbar, alles andere ist verschlüsselt.
2. Etwas ändern, das in der Sicherung anders ist (z. B. einen Benutzer löschen, eine Freigabe löschen).
3. *Wiederherstellen*: Datei wählen, Passwort, *Prüfen*. Die Vorschau zeigt Benutzer, Gruppen, Freigaben, Dienste, Apps, Zertifikat und eigene CA. *Wiederherstellen* → *Wiederherstellen und neu starten*.
4. Nach dem Neustart mit dem root-Passwort **aus der Sicherung** anmelden: die Seite **Recovery-Modus** erscheint. Alles ist angehakt; Netzwerk und Gerätename stimmen schon.
5. Z. B. eine App abwählen, *Übernehmen und neu starten*. Danach sind Benutzer und Freigaben wieder da (Freigaben → Benutzer; vom PC aus mit dem alten Passwort per SMB anmelden).
6. Apps → *Installiert*: die gewählten Apps werden nach dem Start installiert (Internet nötig; `grep shareos-restore-apps /var/log/messages`). Ohne Internet erscheint oben *Apps aus der Sicherung* mit *Apps aus Sicherung installieren*.
7. Mit eigener CA: unter Zertifikate stehen die für andere Geräte ausgestellten Zertifikate wieder in der Liste, ein PC mit installierter CA vertraut der Box weiter. Wenn *HTTPS-Zertifikat wiederverwenden* gewählt war, ist der Fingerabdruck derselbe wie vorher.
8. Noch einmal wiederherstellen und im Recovery-Modus *Nichts weiter übernehmen*: die Box bleibt so, nur Passwort, Netzwerk, Name, Zeitzone und Laufwerke kamen aus der Sicherung.

## 14zh. Syncthing, Transmission auf kleiner CPU, Zabbix für Apps (0.2.0-beta.20)

1. **Syncthing:** Apps → Store → **Syncthing** (bringt die System-App „syncthing“ mit, 12 MB). Als root öffnen: nach ein paar Sekunden *● Läuft*. *ID dieses Geräts* zeigt die ID und einen QR-Code.
2. Auf einem PC (Syncthing installiert) oder Handy (Syncthing-App) die ID der Box als Gerät hinzufügen. Die App zeigt oben die Anfrage → *Hinzufügen …* → *Speichern*. Unter *Andere Geräte* steht es als *verbunden*.
3. *＋ Ordner*: Name `Test`, Ordner `daten/SyncTest` (wird angelegt), teilen mit dem PC → *Speichern*. Auf dem PC den Ordner annehmen. Eine Datei, die dort auf dem PC landet, kommt auf der Box an (Dateibrowser), und umgekehrt. Der Ordner zeigt *aktuell*.
4. Einen Ordner vom PC an die Box teilen: die App zeigt *… möchte den Ordner … teilen* → *Annehmen …*, Ordner wählen, *Speichern*.
5. Ein **Benutzer** öffnet Syncthing über *Mein ShareOS*: eine andere ID, keine Geräte oder Ordner von root. Ordner nur in „Mein Ordner“ und seinen Freigaben; synchronisierte Dateien gehören ihm. `ps` zeigt ein `syncthing serve` pro Konto, `netstat -ltn` keinen Port 8384; die Sync-Ports sind 22000 (root) und 22000 + n.
6. *System → Prozesse*: Speicher von `syncthing` notieren (erwartet etwa 40–60 MB pro Konto).
7. **Transmission:** bei einem neuen Konto (oder nach Löschen von `.shareos-defaults` und der `settings.json` in seinem Zustandsordner) zeigen die Einstellungen 60/30 Peers, eine Download-Warteschlange von 3 und µTP aus; `top` zeigt `transmission-daemon` mit NI 10. Einen Wert ändern und die Box neu starten: der Wert bleibt.
8. **Firmware-Seite:** System → Firmware → *Prüfen*: *Versionen von GitHub* listet 3 Versionen, *Alle anzeigen (n)* den Rest, *Weniger anzeigen* klappt sie wieder ein.
9. **Transmission-Überwachungsordner** (sobald die Transmission-App ihn anbietet): einen Überwachungsordner in „Mein Ordner“ setzen, bei geschlossener App eine `.torrent`-Datei hineinkopieren – der Torrent erscheint in der App, die Datei heißt danach `.torrent.added`. Nach einem Neustart der Box ist er noch gesetzt. Für das Konto, an das autobrr seine Torrents übergibt, lässt er sich nicht setzen.
10. **Zabbix für Apps** (sobald die App Zabbix Agent Config `ShareOS.zabbix` nutzt): als Admin in der App den Server ändern → `shareos-zabbix status` zeigt ihn; einen PSK setzen → die App zeigt nur, dass ein Schlüssel gesetzt ist. Als Benutzer bekommt die App keinen Zugriff.

## 14zg. iPhone/iPad: SMB-Freigaben beschreibbar (0.2.0-beta.19)

1. `grep -c 'vfs objects = streams_xattr' /etc/ksmbd/ksmbd.conf` zählt jede Freigabe auf ext4/Btrfs (und den Abschnitt jedes persönlichen Ordners); Freigaben auf FAT/exFAT/NTFS haben es nicht.
2. iPhone/iPad, App *Dateien* → *Mit Server verbinden* → `smb://<box>`, als Benutzer mit Schreibrecht: Ordner anlegen, Datei hochladen, umbenennen, löschen – alles geht (vorher nur lesen).
3. Windows und macOS schreiben wie bisher.

## 14zf. DynDNS, Zertifikate, Drucker, USV (0.2.0-beta.18)

1. **DynDNS:** Bei duckdns.org einen Namen anlegen. System → Netzwerk → DynDNS: *DuckDNS*, Name und Token, *Speichern*. Rechts steht nach ein paar Sekunden *aktuell* mit der öffentlichen Adresse; `nslookup <name>.duckdns.org 1.1.1.1` zeigt sie. Falsches Token: *Fehler* und eine Meldung.
2. **Eigene CA:** *Zertifizierungsstelle anlegen*, *Für diese Box verwenden* (die Seite verbindet sich neu), *Stammzertifikat* herunterladen und auf dem PC als vertrauenswürdige Stammzertifizierungsstelle installieren: `https://<box>/` öffnet ohne Warnung. Ein Zertifikat für ein anderes Gerät ausstellen (z. B. `router.home.lan, 192.168.1.1`), Zertifikat und Schlüssel herunterladen.
3. **Let's Encrypt** (DynDNS mit DuckDNS oder Cloudflare): mit *Testmodus* *Zertifikat holen* – nach bis zu 3 Minuten *aktiv (Test)*. Dann ohne Testmodus. Bei Fehlern: `cat /tmp/shareos-acme.log`. *Abschalten* führt zurück zum selbstsignierten Zertifikat.
4. **Drucker:** System-App *ipp-usb + p910nd* installieren, Drucker per USB anschließen, Dienste → Drucker → *Drucker im Netzwerk freigeben*. Ein aktueller Drucker zeigt *Ohne Treiber (IPP over USB)*; Windows 10/11 findet ihn unter „Drucker hinzufügen“, ein Multifunktionsgerät scannt mit der App „Scannen“ bzw. „Mopria Scan“. Ein älterer Drucker zeigt Port 9100; *Testseite*. Drucker abziehen: verschwindet nach ein paar Sekunden.
5. **USV:** System-App *Network UPS Tools* installieren, USV per USB anschließen, Dienste → USV → *USV überwachen*, Herunterfahren *Nach einer Zeit auf Akku*, 2 Minuten. Akkustand und Modell erscheinen. Netzstecker der USV ziehen: Meldung „Stromausfall“, nach 2 Minuten fährt die Box herunter, danach schaltet die USV ab; Stecker wieder rein: USV und Box gehen an. Bei Problemen: `shareos-ups status`, `cat /tmp/shareos-ups/driver.log`.

## 14ze. Vorhandenes Laufwerk übernehmen (0.2.0-beta.17)

1. Eine Platte mit Daten (z. B. von Alt-F, ext4) einsetzen, die ShareOS noch nicht kennt. Speicher → Laufwerke: an der Platte erscheint **„sdX2 übernehmen“**.
2. Klicken, Namen eingeben (z. B. `daten`): das Laufwerk erscheint eingehängt, `ls /mnt/daten` zeigt die alten Ordner, nichts wurde gelöscht. War noch kein App-Bereich da, liegt er jetzt auf diesem Laufwerk (`APPS`).
3. Freigaben → neue Freigabe auf einen vorhandenen Ordner: die Dateien sind über SMB sichtbar.
4. Neustart: das Laufwerk wird wieder eingehängt. Der Knopf erscheint nicht mehr für diese Partition.

## 14zd. SMB-Kompatibilitätsmodus (0.2.0-beta.17)

1. Freigaben → Dienste → SMB: *Kompatibilitätsmodus (höchstens SMB 2.1)* einschalten. `grep protocol /etc/ksmbd/ksmbd.conf` zeigt `server max protocol = SMB2_10`.
2. Unter Windows alle Explorer-Fenster zur Box schließen, `net use * /delete /y`, Freigabe neu öffnen. `Get-SmbConnection | Select-Object ServerName,Dialect,Signed` zeigt `2.1`. Eine große Datei kopieren: mit Signatur etwa 9–14 MB/s (DNS-320L), mit SMB 3 und Krypto-Einheit (Standard) etwa 19–23.
3. Ausschalten: die Zeile verschwindet, nach dem Neuverbinden wieder `3.1.1`.
4. Krypto-Einheit: `lsmod | grep cesa` zeigt `marvell_cesa`; nach einer signierten Kopie zeigt `dmesg | grep AES-CMAC` „AES-CMAC signatures through cbc(aes)“, `top` beim Kopieren `irq/…-f1030000` statt eines ksmbd-Threads mit über 60 %.

## 14zd. SMB, Platten übernehmen, Zeitplan, Kopf (0.2.0-beta.17)

1. SMB-Signatur über die Krypto-Einheit: `lsmod | grep marvell_cesa` zeigt das Modul, `cat /sys/module/ksmbd/parameters/cbc_cmac` zeigt `Y`. Vom Windows-PC eine große Datei kopieren: etwa 18–23 MB/s (vorher 6–11). In PowerShell zeigt `Get-SmbConnection | fl Dialect,Signed` `3.1.1` und `True`.
2. Freigaben → Dienste → SMB → *Kompatibilitätsmodus (höchstens SMB 2.1)* einschalten, *Speichern*; am PC neu verbinden: `Dialect` ist `2.1`. Wieder ausschalten: `3.1.1`.
3. Eine Platte mit Daten von Alt-F oder der D-Link-Firmware einbauen: Speicher → Laufwerke zeigt **„<partition> übernehmen“**. Klicken: das Laufwerk erscheint, die Dateien sind da, nichts wurde gelöscht. Ein RAID 1 von Alt-F erscheint als Spiegel.
4. System → Energie & Reset: ohne Zeiten steht *Keine Zeiten eingerichtet.* und *aus*. *Einrichten* öffnet die Tabelle; heute *aus* 3 Minuten und *an* 6 Minuten voraus eintragen, *Speichern*: die Übersicht zeigt den Tag mit *an … · aus …*, das nächste Einschalten mit Datum und *aktiv*. Die Box schaltet sich zur Aus-Zeit von selbst aus und zur An-Zeit wieder ein. *Ausschalten* oben rechts nennt im Dialog das nächste Einschalten.
5. Kopf mit mehreren Hinweisen (Update, Meldung, VPN, Apps) im schmalen Fenster: alles bleibt in einer Zeile, der Rest steht hinter **+N**; ein Klick öffnet die Liste, ein Klick daneben schließt sie. Die Meldung „Update verfügbar“ zählt nicht zu *MELDUNG*, solange *UPDATE* angezeigt wird.
6. Als Benutzer: *Mein ShareOS* hat den Reiter **APPS** mit allen Apps; auf der Startseite stehen nur die Favoriten. Als Admin: System → Allgemein zeigt *Gerät & Zugang* zwischen *App & Widgets* und *Über*.
7. DNS-320 rev A (Tester gesucht): Nach dem Flashen startet die Box durch und bleibt an.

## 14zc. OneDrive (0.2.0-beta.16)

Braucht ein Microsoft-Konto mit OneDrive und rclone (Cloud → rclone installieren).

1. Cloud → *Konto hinzufügen* → Microsoft OneDrive: anmelden, Adresse einfügen, *Hinzufügen*. `grep -A6 '^\[<name>\]' /etc/shareos/cloud/rclone.conf` zeigt `drive_id` und `drive_type`. *Testen* zeigt die Ordner; ein Download-Auftrag läuft ohne SSH.
2. Dasselbe als Benutzer unter *Mein ShareOS* → Cloud: das Konto landet in `~/.config/rclone/rclone.conf` des Benutzers.
3. Freigabe mit Pfad im persönlichen Ordner eines Benutzers (z. B. `home/anna`), Admin-Auftrag *Herunterladen* dorthin, *Jetzt starten*: `ls -la /mnt/<laufwerk>/home/anna` zeigt die neuen Dateien als `anna users`; der Benutzer öffnet sie über SMB.

## 14za. Zabbix-Agent (0.2.0-beta.15)

Braucht einen Zabbix-Server 7.0 oder neuer im Netz (z. B. den auf der Arbeit oder einen Test-Server im Proxmox).

1. Apps → Store → System-Apps → **Zabbix Agent** installieren. `ls -l /opt/shareos/sysapps/` zeigt `zabbix-agent` als Ordner im Flash (kein Link aufs Laufwerk). `shareos-zabbix status`: `"installed": true`, `"running": false` – ohne Server startet er nicht.
2. `echo '{"enabled": true, "server": "<zabbix-server>"}' | shareos-zabbix set` → `"running": true`. `ps | grep [z]abbix` zeigt drei Prozesse des Benutzers `zabbix` (main, collector, active checks), `netstat -tln | grep 10050` ist leer.
3. Arbeitsspeicher: `for p in $(pgrep zabbix-agentd); do grep VmRSS /proc/$p/status; done` – zusammen nur wenige MB (bitte die Zahlen notieren).
4. Im Zabbix-Server die Vorlage `docs/zabbix/shareos_template.yaml` importieren, einen Host mit dem Namen der Box anlegen (Vorlagen *Linux by Zabbix agent active* und *ShareOS by Zabbix agent active*). Nach 1–2 Minuten: *Neueste Daten* zeigt CPU, Speicher, Netzwerk und `Box: temperature`. *Erkennungsregeln → Disks in the bays / RAID arrays → Jetzt ausführen*: die Platten (ohne USB-Stick) und das RAID erscheinen, mit Temperatur und Bewertung wie unter *Speicher → Gesundheit*.
5. Verschlüsselt: `openssl rand -hex 32` (auf dem PC), dann `echo '{"psk_identity": "<box> PSK", "psk": "<schlüssel>"}' | shareos-zabbix set`; im Host in Zabbix *Verschlüsselung → PSK* mit denselben Werten. Die Werte kommen weiter, `shareos-zabbix log` zeigt keine TLS-Fehler.
6. Eine Platte schlafen lassen (`hdparm -y /dev/sdb`), 30 Minuten warten: `shareos-zabbix get disk sdb standby` → `1`, die Temperatur bleibt der letzte Wert, `hdparm -C /dev/sdb` zeigt weiter *standby*.
7. `grep zabbix /etc/crontabs/root` zeigt `*/30 … shareos-zabbix collect`. Box neu starten: der Agent läuft wieder (Dienste → Status: „Überwachung (Zabbix-Agent)“). `echo '{"enabled": false}' | shareos-zabbix set`: gestoppt, keine Cron-Zeile mehr, bleibt nach einem Neustart aus.
8. System-App entfernen: der Agent hält an.

## 14zb. Start-Protokoll und Zeitplan (0.2.0-beta.15)

1. Box neu starten, 6 Minuten warten. System → Protokolle → *Start-Protokoll …*: der Start erscheint mit Datum; Auswahl zeigt Systemprotokoll, Kernel, Adressen, Routen, Ports, Prozesse, Laufwerke und RAID. Im Terminal: `shareos-bootlog list`, `ls -l /etc/shareos/bootlog` (je wenige KB).
2. Noch drei Mal neu starten: `shareos-bootlog list` zeigt nur die neuesten 3.
3. System → Energie & Reset → *Zeitplan*: einschalten, für heute Ausschalten in 5 Minuten und Einschalten 10 Minuten danach eintragen, *Speichern*. Die Seite zeigt das nächste Aus- und Einschalten; `shareos-power status` zeigt dieselben Zeiten und unter `alarm` den Weckalarm.
4. Zum Ausschalten fährt die Box sauber herunter; zur Einschaltzeit geht sie von selbst an (DNS-320L, DNS-320 rev B, DNS-327L). `grep shareos-power /var/log/messages` bzw. das Start-Protokoll zeigt „scheduled switch-off, back on …“.
5. Läuft ein RAID-Aufbau, wird das Ausschalten übersprungen (Meldung im Protokoll). Zeitplan ausschalten: `shareos-power status` → kein nächstes Ein-/Ausschalten, `grep shareos-power /etc/crontabs/root` ist leer.

## 14z. Neu in 0.2.0-beta.13 / beta.14

1. Erst *Paperless*, dann *Freigaben* öffnen: die Freigaben erscheinen (vorher blieb die Paperless-Seite stehen).
2. System → Terminal → *In eigenem Fenster ↗*: ein Fenster (kein Tab) öffnet sich mit funktionierender Shell; die Seite zeigt „Das Terminal läuft in einem eigenen Fenster“, *Hier anzeigen* holt es zurück.
3. BeatBox → *⚡ An WinWeb*: WinWeb Player öffnet sich und kann Dateien von der Box öffnen (*+ Von der Box*).
4. Öffnet eine einfache App eine App mit mehr Rechten (z. B. SysMon, NetTunnel), bekommt diese **keinen** Zugriff (keine Dateien in dem Fenster).
5. (beta.14) `ls -ld /mnt/*/.shareos` zeigt `drwx--x--x`; die System-App autobrr startet (APPS → autobrr oder `shareos-autobrr start`).

## 14y. Berechtigung notify (0.2.0-beta.12)

Braucht eine App mit der Berechtigung `notify` (z. B. HomePing in einer Version, die sie nutzt) – oder eine eigene Test-App mit einer Aufgabe, die `shareos-app-notify warn test "Test" "Hallo"` aufruft.

1. APPS → die App → *Berechtigungen*: das Schild *Meldungen senden* mit seiner Erklärung.
2. Aufgabe der App ausführen (APPS → Aufgaben → *Jetzt ausführen*): Unter System → Meldungen steht „<App>: Test“ mit dem Text; mit eingerichteter E-Mail oder Push kommt sie auch dort an.
3. Eine Aufgabe, die `shareos-app-notify clear test` aufruft, markiert die Meldung als erledigt.
4. Mehr als 20 Meldungen pro Stunde werden abgelehnt (`too many messages` im Protokoll der Aufgabe).
5. App entfernen: ihre offenen Meldungen werden als erledigt markiert.

## 14u. Berechtigungen sysinfo, netcheck, docker, tuya (0.2.0-beta.11)

Braucht die Apps SysMon, HomePing und DockerDeck in einer Version mit diesen Berechtigungen (ShareOS-Apps) – oder eine eigene Test-App.

1. Als root SysMon öffnen: CPU, Arbeitsspeicher, Temperatur und Lüfter entsprechen der Übersicht von ShareOS; die Prozessliste zeigt z. B. `rpcd`, `uhttpd`, `smbd`/`ksmbd`. Im Terminal `sleep 600 &` starten, in SysMon beenden: `ps | grep [s]leep` ist leer. `rpcd` beenden wird abgelehnt.
2. HomePing: den Router (Ping), die Box selbst (`tcp` Port 22) und eine Weboberfläche (`http://…`) eintragen – grün mit Zeiten. Ein ausgeschaltetes Gerät wird rot.
3. DockerDeck: einen Docker-Host mit freigegebener API eintragen (`http://<server>:2375`; am Server z. B. `-H tcp://0.0.0.0:2375` nur im Heimnetz). Die Container erscheinen mit Zustand; *Neu starten* startet einen Container wirklich neu (`docker ps` am Server), *Protokoll* zeigt seine Ausgabe.
4. TuyaPulse (Version mit `tuya`): *Suchen* findet die Tuya-Geräte im Heimnetz (IP, Geräte-ID, Protokoll). Ein Gerät mit seinem Local Key (aus der Tuya-Cloud, z. B. mit `tinytuya wizard`) anlegen: der Schalter schaltet das echte Gerät, der Zustand stimmt mit der Smart-Life-App überein. Ein falscher Local Key ergibt eine Fehlermeldung. Im Terminal geht dasselbe mit `shareos-tuya discover 6` und `shareos-tuya status <ip> <id> <key> 3.3`.
5. Als normaler Benutzer (z. B. anna) öffnen: die Apps melden „no access“.
6. System → Backup: die Datei enthält `dockerhosts`.

## 14t. Persönlicher Ordner für Admins (0.2.0-beta.10)

1. Als root ShareNotes (oder eine andere App mit `files`) öffnen und eine Notiz anlegen: unten steht `Box: 🏠 home/notes/`. Im Terminal: `ls -la /mnt/<apps-laufwerk>/home/root/notes/` zeigt die Notiz; `/mnt/<apps-laufwerk>/home/root` hat `drwx------ root`.
2. Oben auf dem Laufwerk (`ls /mnt/<laufwerk>/`) entsteht kein neuer Ordner `notes`.
3. Im Dateibrowser von root steht „Persönlicher Ordner“ an erster Stelle, danach die Laufwerke wie bisher.
4. Ein Admin-Konto mit eigenem persönlichen Ordner (z. B. jan): Apps legen ihre Dateien unter `/mnt/<laufwerk>/home/jan/` ab.
5. Alte Notizen von oben umziehen: `mkdir -p /mnt/daten/home/root && chmod 700 /mnt/daten/home/root`, dann `mv /mnt/daten/notes /mnt/daten/home/root/` – ShareNotes zeigt sie danach wieder.

## 14s. FAV APPS und Darstellung (0.2.0-beta.10)

1. Als root: Apps → Installiert – jede Web-App hat oben rechts einen kleinen Stern (System-Apps wie nano nicht). Zwei Apps anklicken: der Stern füllt sich, über „Installierte Apps“ erscheint die Leiste **FAV APPS** mit beiden Apps (in der Reihenfolge des Markierens). Auch in der Tabellenansicht steht der Stern neben dem Namen.
2. Übersicht: die Leiste steht direkt über „Status“. Ein Klick auf ein Symbol öffnet die App (in der Seite oder im eigenen Fenster, wie eingestellt).
3. System → Darstellung → **FAV APPS**: „Namen unter den Symbolen zeigen“ aus → nur Symbole; „App-Leiste anzeigen“ aus → die Leiste ist in Übersicht und Apps weg. Wieder einschalten. Im Terminal: `uci show shareos.ui | grep fav`.
4. Als Benutzer (z. B. anna) anmelden: Mein ShareOS → Meine Apps hat Sterne; ein Favorit erscheint oben als Leiste. annas Favoriten sind unabhängig von denen von root; Darstellung → beide Schalter wirken nur für anna (`uci show accounts.anna | grep fav`).
5. Darstellung bei breitem Fenster: die Felder stehen in zwei Spalten; Fenster schmal ziehen (oder Handy): untereinander, volle Breite.
6. Die Reiter Apps, Cloud und Paperless zeigen kein „NEU“ mehr.
7. Per SSH anmelden: die Begrüßung lautet `ShareOS 0.2.0-beta.10 on <Modell>: web interface http://<ip>/, link … Mbit/s.` (kein „test system“, kein Passwort).

## 14r. autobrr (0.2.0-beta.9)

Braucht ein Apps-Laufwerk, die System-Apps `autobrr` und `transmission-daemon` und eine App mit der Berechtigung `autobrr` (ShareOS-Apps).

1. Apps → Store → System-Apps → **autobrr** installieren. Nach etwa einer Minute: `ps | grep [a]utobrr` zeigt den Dienst unter dem Benutzer `autobrr`; Dienste → Status: „Download-Automatik (autobrr)“ läuft.
2. Im Terminal: `/usr/sbin/shareos-autobrr status` – `"ready": true`, `ls -la /mnt/<laufwerk>/.shareos/autobrr` gehört `autobrr` (0700), `/etc/shareos/autobrr/secret.json` nur root.
3. In der App das Konto für die Übergabe wählen (z. B. anna): `ls -ld /mnt/<laufwerk>/.shareos/autobrr-drop` → `drwxrws--- anna autobrr`. annas Transmission neu starten: in ihren Einstellungen ist `watch-dir` dieser Ordner.
4. Weboberfläche einschalten und ein Passwort setzen: `http://<box>:7474` öffnet autobrr, Anmeldung mit `admin` und dem Passwort. Dort einen Indexer/IRC und einen Filter mit der Aktion *Watch dir* → `/mnt/<laufwerk>/.shareos/autobrr-drop` anlegen.
5. Eine `.torrent`-Datei zum Test in den Übergabe-Ordner kopieren (als root, `chown anna:autobrr`): sie verschwindet nach ein paar Sekunden und steht in annas Transmission.
6. `cat /proc/$(cat /tmp/shareos-autobrr/pid)/status | grep VmRSS` – etwa 40–60 MB. Box neu starten: autobrr läuft wieder. App: ausschalten → bleibt aus, auch nach einem Neustart.

## 14q. App-Ordner für Konten ohne „Dateien“ (0.2.0-beta.9)

1. Benutzer → ein Konto (z. B. lisa) mit Weboberfläche, aber **ohne** „Dateien“.
2. Als lisa anmelden → Mein ShareOS → ShareNotes öffnen: kein Hinweis „Kein Zugriff auf die Ordner der Box“, unten steht `Box: 🏠 app/notes/`.
3. Eine Notiz anlegen. Im Terminal (als root): `ls -la /mnt/<apps-laufwerk>/.shareos/userdata/lisa/notes/notes/` zeigt `note_….json`, Besitzer lisa; der Ordner `userdata/lisa` hat `drwx------`.
4. Als lisa: Mein ShareOS zeigt weiterhin keinen Dateibrowser; per SMB ist der Ordner nicht zu sehen.
5. Box neu starten bzw. App neu öffnen: die Notiz ist noch da (auch in einem anderen Browser).
6. Apps → Installiert → ShareNotes entfernen: `userdata/lisa/notes` ist weg. Konto lisa mit „Daten löschen“ entfernen: `userdata/lisa` ist weg.

## 14p. Dienste der System-Apps (0.2.0-beta.9)

1. Nach dem Update im Terminal: `ls /etc/init.d` zeigt `S90services`, kein `S93tailscale`, `S94vpn`, `S95transmission`, `S96dlna` mehr; `/usr/lib/shareos/apphooks` gibt es nicht mehr.
2. `shareos-apps services list` listet die installierten Dienste, z. B. `tailscaled` mit `control` `tailscale`. Bei Paketen von vor beta.9 steht `"legacy": true`.
3. Dienste → Status: Fernzugriff (Tailscale), VPN (OpenVPN), Torrents (Transmission), Medienserver (DLNA) – je nach installierten System-Apps – mit „läuft“ / „gestoppt“. Tailscale *Stoppen*: `ps | grep [t]ailscaled` ist leer; *Starten*: läuft wieder.
4. Dienste → Autostart: bei Tailscale den Haken *starten* entfernen, Box neu starten: `tailscaled` läuft nicht. Haken wieder setzen, neu starten: läuft (die Box ist von selbst wieder im Tailnet).
5. Nach einem Neustart im Systemprotokoll (`grep shareos- /var/log/messages`): `shareos-services` meldet die gestarteten Dienste, die Steuerungen (`shareos-tailscale`, `shareos-transmission` …) ihre Ausgabe.
6. System-App *tailscaled* entfernen und wieder installieren: Der Dienst hält an bzw. läuft gleich nach der Installation.
7. Eine eigene System-App mit `"service": { "control": "gibtsnicht" }` hochladen: abgelehnt mit „this ShareOS has no service controller“.

## 14ze. DNS-1200-05 (0.3.0-beta.20)

Vor dem ersten Update aus ShareOS liegt D-Links Firmware noch in der zweiten
Bank; **das erste Update schreibt diese Bank, D-Link ist danach weg.** Den
Weg zurück also zuerst testen.

1. D-Links Weboberfläche: *System Management → Firmware Upgrade* →
   `ShareOS-<version>-DNS-1200-05-rev-Ax.bin` → *Apply*. Die Box startet
   von selbst in ShareOS neu.
2. `http://<Box-IP>/`, einen USB-Stick einstecken oder abziehen (ab 90
   Sekunden nach dem Start): Die Seite lässt das root-Passwort wählen; dem
   Assistenten folgen. `grep shareos-claim /var/log/messages` zeigt das
   USB-Gerät.
3. Nach einer Minute: `shareos-bank status` zeigt die laufende Bank
   bestätigt (Zustand `1` für sie, `0` für die andere).
4. Eine Einstellung ändern (z. B. den Gerätenamen), neu starten: Die
   Einstellung ist noch da (`mount | grep overlay` zeigt `jffs2` auf
   `mtd:cfg2`). SSH geht vor und nach dem Neustart, mit demselben
   Host-Schlüssel (`/etc/dropbear` ist ein Verzeichnis).
5. Werksreset in der Weboberfläche, dann mit der Reset-Taste beanspruchen
   (halten, bis das Display „Reboot System“ zeigt): Die Seite lässt sofort
   das Passwort wählen; der nächste `reboot` läuft über den Mikrocontroller
   (aus, etwa 30 Sekunden später wieder an), und das Display zeigt wieder den
   Namen.
6. Die Ein/Aus-Taste halten, bis das Display „Shutdown System“ zeigt: Die
   Box fährt herunter und schaltet sich etwa 30 Sekunden später aus.
7. Weg zurück (nur vor dem ersten Update): `shareos-bank switch`, neu
   starten – D-Link startet und bestätigt seine Bank.
8. Update: ShareOS wieder wie in Schritt 1 installieren, dann auf der
   Firmware-Seite eine neuere `.sysupgrade.tar` installieren (von GitHub oder
   als Datei). Die Box startet in die andere Bank neu; die Firmware-Seite
   zeigt das Ergebnis, die Einstellungen bleiben. `shareos-bank status` zeigt
   zwei ShareOS-Bänke.

## 14zg. Ersteinrichtung: was auf den Platten ist

Der letzte Schritt der Ersteinrichtung (*System → General → Run first-time
setup again* zeigt sie erneut):

1. Platten mit einem Dateisystem oder RAID einer anderen Firmware (Alt-F,
   D-Link, ein anderes ShareOS) und noch kein Laufwerk eingerichtet: *Data
   found on the disks* mit den Partitionen; der Knopf heißt *Done & take over
   drives* und führt zu *Storage* **ohne** den Assistenten (er würde löschen) –
   *Take over …* steht an der Platte.
2. Leere Platten: *No file system found on the disks*; der Knopf heißt *Done &
   set up storage* und öffnet den Assistenten.
3. Keine Platte: *No hard disk found.* Laufwerke schon eingerichtet: kein
   Hinweis.

## 14zf. ShareOS Lite auf der DNS-323 (in Entwicklung)

Nur mit angeschlossener serieller Konsole (115200 8N1): Kernel und Startsystem
liegen einmal im Flash. Dateien: das Release oder das Artefakt `shareos-dns323-lite` eines Builds. Nie
`saveenv`.

1. **Start ohne System auf einer Platte**, ein USB-Stick (FAT/exFAT/ext4) mit
   `ShareOS-<ver>-DNS-323-Lite.sysupgrade.tar` steckt. Die Konsole meldet
   `no ShareOS system on a disk – fetching it into RAM (live)`, dann
   `package on sdb1 …`, und ShareOS startet. Ein Paket mit einem anderen
   Kernel als im Flash wird zuerst geschrieben (`writing uImage … do not
   switch off`), die Box startet von selbst neu.
2. **Ohne Stick und ohne Release auf GitHub:** `RESCUE MODE`, die Reset-Taste
   öffnet SSH für 30 Minuten; ein mit `scp -O … root@<Box>:/tmp/pkg/`
   kopiertes Paket wird übernommen, der Start läuft weiter.
3. **Live:** Auf jeder Seite steht der Hinweis *ShareOS is not installed yet*
   mit einem Knopf zu *Storage*; *Overview* zeigt *Booted from RAM*; *System →
   Firmware* installiert nichts, solange das System aus dem RAM läuft.
4. **Storage → eine Platte einrichten** mit ext4 (der Assistent sagt, dass das
   Laufwerk das System aufnimmt). Ein Dialog *ShareOS is installed* fragt nach
   dem Neustart; nach *Cancel* behält der Hinweis den Knopf *Restart now*. Ein
   Laufwerk mit anderem Dateisystem: Der Hinweis zeigt *Installation failed*
   mit dem Grund.
5. **Von der Platte:** Die Konsole meldet `system: slot a, ShareOS <ver> on
   /dev/sd…`; Einstellungen und Benutzer sind noch da; *Overview* zeigt
   *Booted from Disk*, *Settings are kept*; keine Meldung über
   Dateisystemfehler.
6. **Update** (*System → Firmware*, Datei-Upload mit der nächsten
   `.sysupgrade.tar`): nach dem Neustart `update: system <ver> goes into slot
   b`, `system: slot b …` und am Ende des Starts `system in slot b confirmed`.
7. **Strom:** Aus über die Weboberfläche und über die Power-Taste (die Box
   schaltet ab), Ein über die Taste – sie startet wieder von der Platte.
8. Die Platte mit dem System lässt sich unter *Storage* nicht löschen, solange
   es läuft.
9. **Der Stick als Ausweg, Reset-Taste:** Die Box läuft von einer Platte, der
   Stick mit dem aktuellen Paket steckt. Ausschalten, einschalten und die
   Reset-Taste halten, bis beide Platten-LEDs dreimal kurz blinken. Konsole:
   `reset button held at the start – the disks stay as they are – fetching it
   into RAM (live)`. Der Hinweis oben lautet *ShareOS was started from memory
   with the reset button.* Neustart ohne Taste: `system: slot …` von der
   Platte, Einstellungen wie vorher.
10. **Ein älteres Paket auf dem Stick** (und keines daneben): Start wie in 9.
    Die Konsole meldet `the package (ShareOS <alt>) is older than the box
    (ShareOS <ver>) – not used`, der Flash wird nicht geschrieben, die Box
    wartet im Rettungsmodus (rechte Platten-LED langsam).
11. **Zeichen der LEDs:** rechts schnell, während das System geholt wird; beide
    schnell und gleichzeitig, während `writing urootfs/uImage` auf der Konsole
    steht (ein neueres Paket); rechts langsam im Rettungsmodus. Links und
    rechts abwechselnd gehört zu einem Laufwerk, dessen Dateisystem sich nicht
    einhängen lässt – nur mit einer Platte probieren, die absichtlich
    beschädigt werden darf.

## 14zzi. Lüfter, schlafende Platten und NetBIOS (0.4.0-beta.7)

1. *System → Energie & Reset → Lüfter*: *Lüfter anhalten, solange die Laufwerke schlafen* einschalten. Schlafen alle Festplatten und ist die Box kühler als die dort eingestellte Temperatur, bleibt der Lüfter stehen; wacht eine Platte auf, läuft er wieder. SSDs und USB-Laufwerke zählen nicht.
2. Ein Laufwerk, das seine Schlafzeit nicht beachtet (*Speicher → Laufwerke*): Rund zwei Minuten nach dieser Zeit hält ShareOS es selbst an, und es wird als schlafend angezeigt.
3. *Freigaben → Dienste → SMB*: *Für ältere Geräte sichtbar (NetBIOS)* einschalten. Im Terminal zeigt `pidof shareos-nbns` eine Zahl; von einem Linux-PC mit den Samba-Werkzeugen listet `nmblookup -A <Adresse der Box>` den Namen der Box und die Arbeitsgruppe. Ausgeschaltet gibt es keine Zahl und keine Antwort.

## 14zzk. Viele Sensoren, die Seite nach einem Update (0.4.0-beta.8)

1. Mit einem Dutzend Sensoren, die alle 30 Sekunden einen Wert senden, *SensorBoard* ein paar Minuten auf *Tag* offen lassen: Die Kurven sind da, und niemand wird abgemeldet. Im Terminal zeigt `pidof rpcd` vorher und nachher dieselbe Zahl.
2. Ohne so viele Sensoren: `echo '{"ids":[1],"from":'$(($(date +%s) - 86400))',"to":'$(date +%s)',"step":300}' | shareos-sensors data` antwortet mit `"step": 300` und je fünf Minuten einem Mittelwert, dem kleinsten und dem größten Wert des ersten Sensors.
3. DNS-1200-05: Nach dem Neustart eines Updates sofort *System → Firmware* öffnen. Dort steht *Das neue System läuft*, und es wird kein Neustart verlangt; nach etwa einer Minute erscheint das Ergebnis des Updates, ohne die Seite neu zu laden. In dieser Minute warnen *Neustart* und *Ausschalten* unter *System → Energie & Reset*, dass die Box zur vorherigen Version zurückkehren würde – *Abbrechen* wählen; das Zurücksetzen auf Werkseinstellungen beginnt nicht und bittet zu warten. (Schon das erste Update auf 0.4.0-beta.8 zeigt das: Das neue System zeichnet die Seite.)
4. Update-Kanal: Auf einer **neuen** Box oder nach dem Zurücksetzen auf Werkseinstellungen ist im Schritt *Updates* der Ersteinrichtung *Beta* ausgewählt, und bei *Stable* steht, dass es bis zur nächsten fertigen Version keine Updates gibt. Unter *System → Firmware* *Stabil (Releases)* wählen: Die Seite sagt, dass es noch keine fertige Version gibt, und nennt den Kanal *Beta*; *Jetzt prüfen* sagt dasselbe und nicht „aktuell“. Zurück auf *Beta (auch Vorabversionen)* sind die Versionen wieder aufgelistet. Eine eingerichtete Box behält ihren Kanal.

## 14zzl. DNS-Filter im Hintergrund (0.4.0-beta.8)

1. *DNS-FILTER*: einschalten und speichern. Die Seite sagt *Änderung wird übernommen …*, dann, dass AdGuard Home startet. Währenddessen *Übersicht*, *Speicher* und *Freigaben* öffnen: Sie antworten wie sonst (auf einer DNS-323 etwas langsamer; dort dauert der Start rund vier Minuten).
2. Wenn er läuft: 30 Sekunden pausieren, einen lokalen Eintrag hinzufügen und entfernen, Listen aktualisieren. Jedes Mal steht dort *Änderung wird übernommen …* und danach das Ergebnis.
3. Ein AdGuard Home, das hängt: `kill -STOP $(cat /tmp/shareos-dnsfilter/pid)` im Terminal. Die Weboberfläche bleibt schnell, auch auf *DNS-FILTER*, und der Filter lässt sich dort ausschalten (das dauert bis zu 15 Sekunden). Danach wieder einschalten.
4. Auf einer Box mit 128 MB oder weniger sagt die Seite vor dem Einschalten, dass der Start länger dauert, oder, ohne Auslagerungsspeicher, dass er vielleicht nicht gelingt.

## 15. Tasten

- **Reset-Taste** (Loch hinten oder unten, je nach Modell), gedrückt halten und loslassen:
  - kürzer als 5 s: nichts;
  - **5–10 s** (orange USB-LED blinkt langsam): **Zugangs-Reset** – Netzwerk zurück auf DHCP (Ersatzadresse `192.168.0.32`), root-Passwort `shareos`, Weboberfläche wieder über http mit neuem selbstsigniertem Zertifikat; Benutzer, Freigaben, Apps und Daten bleiben; die Box startet neu;
  - 10–15 s (LED aus): abgebrochen;
  - **15 s oder länger** (LED blinkt schnell): **Werkseinstellungen** – alle Einstellungen und installierten Pakete werden entfernt, die Daten auf den Festplatten bleiben.
- **USB-Taste** (vorne): wirft alle USB-Laufwerke sicher aus.
- Was passiert ist, steht im Systemprotokoll (`shareos-buttons`).

## Zurück zu Alt-F

1. Die Alt-F-`.bin` für den DNS-320L bereitlegen (z. B. `Alt-F-1.0-DNS-320L-rev-A.bin`).
2. In ShareOS unter **System → Firmware → Firmware-Datei einspielen** die Datei
   hochladen. ShareOS prüft sie (D-Link-Format, Prüfsummen, Gerät, Größe) und
   zeigt an, was drin ist.
3. **Einspielen** – Kernel und Startsystem werden geschrieben und
   zurückgelesen. Danach **Neu starten**: Alt-F startet.
4. Alt-F läuft dann ohne seine Zusatzpakete. In Alt-F dieselbe `.bin` noch
   einmal über dessen Firmware-Seite flashen, dann sind sie wieder da.

Zurück zu ShareOS: die ShareOS-`.bin` in Alt-F flashen. Solange Alt-F die
Partition `image` nicht überschrieben hat (Schritt 4 ausgelassen), sind System
und Einstellungen von ShareOS noch da; sonst installiert ShareOS sich wie in
Weg A neu. Zur D-Link-Firmware geht es am besten über Alt-F.

## Wenn etwas schiefgeht

| Zeichen | Bedeutung / Abhilfe |
|---|---|
| Die orange USB-LED blinkt | Rettungsmodus: Grund und SSH-Adresse stehen auf der Konsole. `shareos-install-ubi` ist dort verfügbar. |
| U-Boot meldet einen defekten Image-Header | U-Boot startet automatisch das D-Link-Rettungssystem. Darüber lässt sich Alt-F per Weboberfläche flashen. |
| Der Kernel hängt | Wie in Schritt 2 per TFTP starten und die Sicherung zurückschreiben: `flash_erase /dev/mtd1 0 0; nandwrite -p /dev/mtd1 uImage.bin` (mtd2 mit `ramdisk.bin`) |
| Ganz zurück zu Alt-F | Am einfachsten über die Weboberfläche (siehe [Zurück zu Alt-F](#zurück-zu-alt-f)). Ohne Weboberfläche: Sicherung zurückschreiben (siehe Zeile davor), dann in Alt-F die Zusatzpakete neu flashen |

U-Boot, MAC-Adresse und das D-Link-Rettungssystem fasst ShareOS nie an.
