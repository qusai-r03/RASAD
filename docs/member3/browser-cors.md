# Browser integration on Render

The Flutter web client sends a CORS preflight before authenticated requests.
Configure the existing Render service with the exact origins (no wildcard):

```
RASD_CORS_ORIGINS=http://localhost:7357,http://127.0.0.1:7357
```

Keep all existing environment settings. This change does not enable hosted AI,
alter Firebase authentication, or change the API contract. Unset origins deny
cross-origin browser access by default; native clients are unaffected.

Run the web client on a fixed port:

```powershell
flutter run -d chrome --web-port=7357 --dart-define=ENABLE_CITY_ARCHITECTURE=true --dart-define=ENABLE_ROUTE_CHECK=true --dart-define=ENABLE_HOSTED_ROUTING=true --dart-define=ENABLE_AI_PREDICTION=true
```

After deploying, check the preflight on the existing service:

```powershell
curl.exe -i -X OPTIONS "https://rasd-backend-vlz7.onrender.com/auth/session" -H "Origin: http://localhost:7357" -H "Access-Control-Request-Method: GET" -H "Access-Control-Request-Headers: authorization"
```

Expected: HTTP 200 and Access-Control-Allow-Origin: http://localhost:7357.
An unlisted origin must not receive an allow-origin header.
Use an authorized test account for end-to-end login and map verification.
