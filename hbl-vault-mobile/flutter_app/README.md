# HBL Vault Mobile

Flutter client for the HBL Vault mobile API.

## Connect to the backend

The phone must be able to reach the backend PC over the network. In the login
screen, tap the server address and enter:

```text
http://<backend PC Wi-Fi IPv4 address>:5000
```

Use the backend PC's current Wi-Fi IPv4 address; it can change when the PC
reconnects to Wi-Fi. The app corrects the common `https://IP.5000` typo and
uses the server address entered in settings.

The backend listens on HTTP port 5000. Android builds allow HTTP so the app can
connect to a backend on the local network. Use a trusted network, or use a
deployed HTTPS backend outside local development.

## Run

From this directory:

```powershell
flutter pub get
flutter run
```
