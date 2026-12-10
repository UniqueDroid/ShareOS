# Wie ShareOS entstanden ist – ein KI-Entwicklungsprotokoll

*English version: [DEVELOPMENT.md](DEVELOPMENT.md)*

ShareOS wurde fast vollständig von einer KI entwickelt: **Claude** (Anthropic).
Jan hat das Projekt angestoßen und als „Vibe Coder“ geführt: Er hat die Ziele
vorgegeben, die grundlegenden Entscheidungen getroffen und alles an der echten
Hardware ausprobiert. Analyse, Architektur, der gesamte Code, die Builds, die
Tests, die Fehlersuche und diese Dokumentation stammen von Claude.

Dieses Dokument hält mit Zeitstempeln fest, wie das abgelaufen ist. So sieht
man, wie weit eine KI im Oktober 2026 bei echter Embedded-Entwicklung kommt:
alte Hardware, ein Bootloader, der nicht verändert werden darf, und kein
Debugger außer einer seriellen Konsole.

![Zeitstrahl](images/zeitstrahl.png)

*Jeder Punkt ist ein Commit (Uhrzeiten MESZ). Erzeugt mit `scripts/zeitstrahl.py`
direkt aus der Git-Historie.*

## Wer hat was gemacht

| | Jan (Initiator) | Claude (KI) |
|---|---|---|
| Ziele & Richtung | Alt-F modernisieren, GUI im Stil seines Intranets, Updates über GitHub, Cloud, Paperless | Vorschläge mit Abwägungen (OpenWrt vs. Alt-F-Basis, CGI vs. rpcd/ucode, Partitionierung) |
| Entscheidungen | „Alte Oberfläche komplett ersetzen“, „erst das Fundament“, „kein OpenWrt“, so wenig löten wie möglich, Assistent *und* manueller Weg | – |
| Code | 1 Commit: Import von Alt-F | 26 Commits, rund 5 500 neue Zeilen (Build-System, Device Tree, Init, Updater, Backend, GUI, Tests, Doku) |
| Hardware | Seriellen Adapter angeschlossen, U-Boot bedient, Befehle ausgeführt, Logs zurückgeschickt, Platten eingebaut | Jeden Befehl vorgegeben, jedes Log ausgewertet, Ursachen gefunden |
| Tests | Echte Box (DNS-320L rev A3) | Emulator (qemu-user), Testsuiten mit simulierter Box und virtuellen Platten |

Einmal hat zusätzlich „Konrad“ geholfen, Jans lokale Claude-Instanz. Sie hat
direkt auf der Box nachgesehen, warum der Webserver nicht lief.

## Chronik

Die Chronik umfasst den ersten Monat, vom Start am Freitag, 16.10., bis zum 16.11.2026. Was danach kam, steht im [CHANGELOG](../CHANGELOG.md).

### Freitag, 16.10.2026 – vom Konzept zur neuen Basis

| Zeit | Ereignis |
|---|---|
| ~16:00 | Jan legt das Projekt an und importiert Alt-F (r3935) als ShareOS ins Repo. |
| ~16:20 | **GUI-Konzept**: Claude analysiert die 178 CGI-Skripte von Alt-F und ordnet sie in 8 Bereiche. Das Design übernimmt den Stil aus Jans Skynet-Intranet. |
| ~16:55 | **Modernisierungsplan**: Bestandsaufnahme (buildroot 2009, Kernel 4.14 EOL, uClibc). Entscheidung mit Jan: Alt-F-Basis modernisieren und das Bedienkonzept von OpenWrt übernehmen (UCI, ubus, rpcd, ucode), weil OpenWrt nur über die serielle Konsole installierbar wäre. |
| 17:10 | **Neue Build-Basis**: buildroot 2026.02 LTS als BR2_EXTERNAL, GCC 14, musl, Kernel 6.18 mit portiertem DNS-320L-Device-Tree. |
| 19:10 | Der Kernel ist zu groß (4,2 MB), das Original-U-Boot lädt nur 3 MB. Mit xz und schlankerer Konfiguration passt er (2,1 MB). |
| 19:54 | Test über Alt-Fs „TryIt“/kexec: Die Box hängt, auch mit Alt-Fs eigenem Kernel. Claude findet die Bestätigung des Alt-F-Autors, dass kexec auf dem DNS-320L nicht funktioniert. **Ohne serielle Konsole geht es nicht weiter.** |
| 21:25 | **Kern-Stack**: UCI, ubus, rpcd mit ucode-Plugin, uhttpd und ein Updater für GitHub Releases, komplett im Emulator getestet. |

### Samstag, 17.10.2026 – auf der echten Hardware

| Zeit | Ereignis |
|---|---|
| ~11:00 | Jan lötet drei Kabel eines USB-TTL-Adapters an die unbestückte Stiftleiste JP1 (in den Lötaugen steckt Lötzinn, eine Stiftleiste passt nicht durch). Claude führt durch: Pinbelegung, vertauschte RX/TX-Leitungen, eine wackelige Masse. |
| ~12:15 | Das Unterbrechen des Autoboots klappt nicht. Claude findet im U-Boot-Code die D-Link-Eigenheit: **Leertaste, dann 1**. |
| ~12:30 | TFTP-Timeouts: Ursache ist die Firewall (ufw) auf Jans PC. |
| 12:44 | **ShareOS startet zum ersten Mal auf der Box**, aus dem RAM, ohne etwas zu flashen. Gigabit, MAC-Adresse, Lüfter, Temperatur, Taster und Weboberfläche funktionieren. |
| 12:57 | **UBI-Layout**: System als squashfs, Einstellungen als UBIFS-Overlay, ein kleines Start-System mit Rettungsmodus. |
| 13:48 | System in den Flash geschrieben. Die Einstellungen überleben den Neustart. Der Fix fürs saubere Herunterfahren ist eingebaut. |
| 14:11 | Kernel und Start-System geflasht: **Die Box startet ShareOS allein**, ohne PC und ohne Konsole. Die Alt-F-Partitionen sind vorher gesichert. |
| 14:47 | **Updater für das neue Layout** und **neue Weboberfläche** im Skynet-Stil. |
| 15:00–15:44 | Die Weboberfläche ist nach jedem Start weg. Fehlersuche mit Jan und Konrad. Claude stellt den Absturz im Emulator nach: Jede Browser-Anfrage mit `If-Modified-Since` bringt `uhttpd` zum Absturz (musl-`strptime` mit `%Z`). Behoben mit einem Patch. |
| 15:51 | Die Festplatten werden erkannt. Die beim Portieren korrigierte SATA-Stromleitung (gpio0 24 statt Alt-Fs gpio1 24) ist damit bestätigt. |
| 16:00 | **Speicher**: Assistent und manuelle Verwaltung (ext4, RAID 1, SMART, Ruhezustand, Swap, Apps-Bereich). |
| 16:45 | Englische Oberfläche über Sprachdateien, HTTPS mit selbstsigniertem Zertifikat, Ersteinrichtungs-Assistent mit Alt-F-Übernahme, Lüfter- und LED-Einstellungen. |
| 17:20 | Die Speicher-Tests mit virtuellen Platten finden einen echten Fehler: Bei zwei einzelnen Platten landete die zweite unter dem Namen der ersten. Behoben, bevor er auf die Box kam. |
| 18:13 | Alles geht nach `main`; Jan legt das erste Release `v0.1.0-beta.1` an, GitHub baut das Update-Paket. |
| 18:26 | Die Box erreicht GitHub nicht: „certificate is not correctly signed“. Erster Verdacht von Claude (Netzwerk fängt HTTPS ab) ist falsch. Jans Ausgabe zeigt Googles echtes Zertifikat. Ursache: buildroot gibt curl mit mbedTLS keinen Pfad zu den CA-Zertifikaten. Workaround per `/root/.curlrc`, Fix im Build. |
| 20:15 | **Erstes Online-Update auf echter Hardware:** Die Box lädt `0.1.0-beta.1` von GitHub, prüft es, schreibt Kernel und Startsystem, installiert das System beim Neustart. Ersteinrichtung läuft ohne Probleme. |
| 20:18 | Jans Rückmeldung: Nach „Installieren“ sieht man nichts. Claude baut einen Fortschrittsbalken mit den einzelnen Schritten. |
| 20:31 | Neue Vorgaben von Jan: Menü nach „Haupt-Funktion“ (Dienste → Autostart, System → Netzwerk), Kachel-/Tabellenansicht je Bereich, Hell/Dunkel/System, Logo und Browser-Symbol in der Akzentfarbe. Netzwerk-Einstellungen mit automatischem Rückfall, damit man sich nicht aussperrt. |
| 22:50 | Jan testet `beta.2` komplett durch – alles läuft. Rückmeldungen: Logo auf der Anmeldeseite nicht mittig, Installieren-Knopf bleibt aktiv, Hinweise rechts unten gehen unter. |
| 23:00 | Konzept **Benutzer, Freigaben, Apps**: ein Konto für alles (Freigaben, Weboberfläche, Apps, Cloud). Jan entscheidet: eigener Bereich „Mein ShareOS“ für Benutzer, Speicherlimit je Benutzer, Cloud-Sync für Gerät und Benutzer, ksmbd als SMB-Server. |
| 23:05 | In Jans Protokoll fallen ECC-Fehler auf: `blkid`/`lsblk` lasen bei jeder Speicherabfrage auch die rohen Flash-Partitionen, darunter D-Links unlesbare „my-dlink“. Claude schaltet die Flash-Blockgeräte ab. |
| 23:30 | **Freigaben (SMB/NFS), Benutzer, Gruppen, Speicherlimits, „Mein ShareOS“, Sichern/Wiederherstellen** (JSON, optional AES-256). Alt-F-Benutzer werden mitsamt Passwörtern übernommen. 52 Prüfungen im ARM-Emulator. |

### Sonntag, 18.10.2026 – Paperless, Cloud und App

| Zeit | Was passiert ist |
|---|---|
| 00:37 | Jan veröffentlicht `v0.1.0-beta.3` und geht schlafen: „Du kannst weiter in der Roadmap machen, Cloud, Paperless. Ich teste dann morgen früh.“ |
| 01:00 | **Paperless-ngx**: Eingangsordner je Benutzer (im persönlichen Ordner) oder gemeinsam auf einer Freigabe, z. B. für einen Scanner. ShareOS lädt neue Dateien über die Paperless-API hoch, fragt das Ergebnis ab und zeigt es an. Benutzer tragen ihr Token selbst unter „Mein ShareOS“ ein. |
| 01:00 | **Cloud-Sync mit rclone**: rclone wird bei Bedarf von GitHub geladen (mit Prüfsumme) und liegt im Apps-Bereich. Konten (WebDAV/Nextcloud, S3, SFTP oder ein Abschnitt aus `rclone.conf`) und Aufträge (hochladen, herunterladen, spiegeln) mit Zeitplan und Bandbreitengrenze – für das Gerät und, wenn erlaubt, für jeden Benutzer mit eigenen Zugangsdaten. 29 Prüfungen mit einem nachgebauten Paperless und einem lokalen WebDAV-Server. |
| 01:20 | **Als App installierbar** (Symbol, Kurzbefehle) und eine **Status-Adresse für Widget-Apps** wie KWGT – Chrome bietet für Web-Apps keine Startbildschirm-Widgets. |
| 01:40 | Beim erneuten Durchlauf aller Tests fällt auf: Seit dem Cloud-Umbau scheiterte die Anmeldung normaler Benutzer an einer Funktion, die im Skript erst weiter unten stand (ucode kennt kein Hoisting). Behoben, bevor es eine Box erreicht hat; eine neue Prüfung im CI findet solche Fälle künftig automatisch. |
| 09:20 | Jan veröffentlicht `v0.1.0-beta.4`. Freigaben, Benutzer und Gruppen laufen auf der Box „sehr gut“. |
| 10:00 | Jans Rückmeldungen: ein zu langes Feld-Label verschiebt das Eingabefeld, Datei-Knöpfe sehen anders aus als die übrigen, Wunsch nach einem **Dateibrowser** (Admin: alles, Benutzer: eigener Ordner, je Benutzer freischaltbar) und **eigener Darstellung** für Benutzer. |
| 10:09 | Frage nach der Update-Anzeige: Bisher prüfte nur die geöffnete Oberfläche. Jetzt prüft die Box selbst alle 6 Stunden. |
| 10:30 | Login-Text `user@shareos`, Zertifikat folgt Name und IP. Empfehlung statt fester Werks-IP: DHCP, Name per mDNS (`shareos.local`) und eine Rückfall-Adresse `192.168.0.32` ohne DHCP. Jan: „Ja gerne.“ |
| 11:00 | Dateibrowser mit Hoch- und Herunterladen über einmalige Tickets; Dateien von Benutzern werden mit deren Rechten gelesen und geschrieben. Ein uhttpd-Patch verhindert, dass große Übertragungen nach 60 s abbrechen. Beim Testen in der Cloud-Umgebung hat ein Aufräumschritt versehentlich deren `/dev` geleert – die Testskripte löschen seitdem nur noch, wenn nichts mehr eingehängt ist. |
| 11:53 | Jan veröffentlicht `v0.1.0-beta.5` und bringt Ideen für die Roadmap: App-Store mit Docker/Compose und ein Benachrichtigungssystem. Claude schreibt eine Machbarkeitsstudie: Docker passt nicht auf den DNS-320L (ARMv5, 256 MB, keine Images); stattdessen „Apps light“ mit nativen Paketen, Benachrichtigungen über ubus. Jan: „Container sind raus.“ |
| 12:12 | Jan schickt sein Webpad: Es soll **ShareOS-WebApps** als nachinstallierbare Pakete mit App-JSON (Version, Herausgeber) geben, angeboten wie die Firmware-Versionen, aus einem eigenen Repo. Jan legt `ShareOS-Apps` an. |
| 12:45 | App-Repo mit Paketformat `.sapp`, Build, Releases je Version und Katalog `index.json` per GitHub Actions; Webpad 1.0.0 als erste App, mit eingepackten Bibliotheken (läuft offline). In der Firmware: APPS-Bereich mit Store, Installation mit SHA-256-Prüfung, eigener Web-Server-Port für Apps, Sichtbarkeit je Benutzer, eigene Pakete hochladen. |
| 13:15 | Jan schickt Fotos von Platine und serieller Konsole für die Doku (EXIF entfernt) und wünscht, dass README und Doku bei jedem Release mitgepflegt werden – dafür gibt es jetzt `docs/RELEASE.md`. Der „Jetzt neu starten“-Knopf erscheint erst, wenn der Fortschrittsbalken bei 100 % ist. |
| 13:34 | Frage: Lässt sich ShareOS über eine alte D-Link- oder Alt-F-Firmware flashen? Jan: „Ja gerne, kompatible bin über Oberfläche, Subsystem-Installation über USB-Stick.“ Die ShareOS-`.bin` installiert beim ersten Start das System selbst – vom USB-Stick oder von GitHub –, und unter System → Firmware lässt sich eine Alt-F-`.bin` einspielen, um zurückzuwechseln. Getestet im Emulator mit nachgebautem Flash, beschädigten und fremden Paketen. |
| 15:02 | Jan meldet: Meldungen wie „Letztes Update: erfolgreich installiert“ und „Einrichtung fehlgeschlagen: wipefs sdc failed“ lassen sich nicht schließen. Sie bekommen ein **x**, die Box vergisst sie danach; die Fehlermeldung beim Löschen einer Platte nennt jetzt den Grund. |
| 15:10 | Jan: USB-Sticks sicher entfernen, und beim Formatieren soll das **Dateisystem** wählbar sein – für Sticks und Platten. Für die Platten wählt er ext4, Btrfs, exFAT und NTFS, für USB exFAT, FAT32, NTFS und ext4. USB-Laufwerke werden beim Einstecken eingehängt und haben „Sicher entfernen“ und „Formatieren“. |
| 16:20 | Jan testet `beta.6`: Der APPS-Bereich wirft Admins raus – die Funktionen fehlten in den Zugriffsregeln; ein neuer CI-Check prüft jetzt, dass jede Funktion abgedeckt ist. Das Protokoll stand in UTC (musl schreibt UTC-Zeitstempel), jetzt in Ortszeit. |
| 16:30 | Jan wünscht **Zeiteinstellungen unter System** und die **10 häufigsten Sprachen**. Neue Seite System → Zeit (Zeitzone, NTP mit eigenen Servern, Uhr von Hand) und acht neue Sprachen von Claude übersetzt, Arabisch mit Rechts-nach-links-Layout. |
| 17:10 | Paperless komplett auf der Box? Claudes Einschätzung: mit 256 MB RAM und ARMv5 nicht machbar – Jan streicht die Idee. |
| 18:38 | Jan: Web-Apps brauchen **Berechtigungen**, als erste zeitgesteuerte Aufgaben. Jan wählt Skripte aus dem App-Paket, festgelegt im `app.json` und in der Oberfläche änderbar. Berechtigung `cron`: Aufgaben laufen als eigener eingeschränkter Benutzer der App mit Zeitlimit. |
| 18:55 | Jans Idee einer **gemeinsamen App-Architektur**: ein Manifest (Fenstergröße, Dateitypen), gemeinsame Design-Tokens mit klassischer Menüleiste wie Notepad++ und Apps, die miteinander reden. Claude schreibt ein Konzept; Jan entscheidet: Apps öffnen in eigenen Fenstern, nur Einstellungs-Apps werden in ShareOS angezeigt – als Berechtigung (`embed`). |
| 19:57 | Der Tag `v0.1.0-beta.7` stand auf `main`, bevor die beta.7-Änderungen gemergt waren; Claude bemerkt es, bevor den Boxen die falsche Version angeboten wird. Jan stoppt den Build und löscht Release und Tag; beta.7 kommt dann von `main` – samt den beta.8-Funktionen, das Changelog verschiebt sie. |
| 20:46 | Jans Wildcard-Zertifikat für `*.skynet.lan` wird abgelehnt. Über den echten Weg der Weboberfläche nachgestellt: Jedes eigene Zertifikat wurde abgelehnt, weil die Testseite der Zertifikatsprüfung unter der strengen umask von rpcd nicht lesbar war (uhttpd antwortete 403). Behoben und mit einem Test abgesichert. |
| 21:36 | Jan: Die Schrift der Menü-Knöpfe sitzt nicht ganz mittig. Großbuchstaben lassen Platz für Unterlängen frei; jetzt auf die Höhe der Großbuchstaben zugeschnitten. |
| 22:47 | Jan aktualisiert auf beta.7: Webpad meldet „needs a newer ShareOS“ – `0.1.0-beta.7` zählt als älter als `0.1.0`. Beim Beheben zeigt sich ein zweiter, noch nicht aufgetretener Fehler: `beta.10` wäre älter als `beta.9` gewesen, eine Box mit beta.9 hätte beta.10 nie angeboten bekommen. |
| 23:12 | Jan: Firmware-Updates auch **ohne Internet** – die `.sysupgrade.tar` lässt sich jetzt in der Oberfläche hochladen, mit denselben Prüfungen wie von GitHub. |
| 23:26 | Jan fragt, was die **Reset-Taste** macht: bisher nichts. Claude schlägt vor: 5–10 s = Zugangs-Reset (Netzwerk, root-Passwort, Zertifikat), 15 s = Werkseinstellungen, Rückmeldung per LED; Jan: „Super Vorschlag. Übernehmen. Bitte weiter an der Roadmap arbeiten. Bis morgen.“ |

### Nacht auf Montag, 19.10.2026 – Claude allein an der Roadmap

| Zeit | Was passiert ist |
|---|---|
| 23:45 | Reset- und USB-Taste gebaut, getestet mit aufgezeichneten Tastenereignissen und auf dem ARM-System. |
| 00:10 | **App-Plattform**: `window`/`opens` im Manifest, `/_shareos/theme.css` und das App-SDK, Datei-Tickets – Webpad 1.1 öffnet eine Textdatei aus dem Dateibrowser und speichert sie zurück, Ende zu Ende in Chromium getestet. |
| 00:50 | **Speicher**: RAID 0 und JBOD neben dem Spiegel, ext3/ext2/FAT32, Spiegel mit neuer Platte reparieren. |
| 01:20 | **Meldungen**: Prüfung alle 10 Minuten (RAID, Laufwerke, Temperatur, SMART, Updates), fehlgeschlagene Aufträge melden sich sofort; E-Mail und Push (ntfy, Gotify, Webhook). |
| 07:08 | Jan merged WebTerm 1.0.0 und Webpad 1.2.0; der App-Store veröffentlicht beide selbst. |
| 09:10 | Jans Test von beta.9: installierte Apps ohne Symbol, Links mit der IP statt `shareos.skynet.lan`. Ursache: Die Oberfläche war über die IP geöffnet, Apps und Symbole kamen von `https://<IP>:8444` – dafür gilt das Wildcard-Zertifikat nicht, und für Bilder fragt kein Browser nach. Lösung: Symbole kommen mit der App-Liste, Links nehmen den Namen aus dem Zertifikat (oder einen eingestellten), der App-Webserver bekommt denselben Wächter wie die Oberfläche. |

### Dienstag, 20.10.2026 – Apps mit Zugriff auf die Box

| Zeit | Was passiert ist |
|---|---|
| 08:20 | Jan schickt vier Apps (ShareCommander, WinWeb Player, SheetOS, DevBox). Claude passt sie an die App-Plattform an, korrigiert Fehler (SheetOS rechnete keine Formeln, ZIPs waren JSON) und testet alle im Emulator mit Chromium. |
| 08:30 | Damit der Player in großen Dateien spulen kann: ein kleiner Patch für uhttpd (Range-Header an CGI-Skripte) und Byte-Bereiche im Datei-CGI. |
| 08:34 | Jan: ShareCommander und Webpad sollen auf die Box zugreifen. Claude baut die App-Berechtigung `files` (`ShareOS.fs`): ein Schlüssel je App und Konto, alle Prüfungen in rpcd mit den Rechten des Benutzers. ShareCommander zeigt jetzt Ordner der Box, Webpad speichert dort. |
| 08:52 | Jans nächste Liste: Internet für Apps, Webpad-Absturz beim Schließen, Umstiegsanleitung, Löt-Korrektur, Übersetzungen, Web-Terminal, Bereiche abschaltbar, Jahreszahl, Cloud-Anbieter, Telegram. Claude arbeitet sie der Reihe nach ab: Telegram-Bot, Google-Anmeldung über die Box (rclone authorize, die Adresse aus der Browserzeile wird zurückgegeben), Bereiche, ttyd als Terminal, rund 90 Übersetzungen mit einem neuen Prüfskript. Nebenbei gefunden: In ucode-Regex-Klassen ist `\s` kein Leerraum, sondern ein „s“ – ntfy-Adressen wurden abgelehnt. |
| 10:00 | Jan: „nano, htop – ich will erstmal die Umsetzung sehen. Ist ja eine eigene App-Art.“ Claude baut den App-Typ `system`: native Programme, gebaut mit der Toolchain der Firmware in einem zweiten buildroot (externe Toolchain = die der Firmware), gepackt mit eigenen Bibliotheken (ncurses) und Terminal-Beschreibungen; auf der Box unter `/opt/shareos/sysapps`, ein Starter je Befehl im `PATH`. nano und htop laufen im Emulator; ein Test bedient htop in einem Pseudo-Terminal. |
| 13:13 | Jan hat beta.12 getestet: Das Terminal zeigt sofort „Press ↵ to Reconnect“; App-Daten des Admins (Webpad) sieht jeder Benutzer; Apps sollen Dateien der Box öffnen. Claude findet die Terminal-Ursache über HTTPS (HTTP/2 ohne Host-Header gegen ttyds Herkunftsprüfung; über HTTP lief es im Emulator), baut Browser-Speicher je Konto ins App-SDK und einen Dateidialog der Box; WinWeb Player spielt Musik von der Box. Nebenbei: PR #4 von ShareOS-Apps war in einem Nebenzweig statt in `main` gelandet. |
| 15:08 | Jan hat die neue Firmware und die Apps getestet: Terminal, nano, htop, Webpad und WebTerm laufen. Nur: WebTerm öffnet ein geschlossenes Webpad in einem Tab statt in einem Fenster. Claude ergänzt `ShareOS.openApp` im SDK. Jan wählt die nächste Version: **0.2.0-beta.1**. |
| 16:06 | Jan: Telegram funktioniert auf der Box. |
| 16:12 | Jan: „Feature Lock – aufräumen, optimieren.“ Claude misst zuerst: Im Emulator wartete jeder Seitenaufruf 1,1 s auf Anfragen, ein Store-Aktualisieren blockierte die Oberfläche 8 s (rpcd beantwortet eine Anfrage nach der anderen), der 5-Sekunden-Status startete jedes Mal drei Programme. Ergebnisse teurer Schritte werden jetzt zwischen den Aufrufen behalten, der Store aktualisiert im Hintergrund. Das System verliert OpenSSL (ttyd auf mbedtls), ungenutzte Teile von GLib/libevent/libnl und Werkzeuge – 16,2 → 11,6 MB; strace und iperf3 werden System-Apps. |
| 18:48 | Jan: „Erst die Gerätesteuerung pro Modell, dann der gemeinsame Kirkwood-Build“ – und er sucht Tester. Claude ersetzt die feste DNS-320L-Verdrahtung durch Modellbeschreibungen (`board.sh`: MCU oder Kernel-Sensoren, abgefragte oder Interrupt-Taster, LED-Namen, Ausschalten, Uhr, Firmware-Name/Signatur) und baut einen Kernel mit vier Device-Trees: je eine `.bin` und ein Bundle für DNS-320L, DNS-320 rev B, DNS-320 rev A und DNS-325. Anleitung für Tester: GERAETE.md. |
| 22:47 | `v0.2.0-beta.3` mit dem gemeinsamen Kirkwood-Build: dieselbe Firmware für DNS-320L, DNS-320 rev A/B und DNS-325. |

### Mittwoch, 21.10.2026 – Dienste der Box

| Zeit | Was passiert ist |
|---|---|
| 10:13 | **Transmission** als System-App mit eigenem Dienst je Benutzer; die App steuert ihn über die Berechtigung `torrent` (`v0.2.0-beta.4`). |
| 12:38 | **FFmpeg** als System-App und die Berechtigung `media`: Aufträge zum Umwandeln laufen im Hintergrund auf der Box; dazu die App MediaTranscoder. |
| 14:48 | Jan wünscht sich Rubriken im App-Store sowie bash, rsnapshot und einen DLNA-Server. Store mit Rubriken und Suche, Bash als System-App; um 14:56 veröffentlicht Jan `v0.2.0-beta.5`. |
| 15:24 | Jan schickt einen Entwurf von NetTunnel und wünscht sich das neue **Systemmenü** sowie Anzeigen von Diensten und Apps im Kopf. Claude macht die Box zum OpenVPN-Client (Profile werden beim Einspielen bereinigt, nur für Admins) und baut die Berechtigung `status` für Chips neben *Online*. |
| 15:59 | Jan: NetTunnel soll auch **Server** sein. Die Box erstellt ihre eigene kleine Zertifizierungsstelle und ein fertiges `.ovpn` je Gerät; ein entferntes Gerät ist sofort ausgesperrt. Getestet im Emulator mit echtem OpenVPN-Server und -Client. |
| 16:30 | Statt rsnapshot baut Claude **Snapshots** direkt in ShareOS (rsync mit Hardlinks wie rsnapshot, ohne OpenSSL) und den **Medienserver** (MiniDLNA als System-App, Einstellungen unter Dienste). |
| 18:26 | Ein Tailscale-PR von außen (ShareOS-Apps #16) zeigt nur Demo-Daten, weil es auf der Box kein Tailscale gibt. Jan und Claude antworten: Die System-App und eine Schnittstelle in der Firmware kommen von ShareOS. |
| 19:37 | #37–#40 sind gemergt, alles für `v0.2.0-beta.6` steht auf `main`. |
| 20:01 | Jan: ShareCommander zeigt einem Benutzer nur Beispieldateien wie `/etc/hosts`. Ursache: Benutzer bekamen nur ihren persönlichen Ordner, und auch das nur mit dem Haken „Dateien“. Jetzt sehen sie ihre Freigaben nach Rechten; Jans Frage „Ist das mit dem User-Konzept sicher?“ führt zu ACLs: Linux selbst setzt die Freigabe-Rechte für jedes Programm durch. ShareCommander 1.3 startet auf der Box. |
| 20:44 | Jan: Transmission läuft nur für Admins. Ursache: System-Apps aus der Weboberfläche landeten in einem Ordner, den nur root lesen kann (rpcd arbeitet mit umask 077); im Test nachgestellt und behoben. WinWeb Player 1.2 merkt sich Einstellungen und Playlist und spielt ganze Ordner der Box. |
| 21:12 | Jan: „Was ist mit Tailscale?“ (ein PR von außen zeigte nur Demo-Daten). Claude baut Tailscale für ARMv5: 1.98.8 (die neueste Version, die mit dem Go von buildroot geht), ohne alles, was ein NAS nicht braucht – 17 statt 33 MB; im Emulator läuft der Dienst mit etwa 50 MB RAM. |
| 21:52 | Jans Box hat noch 27,9 MB im Flash frei. Jan: „Auslagern, symbolische Links anlegen – bei großen Apps.“ System-Apps über 2 MB kommen aufs Laufwerk, `/opt/shareos/sysapps/<id>` ist ein Link dorthin. Dazu Berechtigung `tailscale`, `ShareOS.tailscale` und die Anzeige im Kopf. |
| 22:59 | Jan veröffentlicht `v0.2.0-beta.6`. |

### Donnerstag, 22.10.2026

| Zeit | Was passiert ist |
|---|---|
| 08:27 | Jan merged NetTunnel, ShareCommander 1.3, WinWeb Player 1.2 und Tailscale; der Store zeigt die neuen Apps. Alles für `v0.2.0-beta.7` steht auf `main`. |

### Freitag, 23.10.2026

| Zeit | Was passiert ist |
|---|---|
| 08:30 | Jan: „Der startet nicht von alleine“ – `tailscaled` lief erst, wenn eine App *Verbinden* drückte, und die eingereichte Tailscale-App sprach eine Schnittstelle an, die es auf der Box nicht gibt. Claude startet den Dienst bei Installation und Boot (ShareOS #48) und portiert die App auf `ShareOS.tailscale` mit echtem QR-Code (ShareOS-Apps #22). |
| 09:22 | Jan: „Kann man das mit SysApps vereinfachen?“ Jeder Dienst hatte ein eigenes Startskript und einen eigenen Hook – Jans Umbenennung in `tailscaled` hatte genau den Hook verwaist. Seitdem steht der Dienst in der `app.json` der System-App (`"service"`), ein Startskript startet alle, die Steuerung bleibt in der Firmware. Jan legt fest: System-Apps werden im ShareOS-Repo eingereicht, ShareOS-Apps nimmt nur Web-Apps – mit je einem Beispiel für ein Programm und einen Dienst. |
| 11:28 | Jans App ShareNotes kommt in den Store. Seine Vorgabe: auch Konten ohne „Dateien“ sollen ihre Notizen auf der Box haben. Jan wählt einen privaten Ordner je App und Konto auf dem Apps-Laufwerk; Ordner, Freigaben und Dateibrowser des Kontos bleiben zu. |
| 15:03 | autobrr für die Box (PR #20 von außen hatte nur die Oberfläche): Claude baut autobrr 1.84 für ARMv5 (32 MB samt Weboberfläche, im Emulator etwa 45 MB RAM). Jan entscheidet: ein autobrr für die ganze Box, eingerichtet von Administratoren; Treffer landen über einen Übergabe-Ordner im Transmission eines gewählten Kontos; dazu die eigene Weboberfläche von autobrr. |

### Samstag, 24.10.2026

| Zeit | Was passiert ist |
|---|---|
| 14:17 | Jan veröffentlicht `v0.2.0-beta.10`. |
| 17:30 | Jan: „Kannst du aus den Apps, die nichts Vernünftiges machen, etwas machen?“ SysMon, HomePing, DockerDeck und TuyaPulse zeigten Beispieldaten. Vier neue Berechtigungen nur für Admins: `sysinfo` (Werte der Box), `netcheck` (Prüfungen von der Box aus), `docker` (Docker-Hosts im Heimnetz) und `tuya` – dafür ein eigenes kleines Programm `shareos-tuya` (C, 13 KB), das Tuya-Geräte lokal ohne Cloud schaltet, geprüft gegen ein nachgebautes Gerät aus dem Code von tinytuya. Dazu ShareVault mit Rubriken, TinyPDF mit echtem PDF-Betrachter, KeyKeeper verschlüsselt, alle UniqueDroid-Apps unter GPL-2.0-only. |
| 19:20 | Jans Redesign von *Mein ShareOS*: *Darstellung* wird *Einstellungen* mit Passwort, *Speicher* als Tabelle über die ganze Breite, „Teilen mit“ auf dem Handy in den Ordner `Geteilt` und Freigaben im Dateidialog der Apps auch ohne „Dateien“. Jan: „Wir können auch alles zusammen in einem Release machen“ – alles kommt in `v0.2.0-beta.11`. |
| 22:40 | Jan veröffentlicht `v0.2.0-beta.11`. |

### Sonntag, 25.10.2026

| Zeit | Was passiert ist |
|---|---|
| 00:44 | SMB-Zugriff über eine Gruppe funktioniert: ksmbd-tools 3.5.2 gab die Zusatzgruppen eines Benutzers nicht an den Kernel weiter, eine nur für `@family` freigegebene Freigabe wurde abgelehnt (#57). Die Firmware bringt jetzt ein eigenes Paket ksmbd-tools 3.5.3 mit (#66). |
| 08:36 | Jans DNS-325 startete den Spiegel nach jedem Neustart mit nur einer Platte – der zweite Schacht kommt etwa 10 s später. `shareos-storage boot` wartet jetzt bis zu 40 s auf die Mitglieder der bekannten Verbünde (#65, #67). |
| 13:02 | Jan: „Kannst du dir die gesamte Firmware nochmal ansehen – Optimierungen, ein Tool zum Prüfen von Festplatten und SSDs und was in Buildroot aktualisiert werden kann.“ Buildroot 2026.08.1, Kernel 6.18.58, GCC 15.3, Tailscale 1.104.1, autobrr 1.89 (#69, auf Jans Box geprüft: 216 MB von 247 MB RAM frei); die Seite Gesundheit mit SMART-Bewertung und Selbsttests (#68). Von Jans Ideenliste waren Protokolle im RAM und `noatime` schon da; zwei echte Probleme wurden behoben: eine bleibende Meldung schrieb alle 10 Minuten den Flash neu, und die Paperless-Eingänge weckten schlafende Platten alle 2 Minuten. |
| 15:17 | Jan wählt den Rest seiner Liste: Papierkorb im Dateibrowser (#70 – Sambas Papierkorb gibt es für ksmbd nicht), die USB-Taste kopiert USB-Laufwerke in einen Ordner mit Datum (#71), und Apps dürfen über die Benachrichtigungen der Box melden (#72). Alles kommt in `v0.2.0-beta.12`. |
| 17:54 | Jan veröffentlicht `v0.2.0-beta.12`. |

### Montag, 26.10.2026

| Zeit | Was passiert ist |
|---|---|
| 07:43 | Issue #74: Apps folgen nicht der Sprache. Jan: die Demo-Apps sollen Farben und Sprachen von ShareOS übernehmen, ohne die Layouts umzubauen. Alle 35 eigenen Apps folgen jetzt hell/dunkel und der Akzentfarbe (sie hatten das Theme in ihrem eigenen CSS überschrieben) und zeigen in jeder Sprache außer Deutsch Englisch – ein kleiner Übersetzer in jeder App nach dem Schema der Oberfläche (ShareOS-Apps #33). SmartBudget war gar nicht gestartet. |
| 09:21 | Jan: *Freigaben* öffnet oft nicht. Seine Browser-Konsole zeigte die Ursache: nach *Paperless* fand die Freigaben-Seite Freigaben und Konten, aber keine Laufwerke (#76). |
| 10:34 | Das Terminal im eigenen Fenster blieb schwarz: das Terminal nimmt nur einen Browser an, und das Fenster nutzte die Sitzung der Seite (#77). |
| 10:40 | BeatBox schickte seinen Loop an WinWeb Player, aber der Player hatte keinen Zugriff auf die Box: Freigaben verteilte nur die Oberfläche. Jetzt reicht eine App die Ordner des Benutzers weiter – wenn die andere App nicht mehr Rechte verlangt (#78). Alles kommt in `v0.2.0-beta.13`. |
| 15:26 | Jan veröffentlicht `v0.2.0-beta.13`. |
| 15:38 | autobrr startete nicht mehr: „Permission denied“ auf sein eigenes Programm. Jans Box zeigte den Grund: `/mnt/daten/.shareos` war nur für root zugänglich (angelegt über die Weboberfläche, rpcd läuft mit umask 077), der Benutzer `autobrr` kam nicht an das Programm auf dem App-Laufwerk. `.shareos` ist jetzt 711 und wird auch beim Start repariert (#80) – `v0.2.0-beta.14`. |

### Dienstag, 27.10.2026

| Zeit | Was passiert ist |
|---|---|
| 07:03 | Jan veröffentlicht `v0.2.0-beta.14`. |
| 09:23 | Nach einem Stromausfall war eine Box nicht erreichbar, und nach dem Neustart waren die Protokolle weg – sie liegen im RAM (#83). Jetzt sichert ShareOS 5 Minuten nach jedem Start einen Schnappschuss der Protokolle im Flash, die letzten 3 bleiben (#85). |
| 10:53 | Aus- und Einschalten nach Zeitplan wie in der D-Link-Firmware (#82): Einschalten über den Weckalarm des Weltrend-MCU. Jan hat es auf seiner DNS-320L geprüft – ausgeschaltet, etwa 3 Minuten später ging sie von selbst wieder an (#86). |
| 12:05 | Zabbix-Agent als System-App (#84): der klassische C-Agent im aktiven Modus, nur bei Bedarf installiert, mit Vorlage für SMART, RAID, Temperatur und Lüfter (#89). Alles kommt in `v0.2.0-beta.15`. |
| 18:23 | Jan veröffentlicht `v0.2.0-beta.15`. |
| 18:25 | Zwei Meldungen zu OneDrive (#91, #92): Nach der Anmeldung fehlten in der `rclone.conf` `drive_id` und `drive_type` – rclone fragt das Laufwerk nur bei der interaktiven Einrichtung ab. Jetzt liest ShareOS es bei Microsoft Graph nach. Ein fehlgeschlagenes „Hinzufügen“ verbrauchte außerdem die Anmeldung. |
| 20:38 | Die Ausgaben des Melders zeigten, warum Benutzer die Downloads nicht öffnen konnten: Seine Freigaben zeigen in die persönlichen Ordner, und die bekommen keine Freigabe-Rechte – die Dateien des Admin-Auftrags gehörten root. Sie gehören jetzt dem Benutzer des Ordners (#93) – `v0.2.0-beta.16`. |

### Mittwoch, 28.10.2026

| Zeit | Was passiert ist |
|---|---|
| 09:10 | Jan veröffentlicht `v0.2.0-beta.16`. |

### Freitag, 30.10.2026

| Zeit | Was passiert ist |
|---|---|
| 20:53 | Eine DNS-320 rev A startete nach dem Flashen immer wieder neu (#96): Ihr U-Boot kopiert das Initramfs an eine Adresse, die der Kernel danach überschrieb. Das Image lädt es jetzt nach 0x01000000 (#98). |
| 22:02 | SMB war langsam (#94): signiertes SMB 3 mit 4–10 MB/s, die CPU mit AES-CMAC beschäftigt. Jans Messungen auf der Box: ohne Signatur 32–40 MB/s. Erster Schritt: ein Kompatibilitätsmodus bis SMB 2.1 (#99). |

### Samstag, 31.10.2026

| Zeit | Was passiert ist |
|---|---|
| 00:08 | Ein Tester beim Umstieg von Alt-F fragte, wie die Daten auf seinen Platten bleiben – der Einrichtungsassistent löscht sie. Jetzt übernimmt *übernehmen* eine Platte mit Daten, wie sie ist (#100). Er hat die SSH-Schritte befolgt, beide Platten laufen unter ShareOS. |
| 08:39 | ksmbd berechnet die SMB-3-Signaturen (AES-CMAC) über `cbc(aes)` der Marvell-Krypto-Einheit: Jan hat 18–22 MB/s statt 6–11 gemessen (#101). Am selben Morgen: Härtung nach einer externen Code-Prüfung (#102). |
| 12:34 | Das Ausschalten nach Zeitplan passierte nie (#82): BusyBox-`crond` las das leere `/etc/cron/crontabs`, kein Cron-Auftrag von ShareOS war je gelaufen (#104). |
| 15:14 | Der Zeitplan ist eine kurze Übersicht mit dem Datum des nächsten Einschaltens (#105); *Mein ShareOS* bekommt einen eigenen Reiter APPS, und der Kopf bleibt einzeilig, der Rest hinter **+N** (#106). Alles kommt in `v0.2.0-beta.17`. |
| 19:27 | Jan veröffentlicht `v0.2.0-beta.17`. |

### Sonntag, 01.11.2026

| Zeit | Was passiert ist |
|---|---|
| 15:22 | System → Netzwerk bekommt DynDNS (DuckDNS, dynv6, Cloudflare, No-IP, jede dyndns2-Adresse; IPv4 und IPv6), eine eigene Zertifizierungsstelle für die Box und andere Geräte im Heimnetz und Let's Encrypt über DNS – kein Port muss offen sein (#108). |
| 16:17 | USB-Drucker im Netzwerk (#109): ipp-usb für aktuelle Drucker – Drucken und Scannen ohne Treiber; das avahi der Firmware hat kein D-Bus, deshalb kündigt ipp-usb die Geräte per Patch über statische Service-Dateien an. Ältere Drucker über Port 9100 mit p910nd. |
| 17:23 | USV über USB mit Network UPS Tools (#110): Akkustand und Restlaufzeit, Meldungen bei Stromausfall, sauberes Herunterfahren auf Akku, und die USV schaltet die Box mit dem Strom wieder ein. Alles kommt in `v0.2.0-beta.18`. |
| 22:48 | Jan veröffentlicht `v0.2.0-beta.18`. |

### Mittwoch, 04.11.2026

| Zeit | Was passiert ist |
|---|---|
| 10:47 | Die Dateien-App von iOS zeigte SMB-Freigaben nur lesend, Windows konnte schreiben (#112). Nicht `read only` + `write list` der Freigabe war schuld – seit iOS 18 will Apples Client Named Streams, und die meldet ksmbd nur mit `vfs objects = streams_xattr`. Der Melder hat es von Hand bestätigt, jetzt bekommt es jede Freigabe (#113). Kommt in `v0.2.0-beta.19`. |

### Donnerstag, 05.11.2026

| Zeit | Was passiert ist |
|---|---|
| 14:20 | Jan veröffentlicht `v0.2.0-beta.19`. |
| 16:47 | Transmission belegte den größten Teil der 800-MHz-CPU (#115). Der Dienst jedes Kontos bekommt einmalig sparsamere Voreinstellungen: 60 Peers insgesamt, 30 pro Torrent, eine Download-Warteschlange mit 3, µTP aus – seine Staukontrolle im Userspace kostet mehr CPU als alle TCP-Peers zusammen – und nice 10, damit die Freigaben flott bleiben. Was der Benutzer danach einstellt, bleibt. |
| 18:40 | Syncthing pro Konto (#88, #117): eine System-App ohne eigene Weboberfläche; die App *Syncthing* spricht über die Box mit seiner REST-API auf einem Unix-Socket, und die Box lässt nur durch, was eine Fernsteuerung braucht, und nur Ordner des Kontos. Zuerst sollte die Original-Oberfläche durch den Apps-Webserver gereicht werden – ihre zwei langen Abfragen hätten zwei der drei CGI-Plätze belegt. |
| 20:20 | Die Firmware-Seite zeigt die neuesten 3 Versionen von GitHub, *Alle anzeigen* öffnet den Rest (#118). |
| 21:51 | App-Berechtigung `zabbix` für die App Zabbix Agent Config (#119). Ihre Tests fanden zwei alte Fehler in `shareos-zabbix`: von rpcd aufgerufen fragte es rpcd nach den SMART-Werten und wartete auf sich selbst, und ein gestoppter Agent ließ Arbeitsprozesse zurück, die seine PID-Datei gesperrt hielten. |

### Freitag, 06.11.2026

| Zeit | Was passiert ist |
|---|---|
| 09:35 | Ein Überwachungsordner für die Transmission-App (#121). Der erste Versuch der App fragte den Ordner aus dem Browser ab, weil die Box `watch-dir` verwarf – und Transmission liest ihn ohnehin nur beim Start aus `settings.json`. Jetzt speichert die Box den Ordner und startet den Dienst des Kontos neu, der neue `.torrent`-Dateien dann selbst übernimmt, auch bei geschlossener App. Alles kommt in `v0.2.0-beta.20`. |
| abends | Einstellungs-Sicherungen mit **Recovery-Modus** (#123): Was die Box zum Laufen braucht, kommt sofort zurück, den Rest – Benutzer, Freigaben, Dienste, Apps, Zertifikat, eigene CA – wählt man nach dem Neustart. ShareOS Desktop bekommt die passende Übersicht der Sicherungen auf dem Rechner. |

### Samstag, 07.11.2026

| Zeit | Was passiert ist |
|---|---|
| 09:00 | Transmission bekommt je Konto einen eigenen Peer-Port (#124, Issue #122), geprüft gegen die Ports der anderen Dienste und Konten. Desktop 0.2.0 erscheint. |
| 10:20 | Jan fällt auf, dass normale Benutzer bei jedem Neuladen abgemeldet werden: ihrer ACL fehlte rpcds `session access` (#125). |
| 11:30 | Desktop 0.2.1: Sicherungen scheiterten mit beta.20 – rpcd lehnt Argumente ab, die eine Methode nicht deklariert. |
| 14:20 | Desktop 0.2.2: Der Alt-F-Wechsel hielt jede Alt-F-Box für „nicht eingerichtet“ (das Login-Skript nennt `passwd_again` auf jeder Seite). Danach geht die erste **DNS-320LW** (rev A2, die weiße DNS-320L) mit der Desktop-App von der D-Link-Firmware über Alt-F zu ShareOS – auf Anhieb (#126). |
| abends | Aus Diskussion #88 (lgustavod) wird ein **Ordner-Browser** für Freigaben, Medienserver und Cloud-Aufträge; dazu Kopieren/Einfügen im Dateibrowser (#127). |
| nachts | Ein technisches Audit bringt Kernel-Härtung (#128; `FORTIFY_SOURCE` scheitert am ARM-Entpacker) und den **Claim-Modus** (#129): Eine neue Box hat kein bekanntes Passwort mehr, man übernimmt sie mit der USB-Taste – Updates sperren nie. Desktop 0.2.3 kann das auch. |

### Montag, 09.11.2026

| Zeit | Was passiert ist |
|---|---|
| 17:00 | Machbarkeitsstudie DNS-Filter: Pi-hole läuft auf ARMv5 (3eca/pihole-armv5), Jan entscheidet sich für **AdGuard Home** (offizielles ARMv5-Programm, kein eigener Build) – nur zum Nachinstallieren. Dazu der Wunsch: alles modular, je nach Ausrichtung der NAS. |
| 17:30 | **Module:** Eine System-App kann einen Bereich der Firmware einschalten; Reiter, „Mein ShareOS“-Teil und Hintergrundarbeit gibt es nur, solange sie installiert ist. Der Code bleibt in der geprüften Firmware – ein hochgeladenes Paket bringt keinen Code, der als root läuft. **Paperless** wird das erste Modul, eingerichtete Boxen bekommen es beim Update von selbst. Danach folgen DNS-Filter und Cloud. |

### Dienstag, 10.11.2026

| Zeit | Was passiert ist |
|---|---|
| 06:50 | **0.3.0-beta.3** erscheint (Paperless als Modul). Messung AdGuard Home v0.107.80 (offizielles ARMv5-Programm) im ShareOS-Userland: Standardliste (188 000 Regeln) 45 MB Go-Speicher, mit `GOMEMLIMIT=32MiB` 30 MB; 696 000 Regeln 107 bzw. 77 MB – plus Programmcode. Deutlich mehr als Pi-hole (Listen in SQLite). Jan entscheidet: AdGuard Home mit Leitplanken. |
| 07:30 | **DNS-Filter als zweites Modul:** System-App „DNS-Filter“, Steuerung `shareos-dnsfilter`, Reiter DNS-FILTER. Einrichtung über AdGuards eigene Setup-API, Bremse, Protokoll und Statistik nur im RAM, Warnung ab 300 000 Regeln. AdGuards Benutzerwechsel gibt root zu früh ab (Port 53 scheitert) – es läuft als root. `test-dnsfilter` mit 34 Prüfungen, Blockieren über Port 53 eingeschlossen. |
| 10:17 | **Projekt-Webseite** auf GitHub Pages: [uniquedroid.github.io/ShareOS](https://uniquedroid.github.io/ShareOS/) – Funktionen, Downloads je Modell, App-Katalog, Diskussionen und diese Doku als Wiki. Sie baut sich bei jedem Push, Release und einmal täglich selbst aus dem Repository. |
| 11:30 | Doku für **0.3.0-beta.4** (DNS-Filter, Webseite). |
| 13:00 | **Cloud als drittes Modul:** System-App „Cloud“, Reiter CLOUD und „Mein ShareOS“-Teil nur, solange sie installiert ist. Boxen mit Aufträgen, Konten oder rclone bekommen sie beim Update von selbst. Damit sind alle drei geplanten Module fertig; *Bereiche* schaltet nur noch Apps. |
| 14:30 | **Tresor-Freigaben** (Diskussion #88, Idee von SamuelSilvaG): Eine Freigabe bleibt gesperrt und unsichtbar, bis ein Benutzer sie mit seinem Passwort für einige Minuten entsperrt – dann nur für ihn, danach sperrt sie sich selbst wieder (cron). Gesperrt hält die ACL des obersten Ordners auch offene Verbindungen und Apps draußen. App-Recht `vault` mit `ShareOS.vault`, damit Samuel die Begleit-App bauen kann. Für 0.3.0-beta.5. |
| 15:30 | **DNS-Filter:** AdGuard-Oberfläche per HTTPS mit dem Zertifikat der Box (Umleitung nur mit vertrauenswürdigem Zertifikat – HSTS), und die Box behält ihren lokalen Namen, wenn der Filter DNS-Server des Netzwerks ist (Einträge für ihre Namen, lokale Domäne an den Router). Gemeldet von Jan: Das Chromebook kam nicht mehr auf die Box. Dazu eigene lokale Einträge (Name → IP) im Reiter, damit AdGuards Oberfläche nur noch fürs Feintuning nötig ist. |
| 16:00 | **Desktop-Ansicht als viertes Modul:** Jan wünscht sich die Oberfläche als Desktop wie bei anderen NAS (Symbole, Startmenü, Fenster, Systemsteuerung). Zuerst ein klickbarer Entwurf, dann der Code: eigene kleine `desktop.js` ohne Framework, die Fenster zeigen die vorhandenen Seiten (`?frame=1`), Anordnung und Hintergrundbild je Konto auf der Box. Beide Ansichten bleiben, die Anmeldeseite fragt. `tests/ui-desktop.js` prüft alles in Chromium (47 Prüfungen). |
| 23:30 | **Desktop-Ansicht: Fenster sind Apps.** Jans erster Blick: Die Fenster wirkten wie kleine Browser im Browser (die Seite in einem Rahmen, das Terminal ein Fenster im Fenster), und Web-Apps öffneten weiter Browser-Fenster. Umgebaut: `app.js` zeichnet einen Bereich direkt in ein Fenster (`VIEW`), das vorderste Fenster ist „die Seite“, die Teile eines Bereichs sind eine Leiste, Terminal und Task-Manager sind eigene Werkzeuge, jede Web-App ist ein Desktop-Fenster. Der Rahmen-Modus (`?frame=1`) ist weg; die klassische Ansicht ist unverändert. |

### Mittwoch, 11.11.2026

| Zeit | Was passiert ist |
|---|---|
| 13:00 | **Statische Codeanalyse** (Jan: „Bei KI-Projekten wird das immer bemängelt – wie stehen wir dazu?“). Es gab schon projekteigene Prüfungen (ucode übersetzen, Vorwärtsverweise, ACL, i18n) und die wöchentliche CVE-Übersicht; neu: ShellCheck über alle Shell-Skripte, ESLint für die Oberfläche und das App-SDK, eine Prüfung auf ungenutzten Code, ein Komplexitätsbericht (`tests/static-analysis.sh`, CI-Job `static-analysis`) und CodeQL für JavaScript und Python (Taint-Analyse, `codeql.yml`). Behoben: drei Schleifen über `ls`-Ausgaben, eine ungenutzte Funktion, zwei überflüssige Escapes. Das monatliche Audit wertet den Bericht aus. |

### Donnerstag, 12.11.2026

| Zeit | Was passiert ist |
|---|---|
| 11:30 | **Fernzugriff für Transmission-Programme** (Issue #103). Jans Entscheidungen: eigenes Passwort, nur Heimnetz (VPN deckt den Rest ab), keine zusätzliche Weboberfläche. Die Transmission-Dienste der Box hören nur auf Unix-Sockets, also bekam der bestehende App-Proxy einen zweiten Eingang: `/transmission/rpc` auf eigenem Port mit Basic Auth, gleichen Prüfungen und erlaubten Methoden. uhttpd reicht `X-Transmission-Session-Id` nicht an CGI weiter, deshalb schützt stattdessen „kein `Origin`-Header“ vor CSRF (es gibt keine Seite, die einen bräuchte). Die Box erzeugt die Passwörter und speichert nur Hashes; rpcd merkt sich ein richtiges 5 Minuten im Speicher, damit ein Programm, das alle zwei Sekunden fragt, nicht jedes Mal `mkpasswd` startet. |
| 13:50 | #149 (Fernzugriff für Transmission-Programme), #150 (CodeQL-Funde als Artefakt; `legacy/` wird nicht mehr gescannt) und die Transmission-App 1.4.0 sind gemergt – alles für `v0.3.0-beta.6` steht auf `main`. Das monatliche Audit holt und bewertet jetzt auch die CodeQL-Funde. |
| 18:15 | Jan protokolliert auf seiner Box das Aus- und Einschalten des DNS-Filters (Skript aus der Sitzung). Gefunden: „bereit“ kam etwa 40 s, bevor AdGuard DNS beantwortete (es lädt erst die Listen), die lokalen Namen wurden nie gesetzt (die API antwortete beim Laden der Listen nicht), die Box war ihr eigener einziger DNS-Server (vom Netz verteilt) und konnte bei ausgeschaltetem Filter nichts auflösen, und *Dienste* zeigte ihn immer als nicht gestartet. Einmal ging der Filter nach dem Einschalten wieder aus: Jan hatte erneut gespeichert, weil sichtbar nichts passierte – jede Statusabfrage wartete beim Laden der Listen bis zu 30 s auf AdGuard und hielt die ganze Oberfläche auf. Jetzt erscheint „startet …“ sofort, *Speichern* ist beim Start gesperrt, und der Status wartet nicht mehr auf AdGuard. |
| 20:20 | #152 ist gemergt – alles für `v0.3.0-beta.7` (Korrekturen am DNS-Filter) steht auf `main`; Jan gibt es direkt nach beta.6 heraus. |

### Freitag, 13.11.2026

| Zeit | Was passiert ist |
|---|---|
| 19:40 | **Review der ganzen Firmware** durch eine zweite KI (Claude Fable 5.2), von Jan beauftragt: „echte Werte, Standards, Geschwindigkeit“ – Backend, Oberfläche, Werkzeuge, Board-Skripte und C-Quellen Zeile für Zeile gelesen, 85 Befunde. Jan entscheidet Punkt für Punkt; die Korrekturen kommen als ein Pull-Request (#158) in sechs Paketen: Daten- und Hardware-Sicherheit (SMART liest die Box selbst, eingefrorene Temperatur, kein Ausschalten beim Flashen, überwachter `rpcd`), Anzeigen, die zeigen, was ist, Geschwindigkeit und Browser-Cache, Robustheit, Geheimnisse weg von der Kommandozeile, Rettungsmodus mit USB-Taste. Nebenbei gefunden: Die ARM-Emulator-Tests liefen auf GitHub nie – jetzt schon. Signierte Releases stehen als eigenes Must-have auf der Liste; die Aufteilung von `app.js` und `shareos.uc` nach Bereichen folgt als nächster Pull-Request. |

### Samstag, 14.11.2026

| Zeit | Was passiert ist |
|---|---|
| 08:00 | 0.3.0-beta.9 von Jan veröffentlicht (Korrekturen aus dem Review, #158). In der Nacht davor liefen die ARM-Emulator-Tests zum ersten Mal auf GitHub – sechs Läufe, bis sie grün waren; `test-dnsfilter` bleibt eine Warnung, weil AdGuard Home unter dem Emulator zu unregelmäßig startet. |
| 08:48 | **Quelltext nach Bereichen.** Jan hatte das lange gefordert: Zwei Dateien mit über 6000 Zeilen sind für Menschen schwer zu lesen. `app.js` und `shareos.uc` werden zu einer Datei je Bereich (`parts/web`, `parts/rpc`), der Bau fügt sie zusammen. Zuerst ein reiner Schnitt, dessen Ergebnis byte-gleich ist, dann wandern Seiten, Setup und Klicks jedes Bereichs in seine Datei; jede Seite der alten und der neuen Oberfläche im Browser verglichen. |

### Samstag, 05.12.2026

| Zeit | Was passiert ist |
|---|---|
| – | **DNS-1200-05: ShareOS über D-Links eigene Weboberfläche installiert.** Die Firmware-Datei im D-Link-Format wird angenommen, in die zweite Bank geschrieben und gestartet; ShareOS bestätigt seinen Start in `imagecfg`, und `shareos-bank switch` holt D-Link zurück – alles auf Jans Box, ohne serielle Konsole. |

### Sonntag, 06.12.2026

| Zeit | Was passiert ist |
|---|---|
| 09:55 | Bankwechsel nach dem Review auf der Box getestet (`212.0` → `102.0`), als #235 gemergt. |
| 10:30 | **Die DNS-1200-05 bekommt normale Release-Images**: Einstellungen in `cfg2` (JFFS2), Updates aus ShareOS in die andere Bank, Tasten und Ausschalten über den Mikrocontroller, Beanspruchen mit der Reset-Taste. |

### Montag, 07.12.2026

| Zeit | Was passiert ist |
|---|---|
| – | Release `v0.3.0-beta.20`, das erste mit der DNS-1200-05. |
| – | Anmeldung: Die Ansicht wird mit zwei kleinen Symbolen statt zwei Kacheln gewählt (#237); die Zeile mit dem Shell-Prompt ist weg (#238). |
| – | **IP-Kameras** (#226) als Pull Request: MediaMTX und go2rtc als System-Apps, Live-Bild und Aufnahme ohne Cloud (#239). |
| – | System-Apps werden nur für die Kirkwood-Boxen gebaut – die Box liest jetzt den Prozessor ihrer Programme und lehnt ein Paket für einen anderen ab (#240). |
| – | `test-storage` schlug ab und zu fehl: Die eigene Überwachung der Loop-Geräte im Test rief bei jedem Durchlauf `partx -u` auf, das jede Partition entfernt und neu anlegt – behoben (#241). Das Release wartet jetzt auf alle Jobs (#243). |

### Dienstag, 08.12.2026

| Zeit | Was passiert ist |
|---|---|
| – | **System-Apps für die DNS-1200-05**: ein zweiter Bau mit dem OCTEON-Compiler (`.mips64.sapp`), AdGuard Home aus AdGuards eigenem MIPS64-Build, Go-Programme ohne Gleitkomma-Befehle. autobrr und Syncthing bleiben draußen (ihr SQLite gibt es nicht für MIPS64 Big Endian), der Drucker auch (cgo). Ein neuer CI-Schritt startet jedes Programm einmal im Emulator (#242). |
| – | Reviews: Ältere Boxen hätten die MIPS64-Pakete als zweite Kopie jeder Version gesehen – der Katalog führt sie unter `packages`, das nur neue Boxen lesen (#242, ShareOS-Apps #72). Kameras: Stream-API von go2rtc für das Zuschauerkonto geschlossen, Aufnahmen nur in einen Ordner, den die Box anlegt (#239). |
| – | Im Flash der DNS-1200-05 sind nur 10 MiB für Einstellungen: System-Apps und Web-Apps kommen dort aufs Apps-Laufwerk (#242, #245). *Cloud* nimmt rclones 32-Bit-MIPS-Build, der Kernel führt 32-Bit-Programme aus (#244). |
| abends | **Release `v0.3.0-beta.21`.** GitHubs Anfragelimit ließ 9 von rund 150 Dateien nicht ans Release (darunter das Update des DNS-320L); sie wurden aus demselben Build von Hand angehängt, und der Release-Job lädt jetzt eine Datei nach der anderen hoch (#248). Auf der DNS-1200-05, über D-Links Weboberfläche in dieselbe Bank geflasht: *Cloud* und System-Apps wie nano installiert und laufen. |

### Mittwoch, 09.12.2026

| Zeit | Was passiert ist |
|---|---|
| – | **Desktop:** Ein Rechtsklick auf den Desktop oder ein Symbol öffnet ein eigenes Menü statt dem des Browsers – Symbole anordnen, Hintergrund, Darstellung, Werkzeuge, klassische Ansicht; Pfeiltasten, Rückfrage vor dem Anordnen (#249, #251). |
| – | **DNS-1200-05:** die Schächte auf dem Display – `ata1`–`ata4` sind die SATA-Anschlüsse, `ata5` ist der CompactFlash-Steckplatz (aus dem Startprotokoll), der fünfte Schacht hängt hinter einem Port-Multiplier und bleibt vorerst leer (#247). Geräteseite auf den neuen Stand gebracht (#251). |
| – | Release-Job: eine Datei nach der anderen, damit GitHubs Anfragelimit keine Dateien mehr vom Release fernhalten kann (#248). |
| abends | **Release `v0.3.0-beta.22`.** |

### Donnerstag, 10.12.2026

| Zeit | Was passiert ist |
|---|---|
| – | Ein externer Tester auf einer DNS-320L: Eine Freigabe namens `my-share` zeigte „gespeichert“, wurde aber nie geschrieben – uci verwirft Abschnittsnamen mit „-“ ohne Fehler. Namen von Freigaben und Volumes erlauben jetzt a–z, 0–9 und `_`, und die Box meldet eine Freigabe, die sie nicht speichern konnte (#253, #255). Der Hinweis auf eine Freigabe, die einen persönlichen Ordner verdeckt, sagt jetzt, warum und wie man ihn zurückbekommt (#254). |
| – | Auf der Box kam die Ablehnung in einer deutschen Oberfläche auf Englisch: rund 240 Fehlermeldungen der Box fehlten in den Übersetzungen. Sie sind jetzt in allen neun Sprachen, und der Coverage-Check schlägt bei einer neuen ohne Übersetzung fehl. Bugfix-Release `v0.3.0-beta.23`. |

## Bemerkenswerte Problemlösungen

- **3-MB-Grenze des Bootloaders:** Der Kernel ist von 4,2 auf 2,4 MB geschrumpft, Treiber wurden in Module ausgelagert. Das Start-System umfasst nur 0,9 MB.
- **Kein Flashen ohne Rückweg:** Erst lief ShareOS im RAM, dann vom Netzwerk, dann stand das System im Flash und erst zuletzt der Kernel. Jeder Schritt hatte einen Rückweg (Alt-F-Sicherung, D-Link-Rettungssystem, Rettungsmodus).
- **U-Boot ohne Doku:** Die Abbruchsequenz und der Rückfall auf das Rettungssystem bei defektem Image hat Claude aus dem Verhalten und dem Speicherabbild erschlossen.
- **Hardware-Detail im Device Tree:** Alt-F schaltete die SATA-Stromversorgung über den falschen GPIO-Controller. Claude hat das beim Portieren erkannt, die Platten haben es bestätigt.
- **Netzwerk ändern ohne Aussperren:** Eine neue IP gilt sofort, die Box wartet aber 2 Minuten auf eine Bestätigung von der neuen Adresse. Kommt keine, stellt sie die alten Einstellungen wieder her (wie bei OpenWrt). Die Oberfläche öffnet die neue Adresse selbst und bestätigt.
- **Absturz, der nur im echten Browser auftritt:** Die Absicherung (automatischer Neustart von uhttpd, Protokoll) kam zuerst. Die eigentliche Ursache war ein Fehler in der C-Bibliothek, den Claude im Emulator nachgestellt und gezielt umgangen hat.

## Die Oberfläche

Standard ist das dunkelblaue Design mit Logo. Hell, Dunkel oder „wie das
Betriebssystem“, der Stil (*Classic* oder *Glass*: dieselben Seiten mit
durchscheinenden Flächen über einem weichen, mittelhellen Hintergrund) und die
Akzentfarben gelten für alle Nutzer; Benutzer mit Web-Zugang können eigene wählen. Logo und Browser-Symbol nehmen die Akzentfarbe an, das Logo lässt sich
abschalten. Jeder Bereich mit Kacheln hat rechts in der Kopfzeile einen
Schalter für die Tabellenansicht. Die Oberfläche gibt es auf Deutsch und
Englisch.

| Anmeldung | Übersicht |
|---|---|
| ![Anmeldung](images/gui-login.png) | ![Übersicht](images/gui-uebersicht.png) |

| Speicher (Spiegel in der Erst-Synchronisierung) | Speicher-Assistent |
|---|---|
| ![Speicher](images/gui-speicher.png) | ![Assistent](images/gui-assistent.png) |

| Firmware-Update | Darstellung, Sprache, Logo |
|---|---|
| ![Firmware](images/gui-firmware.png) | ![Darstellung](images/gui-darstellung.png) |

| Netzwerk mit Rückfall, HTTPS | Dienste → Autostart |
|---|---|
| ![Netzwerk](images/gui-netzwerk.png) | ![Autostart](images/gui-autostart.png) |

| Tabellenansicht | Akzentfarben, Hell und Dunkel |
|---|---|
| ![Tabellenansicht](images/gui-tabelle.png) | ![Farben](images/gui-farben.png) |

| Freigaben | Rechte je Benutzer und Gruppe |
|---|---|
| ![Freigaben](images/gui-freigaben.png) | ![Rechte](images/gui-freigabe-rechte.png) |

| Benutzer | „Mein ShareOS“ für Benutzer |
|---|---|
| ![Benutzer](images/gui-benutzer.png) | ![Mein ShareOS](images/gui-mein-shareos.png) |

| Sichern & Wiederherstellen | |
|---|---|
| ![Sichern](images/gui-sichern.png) | |

| Update mit Fortschritt | Englisch |
|---|---|
| ![Update](images/gui-update-progress.png) | ![Englisch](images/gui-en-overview.png) |

| Paperless | Cloud-Sync |
|---|---|
| ![Paperless](images/gui-paperless.png) | ![Cloud](images/gui-cloud.png) |

| „Mein ShareOS“: Paperless und Cloud | App & Widgets |
|---|---|
| ![Mein ShareOS mit Paperless und Cloud](images/gui-mein-paperless-cloud.png) | ![App und Widgets](images/gui-app-widgets.png) |

| Dateibrowser (Admin) | Dateibrowser (Benutzer) |
|---|---|
| ![Dateien](images/gui-dateien.png) | ![Dateien Benutzer](images/gui-dateien-benutzer.png) |

| Eigene Darstellung (Benutzer) | Benutzer anlegen |
|---|---|
| ![Darstellung Benutzer](images/gui-darstellung-benutzer.png) | ![Benutzer anlegen](images/gui-benutzer-editor.png) |

| App-Store | Installierte Apps |
|---|---|
| ![Store](images/gui-apps-store.png) | ![Installiert](images/gui-apps-installiert.png) |

| Handy | |
|---|---|
| ![Handy](images/gui-handy.png) | |

*Screenshots mit Beispieldaten (`tests/mock-ubus.py`): zwei 4-TB-Platten als
Spiegel und ein verfügbares Update.*

## Der erste Monat im Rückblick (16.10. – 16.11.2026)

**Die Ziele vom Start sind erreicht.** Jan begann neben einer modernen Basis
mit drei Wünschen: Updates direkt aus GitHub-Releases, Cloudspeicher und eine
Paperless-Anbindung. Alle drei liefen in den ersten drei Tagen (17.–18.10.) auf
der Box; seit 0.3.0-beta.10 sind die Releases signiert.

**In Zahlen**

| | |
|---|---|
| Releases | 43 Testversionen, `0.1.0-beta.1` (17.10.) bis `0.3.0-beta.12` (15.11.) – im Schnitt eine alle 17 Stunden |
| Pull Requests | 145 gemergt in ShareOS (3 von außen), 54 in ShareOS-Apps (20 von SamuelSilvaG) |
| Code | rund 41.000 Zeilen eigener Code (ohne das Alt-F-Erbe), fast alles von Claude geschrieben |
| Tests | 52 Testskripte mit rund 1.170 Prüfungen; die ARM-Emulator-Tests laufen auf GitHub bei jedem Pull Request, dazu statische Analyse und CodeQL |
| Geräte | DNS-320L und DNS-320LW getestet, DNS-325 und DNS-320 rev A teilweise getestet, DNS-320 rev B gebaut – alle aus einem Kirkwood-Build |
| Apps | 45 Apps im Store; System-Apps wie Transmission, Tailscale, Syncthing, autobrr, AdGuard Home, MiniDLNA, FFmpeg und der Zabbix-Agent |
| Sprachen | 10, Arabisch mit Rechts-nach-links-Layout |
| Community | Issues und Ideen von 8 Personen von außen, Tester von außen für den DNS-320LW und den DNS-320 rev A |
| Hardware | 3 Lötstellen (die serielle Konsole), keine Box verloren |

**Was über den Plan hinaus dazukam:** eine App-Plattform mit Berechtigungen und
eigenem Store, System-Apps und Module (Paperless, DNS-Filter, Cloud), die
Desktop-Ansicht, Tresor-Freigaben, Snapshots, ein VPN-Server, USV und Drucker
über USB, dynamisches DNS mit Let's Encrypt, Sicherungen mit Wiederherstellungs-
modus und der Claim-Modus statt eines bekannten Standardpassworts.

**Wo die Hardware Grenzen setzte:** Docker-Container und Paperless selbst auf
der Box (ARMv5, 256 MB RAM), kexec zum Ausprobieren eines Kernels ohne Flashen,
und signiertes SMB 3 mit voller Geschwindigkeit – hier brachte die
Marvell-Crypto-Engine es von 6–11 auf 18–22 MB/s.

**Wie die Arbeit verteilt war:** Jan gab die Richtung vor, entschied und testete
an den echten Boxen; Analyse, Code, Tests und Dokumentation kamen von Claude.
Ein externes Code-Review und ein Review der ganzen Firmware durch eine zweite KI
(Claude Fable 5.2, 85 Befunde) prüften das Ergebnis von außen.

## Die ersten zwei Tage (Stand 17.10.2026, 16 Uhr)

- Reine Arbeitszeit: etwa 6 Stunden am Freitag und 5 Stunden am Samstag
- 27 Commits, davon 26 von Claude
- rund 5 500 neue Zeilen: Build/Board 1 300, Backend + GUI 2 900, Tests 370, Doku 500
- 18 Tests für den Updater (inklusive kompletter Installation auf einer simulierter Box), 21 Prüfungen der Schnittstelle im ARM-Emulator, Speicher-Tests mit virtuellen Platten
- 3 Lötstellen (die serielle Konsole), 0 unbrauchbare Boxen

## Wie gearbeitet wurde

Jan schrieb in einem Chat auf Deutsch, was er möchte oder was er gerade sieht.
Oft war das nur ein eingefügtes Konsolen-Log. Claude arbeitete in einer
Cloud-Umgebung mit dem Repo, baute die Firmware, testete sie im Emulator,
pushte auf GitHub und schickte Jan die fertigen Images mit einer genauen
Schritt-für-Schritt-Anleitung. Alles, was die Box veränderte (Flashen,
Platten löschen), passierte nur nach Jans ausdrücklichem OK.
