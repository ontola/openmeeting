# Pushberichten

OpenMeeting zet per toestel een push-adres in de Inbox van het raadslid. De
server van Atomic POST daar een korte melding naartoe (zonder titels, tenzij
`--notify-push-content`).

## Via Firebase (standaard, geen extra app)

1. Firebase-project met Android-app `nl.openmeeting.openmeeting` (en later
   iOS). Uit `google-services.json` komen de waarden hieronder; die zijn niet
   geheim.
2. Een atomic-server met `--push-fcm-credentials <serviceaccount.json>`
   (ATOMIC_PUSH_FCM_CREDENTIALS). Die biedt `POST /push/fcm/<token>` en geeft
   de melding door aan FCM. Het serviceaccount is wel geheim.
3. Bouw de app met `--dart-define-from-file=fcm.json`:

```json
{
  "OM_FCM_PROJECT_ID": "…",
  "OM_FCM_SENDER_ID": "… (project_number)",
  "OM_FCM_ANDROID_APP_ID": "1:…:android:…",
  "OM_FCM_API_KEY": "… (api_key.current_key)",
  "OM_PUSH_GATEWAY": "https://<server>/push/fcm/"
}
```

## Via UnifiedPush (zonder Google)

Zonder Firebase in de build, of op een toestel zonder Google Play, gebruikt de
app UnifiedPush. Dan is een distributor-app nodig, bijvoorbeeld ntfy.

Op HyperOS (Xiaomi) bevriest het systeem apps op de achtergrond: zet voor de
distributor-app Autostart aan en Batterijbesparing op "Geen beperkingen".
