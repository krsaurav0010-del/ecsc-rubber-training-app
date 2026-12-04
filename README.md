# App data

Read by the app on every start.

- `config.json` – settings (price, UPI, QR link, notices, content version, stopped phones). Edit it with the admin tool's App settings page, then paste here.
- `packs/` – encrypted course content. Only phones with a valid unlock code can open it.
- Upload your payment QR image here (for example `qr.png`) and put its raw link in `qrUrl`.
