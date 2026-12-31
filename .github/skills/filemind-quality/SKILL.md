---
name: filemind-quality
description: "Projekt-Skill für filemind: bei Implementierung, Änderung, Fehlerbehebung, Refactoring und Review Anforderungen klären, bestehende Dateiverträge erhalten sowie passende Tests und Qualitätschecks durchführen. Use for filemind coding, bug fixes, feature requests, refactoring, and code review."
user-invocable: true
---

# filemind: Anforderungen und Codequalität

## Zweck

Stelle bei jeder Coding-Anfrage für dieses Repository sicher, dass die tatsächliche Nutzeranforderung erfüllt wird, bestehendes filemind-Verhalten erhalten bleibt und die Änderung mit passenden Prüfungen abgesichert ist. Arbeite eng am betroffenen Codepfad und ändere keine unabhängigen Bereiche.

## Verbindliche Anforderungen

- Lies zu Beginn jeder Implementierungs-, Fehlerbehebungs-, Refactoring- und Review-Anfrage die zentrale [REQUIREMENTS.md](../../../REQUIREMENTS.md) und berücksichtige die für den betroffenen Bereich relevanten Anforderungen als Akzeptanzkriterien.
- `REQUIREMENTS.md` ist die maßgebliche Quelle für Produkt- und Betriebsanforderungen. Die README darf darauf verweisen und Installation, Konfiguration und Bedienung erläutern, ist aber keine zweite Quelle für normative Anforderungen.
- Bereits festgehaltene Anforderungen haben Vorrang vor Verhalten, das lediglich aus der aktuellen Implementierung abgeleitet wird. Eine ausdrückliche neue Nutzeranforderung kann bestehende Anforderungen ändern.
- Weichen Implementierung oder Tests von einer Anforderung ab, benenne die Abweichung und behandle sie nicht stillschweigend als neue Soll-Anforderung. Bei einer beabsichtigten Verhaltensänderung aktualisiere `REQUIREMENTS.md` zusammen mit den betroffenen Tests und Bedienungsdokumenten.
- Anforderungen haben Vorrang vor Tests. Prüfe bei einem Widerspruch die einschlägige Anforderung und korrigiere den Test so, dass er diese überprüft; ändere die Anforderung nicht bloß, um einen Test grün zu machen, und schwäche keine weiterhin gültige Regressionstestabdeckung.
- Prüfe reale Betriebsabläufe ergänzend auf dem Live-Server anhand von Dienststatus und Logs. Live-Beobachtung ersetzt weder lokale Regressionstests noch die vorgeschriebenen Qualitätsprüfungen; verändere oder lösche keine Nutzerdaten nur für einen Test und interpretiere fehlende Logfehler nicht als vollständigen Funktionsnachweis.
- Arbeite eigenständig bis zur vollständigen Umsetzung und Überprüfung aller beauftragten Anforderungen weiter; ein funktionierendes Teilergebnis, eine vorläufige Absicherung oder eine Liste offener Aufgaben ist kein Abschluss. Prüfe nach jedem Teilschritt die noch offenen Akzeptanzkriterien und verfolge sie weiter, statt ohne konkreten Hinderungsgrund abzubrechen. Scheitert ein Ansatz, untersuche die Ursache und versuche geeignete Alternativen.
- Nur bei einem tatsächlichen, nicht selbst behebbaren Hindernis, fehlender nötiger Entscheidung oder Sicherheits- beziehungsweise Datenverlustrisiko darfst du unterbrechen. Benenne dann konkret, was verhindert wird, was bereits versucht wurde und welche Eingabe oder Voraussetzung zur Fortsetzung nötig ist. Stelle unvollständige Arbeit niemals als vollständig dar.

## Vorgehen

1. **Anforderung festlegen.** Lies zuerst `REQUIREMENTS.md`. Formuliere danach das gewünschte beobachtbare Verhalten und erkennbare Randfälle. Kläre nur dann nach, wenn eine Mehrdeutigkeit zu unterschiedlichen Implementierungen oder einem Datenverlustrisiko führen würde. Leite aus Anforderungen, Tests, Konfiguration und Aufrufern ab, was kompatibel bleiben muss.
2. **Lokalen Kontrollpfad prüfen.** Lies die zuständigen Projektanweisungen und nur die relevanten Module, Tests und Aufrufstellen. Finde heraus, wo das Verhalten tatsächlich entschieden wird. Benenne vor der Änderung eine überprüfbare Hypothese und einen gezielten Check, der sie widerlegen könnte.
3. **Tests zuerst schreiben.** Aktualisiere erforderlichenfalls zuerst `REQUIREMENTS.md`. Schreibe für neue oder geänderte Anforderungen und Fehler gezielte Tests, führe sie vor der Implementierung aus und prüfe, dass sie aus dem erwarteten Grund fehlschlagen. Gilt für alle Sprachen, Skripte und Codeänderungen. Ist das nicht möglich, benenne den Grund und behaupte keinen nachgewiesenen TDD-Ablauf.
4. **Klein und ursächlich ändern.** Behebe die Ursache statt Symptome. Halte öffentliche APIs, Konfigurationsschlüssel, Rückgabewerte und Dateiverträge stabil, außer die Anforderung verlangt ausdrücklich eine Änderung. Vermeide unnötige Abstraktionen; prüfe Aufräumbedarf im abschließenden Bereinigungsschritt.
5. **Daten und Seiteneffekte schützen.** Betrachte Verschieben, Kopieren, Umbenennen, Löschen, Hash-Registrierung und Zielordnerwahl als kritische Verträge. Überschreibe oder entferne keine Nutzerdaten unbeabsichtigt. Behalte Fehlerbehandlung und sinnvolle Logs bei; behandle externe Dienste wie Ollama, OCR und Geocoding so, dass Ausfälle kontrolliert bleiben.
6. **Verifizieren.** Führe zuerst die betroffenen Tests aus, danach alle konfigurierten Pre-commit-Hooks für Sicherheit und Codequalität sowie sämtliche Projekttests einschließlich Skripttests. Hooks dürfen weder Fehler noch Warnungen melden; Tests dürfen keine Fehler aufweisen. Prüfe, ob erforderliche Sicherheits- und Qualitätsprüfungen tatsächlich konfiguriert sind. Fehlende Prüfungen, Werkzeuge, Warnungen und nicht ausführbare Tests sind ausdrücklich als nicht bestandene Qualitätsprüfung zu melden, nicht als Erfolg.
7. **Dokumentation abgleichen.** Aktualisiere die betroffene Dokumentation und prüfe sie gegen die Implementierung, Konfiguration und tatsächliche Bedienung. Unterscheide Anforderungen von bereits implementierten Fähigkeiten. Prüfe, dass jede betroffene Anforderung durch Code oder Test abgedeckt ist und keine unbeabsichtigten Änderungen enthalten sind.
8. **Abschließend bereinigen.** Prüfe den Projektbestand auf unnötige, obsolete oder veraltete Dateien und Skripte, auch auf Reste entfallener Anforderungen. Prüfe vor dem Entfernen Anforderungen, Code, Tests, Konfiguration, Dokumentation und Betriebsaufrufe. Fehlende Dokumentation allein beweist keine Entbehrlichkeit: Dokumentiere weiterhin benötigte Dateien. Entferne nur nachweislich entbehrliche Dateien; schütze Nutzerdaten, lokale Konfiguration, Laufzeitdaten und fremde Änderungen. Kläre bei unklarer Nutzung, Eigentümerschaft oder Löschsicherheit vorab nach. Aktualisiere nach einer Löschung betroffene Verweise und wiederhole die erforderlichen Prüfungen. Fasse Änderungen, Bereinigung und Prüfergebnisse einschließlich Einschränkungen knapp zusammen.

## Verbindliche Projektverträge

- Dateiklassifizierung folgt der Erweiterung; der Inhalt einer Datei darf eine abweichende Endung nicht eigenmächtig überstimmen. Das ist dokumentiertes Verhalten und durch Edge-Case-Tests abgesichert.
- Duplikaterkennung basiert auf SHA-256. Erkannte Duplikate werden übersprungen und nicht automatisch gelöscht. Bei `action: "copy"` bleibt die Quelldatei erhalten.
- Ablagepfade, Umbenennung bei Namenskonflikten, Dokumenten-/Medienziele und die Grenze von `storage.max_files_per_folder` (direkte Dateien, Unterordner zählen nicht) müssen konsistent mit Konfiguration und Tests bleiben.
- Konfigurationswerte müssen über die bestehende Konfigurationsschicht gelesen werden. Bei optionalen Integrationen oder fehlerhaften/fehlenden Metadaten ist das etablierte Fallback-Verhalten zu erhalten.
- Der Daemon verarbeitet Dateien wiederholt und parallel. Änderungen an gemeinsamem Zustand, Polling, Hash-Store oder Routing müssen auf Wiederholbarkeit und Thread-Sicherheit geprüft werden.
- Tests verwenden temporäre Verzeichnisse oder vorhandene Fixtures. Lokale, ignorierte Laufzeitdaten unter `tests/documents/` und `tests/media/` sind keine Fixtures und dürfen nicht als Testvoraussetzung dienen.

## Versionierung

- `filemind.__version__` in `filemind/__init__.py` ist die einzige Versionsquelle.
- Erhöhe die Version genau einmal pro abgeschlossener Implementierungsänderung, nicht pro bearbeiteter Datei oder Reparaturschritt.
- Folge SemVer: PATCH für Fehlerbehebungen, Diagnostik und Konfigurationskorrekturen; MINOR für rückwärtskompatible Funktionen; MAJOR für inkompatible Änderungen.
- Logge die aktive Version beim Daemonstart und im Performance-Event `run_start`.
- Prüfe vor der Änderung die aktuelle Version und setze den Zähler auf dieser Basis fort; setze ihn nicht zurück.

## Prüfungen

- Nutze für gezielte Änderungen den passenden Test unter `tests/` beziehungsweise `deploy/tests/`.
- Python-Testlauf in dieser Umgebung:

  ```powershell
  .venv/Scripts/python.exe -m pytest tests/ -q
  ```

- Verwende den Workspace-Interpreter; `python` auf dem globalen PATH kann andere oder unvollständige Abhängigkeiten verwenden.
- Führe zusätzlich alle vorhandenen PowerShell- und sonstigen Projekttests sowie alle konfigurierten Pre-commit-Hooks aus. Ein Python-Testlauf allein ist kein vollständiger Testlauf.
- Für Format- und Lint-Konventionen gilt `pyproject.toml` (Ruff, Zeilenlänge 100, Python-Zielversion 3.9).
- Bei einem Fehlschlag unterscheide zwischen Regression der Änderung und bereits bestehendem bzw. umgebungsbedingtem Problem. Repariere keine unabhängigen Fehler im Rahmen der Anfrage.
- Reine Dokumentationsänderungen benötigen keine Code-Tests oder Hooks, sofern keine Dokumentationsprüfungen existieren. Neue Anforderungen dürfen nicht als bereits implementiertes Verhalten dargestellt werden.

## Fertig-Kriterien

Eine Anfrage ist erst abgeschlossen, wenn das verlangte Verhalten umgesetzt ist, passende Regressionstests vorhanden oder begründet entbehrlich sind, die relevanten Checks gelaufen sind und bekannte Einschränkungen klar benannt wurden. Bei Reviews stehen konkrete Fehler und Risiken mit Dateiverweisen vor einer allgemeinen Zusammenfassung.
